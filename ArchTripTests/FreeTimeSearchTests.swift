import Foundation
import MapKit
import Testing
@testable import ArchTrip

/// The search behind the free time screen, against a fake router and made-up places near
/// 0°, 0°.
@MainActor
struct FreeTimeSearchTests {
    /// Answers in minutes by "from>to"; a way without an answer waits until it is released,
    /// whether or not it was cancelled.
    final class FakeRouter: TravelRouting {
        struct Call: Equatable {
            let way: String
            let mode: TravelMode
            let anchor: TravelAnchor
        }

        var minutes: [String: Double] = [:]
        /// Errors as MapKit and the network throw them: the search classifies them itself.
        var errors: [String: any Error] = [:]
        private(set) var calls: [Call] = []
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func route(from: TravelPoint, to: TravelPoint, mode: TravelMode, anchor: TravelAnchor) async throws -> TravelResult {
            let way = "\(from.name)>\(to.name)"
            calls.append(Call(way: way, mode: mode, anchor: anchor))
            if let error = errors[way] { throw error }
            if minutes[way] == nil { await withCheckedContinuation { waiting.append($0) } }
            return TravelResult(
                mode: mode, kind: .eta(distance: 0), expectedTravelTime: (minutes[way] ?? 1) * 60,
                expectedDeparture: nil, expectedArrival: nil
            )
        }

        func release() {
            let released = waiting
            waiting = []
            for continuation in released { continuation.resume() }
        }
    }

    private let date = Date(timeIntervalSince1970: 1_790_000_000)
    private let start = TravelPoint(name: "start", latitude: 0, longitude: 0, placeID: nil)
    private let router = FakeRouter()

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func building(_ id: String, minutes: Int = 40, visited: Bool = false, linked: Bool = true) -> Building {
        Building(id: id, name: id, visitMinutes: minutes, visited: visited, createdAt: date, applePlaceId: linked ? "place-\(id)" : nil)
    }

    private func request(
        _ buildings: [Building], destination: TravelPoint? = nil, limit: FreeTimeSearch.Limit = .hours(2), mode: TravelMode = .walk
    ) -> FreeTimeSearch.Request {
        .init(start: start, destination: destination, limit: limit, mode: mode, buildings: buildings)
    }

    private func makeSearch(timeout: Duration = .seconds(30)) -> FreeTimeSearch {
        FreeTimeSearch(router: router, timeout: timeout, calendar: calendar, now: { date })
    }

    /// Every place asked for, a little east of the start.
    private func places(_ identifiers: Set<String>) -> PlaceDirectory.Fetched {
        identifiers.reduce(into: .init()) {
            $0.places[$1] = ResolvedPlace(identifier: $1, name: "Apple \($1)", address: nil, latitude: 0, longitude: 0.01)
        }
    }

    private func settle(_ what: Comment, _ condition: () -> Bool) async {
        for _ in 0..<1000 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(condition(), what)
    }

    private func outcome(_ search: FreeTimeSearch) -> FreeTimeSearch.Outcome? {
        if case .finished(let outcome) = search.phase { return outcome }
        return nil
    }

    @Test func aBuildingThatFitsIsFound() async throws {
        router.minutes = ["start>b1": 12, "b1>start": 13]
        let search = makeSearch()
        search.search(request([building("b1")]), locate: places)
        #expect(search.phase == .locating)
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.suggestions.fitting == [
            VisitSuggestion(building: building("b1"), outboundMinutes: 12, backMinutes: 13, remainingMinutes: 55),
        ])
        #expect(found.startedAt == date)
        #expect(found.points["b1"] == TravelPoint(name: "b1", latitude: 0, longitude: 0.01, placeID: "place-b1"))
        // The way back is asked for the moment the visit ends.
        #expect(router.calls == [
            .init(way: "start>b1", mode: .walk, anchor: .departAt(date)),
            .init(way: "b1>start", mode: .walk, anchor: .departAt(date.addingTimeInterval(52 * 60))),
        ])
    }

    @Test func theWayOnLeadsToTheDestination() async throws {
        router.minutes = ["start>b1": 5, "b1>hotel": 9]
        let search = makeSearch()
        let hotel = TravelPoint(name: "hotel", latitude: 0, longitude: 0.02, placeID: nil)
        search.search(request([building("b1")], destination: hotel, mode: .transit), locate: places)
        await settle("finished") { outcome(search) != nil }
        #expect(try #require(outcome(search)).suggestions.fitting.map(\.backMinutes) == [9])
        #expect(router.calls.map(\.way) == ["start>b1", "b1>hotel"])
        #expect(router.calls.allSatisfy { $0.mode == .transit })
        // A destination out of reach rules the building out without asking.
        let distant = TravelPoint(name: "distant", latitude: 0, longitude: 90, placeID: nil)
        search.search(request([building("b1")], destination: distant), locate: places)
        await settle("finished") { outcome(search)?.candidates.tooFar.map(\.id) == ["b1"] }
        #expect(router.calls.count == 2)
    }

    /// Nothing is fetched for a building that could not be suggested anyway.
    @Test func onlyPlacesThatMatterAreFetched() async throws {
        var asked: [Set<String>] = []
        let search = makeSearch()
        let buildings = [
            building("seen", visited: true), building("long", minutes: 111), building("unlinked", linked: false), building("lost"),
        ]
        search.search(request(buildings)) { identifiers in
            asked.append(identifiers)
            return .init()
        }
        await settle("finished") { outcome(search) != nil }
        #expect(asked == [["place-lost"]])
        let candidates = try #require(outcome(search)).candidates
        #expect(candidates.placeUnknown.map(\.id) == ["lost"])
        #expect(candidates.withoutPlace.map(\.id) == ["unlinked"])
        #expect(candidates.visitTooLong.map(\.id) == ["long"])
        #expect(router.calls.isEmpty)
    }

    @Test func oneFailureLeavesTheOthers() async throws {
        router.minutes = ["start>b1": 5, "b1>start": 5, "start>b3": 5]
        router.errors = ["start>b2": MKError(.directionsNotFound), "b3>start": MKError(.serverFailure)]
        let search = makeSearch()
        search.search(request([building("b1"), building("b2"), building("b3")]), locate: places)
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.suggestions.fitting.map(\.building.id) == ["b1"])
        #expect(found.suggestions.travelUnknown.map(\.id) == ["b2", "b3"])
        #expect(found.failures == ["b2": .notFound, "b3": .server])
    }

    // MARK: How far the search goes

    /// Buildings 1, 2, 3, … lie that many steps of about 11 m east of the start.
    private func line(_ count: Int) -> (buildings: [Building], locate: (Set<String>) async -> PlaceDirectory.Fetched) {
        let steps = Dictionary(uniqueKeysWithValues: (1...count).map { ("place-\($0)", Double($0)) })
        return ((1...count).reversed().map { building("\($0)") }, { identifiers in
            identifiers.reduce(into: .init()) {
                $0.places[$1] = ResolvedPlace(identifier: $1, name: nil, address: nil, latitude: 0, longitude: steps[$1]! / 10_000)
            }
        })
    }

    /// All fit except `tooSlow`.
    private func answer(_ count: Int, tooSlow: Set<Int> = []) {
        for index in 1...count {
            router.minutes["start>\(index)"] = tooSlow.contains(index) ? 100 : Double(index)
            router.minutes["\(index)>start"] = 1
        }
    }

    private var askedAbout: [String] {
        router.calls.map(\.way).filter { $0.hasPrefix("start>") }.map { String($0.dropFirst(6)) }
    }

    @Test func fiveThatFitEndTheSearch() async throws {
        let (buildings, locate) = line(8)
        answer(8)
        let search = makeSearch()
        search.search(request(buildings), locate: locate)
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.suggestions.fitting.map(\.building.id) == ["1", "2", "3", "4", "5"])
        #expect(found.notAsked.map(\.id) == ["6", "7", "8"])
        #expect(askedAbout.count == 5)
    }

    /// Near buildings that don't fit must not hide farther ones that do.
    @Test func fartherOnesAreAskedAboutWhenNearOnesDoNotFit() async throws {
        let (buildings, locate) = line(12)
        answer(12, tooSlow: [1, 2, 3, 4, 7])
        let search = makeSearch()
        search.search(request(buildings), locate: locate)
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.suggestions.fitting.map(\.building.id) == ["5", "6", "8", "9", "10"])
        #expect(found.suggestions.notFitting.map(\.building.id) == ["1", "2", "3", "4", "7"])
        #expect(found.notAsked.map(\.id) == ["11", "12"])
        #expect(Set(askedAbout) == Set((1...10).map(String.init)))
        #expect(askedAbout.count == 10, "nobody is asked about twice")
    }

    @Test func theSearchEndsAtItsLimit() async throws {
        let (buildings, locate) = line(20)
        answer(20, tooSlow: Set(1...15))
        let search = makeSearch()
        search.search(request(buildings), locate: locate)
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.suggestions.fitting.isEmpty)
        #expect(found.suggestions.notFitting.count == 15)
        #expect(found.notAsked.map(\.id) == ["16", "17", "18", "19", "20"])
        #expect(askedAbout.count == 15)
    }

    /// Asking on would only be refused again.
    @Test(arguments: [PlaceFetchFailure.throttled, .offline])
    func aRefusalEndsTheSearch(_ refusal: PlaceFetchFailure) async throws {
        let (buildings, locate) = line(9)
        answer(9)
        router.errors = ["start>2": refusal == .throttled ? MKError(.loadingThrottled) : URLError(.notConnectedToInternet)]
        let search = makeSearch()
        search.search(request(buildings), locate: locate)
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.suggestions.fitting.map(\.building.id) == ["1", "3", "4", "5"])
        #expect(found.failures == ["2": refusal])
        #expect(found.notAsked.map(\.id) == ["6", "7", "8", "9"])
    }

    /// At the deadline the ones never asked about are not called unanswered.
    @Test func theDeadlineKeepsTheRestApart() async throws {
        let (buildings, locate) = line(7)
        answer(7)
        router.minutes["start>3"] = nil
        let search = makeSearch(timeout: .milliseconds(200))
        search.search(request(buildings), locate: locate)
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.failures == ["3": .timeout])
        #expect(found.notAsked.map(\.id) == ["6", "7"])
        router.release()
    }

    @Test(arguments: [-1, Double.nan, .infinity, 24 * 60])
    func anUnusableTimeIsUnknown(_ minutes: Double) async throws {
        router.minutes = ["start>b1": minutes, "start>b2": 5, "b2>start": minutes]
        let search = makeSearch()
        search.search(request([building("b1"), building("b2")]), locate: places)
        await settle("finished") { outcome(search) != nil }
        #expect(try #require(outcome(search)).suggestions.travelUnknown.map(\.id) == ["b1", "b2"])
        #expect(!router.calls.map(\.way).contains("b1>start"))
    }

    /// A router that never returns must not keep the answers that did arrive.
    @Test func theDeadlineShowsWhatArrived() async throws {
        router.minutes = ["start>b1": 5, "b1>start": 5, "start>b2": 5]
        let search = makeSearch(timeout: .milliseconds(200))
        search.search(request([building("b1"), building("b2")]), locate: places)
        await settle("one of two") { search.phase == .routing(done: 1) }
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.suggestions.fitting.map(\.building.id) == ["b1"])
        #expect(found.failures == ["b2": .timeout])
        router.release()
        try await Task.sleep(for: .milliseconds(30))
        #expect(outcome(search) == found, "a late answer changes nothing")
    }

    @Test func aCancelledSearchShowsNothing() async throws {
        let search = makeSearch()
        search.search(request([building("b1")]), locate: places)
        await settle("waiting for the router") { !router.calls.isEmpty }
        #expect(search.isSearching)
        search.cancel()
        #expect(search.phase == .idle)
        #expect(search.request == nil)
        router.release()
        try await Task.sleep(for: .milliseconds(30))
        #expect(search.phase == .idle)
        #expect(router.calls.count == 1, "the way back is not asked for any more")
    }

    @Test func cancellingWhileLocatingAsksForNoRoute() async throws {
        let search = makeSearch()
        var continuation: CheckedContinuation<Void, Never>?
        search.search(request([building("b1")])) { identifiers in
            await withCheckedContinuation { continuation = $0 }
            return places(identifiers)
        }
        await settle("locating") { continuation != nil }
        search.cancel()
        continuation?.resume()
        try await Task.sleep(for: .milliseconds(30))
        #expect(search.phase == .idle)
        #expect(router.calls.isEmpty)
    }

    @Test func aNewSearchReplacesTheOldOne() async throws {
        let search = makeSearch()
        search.search(request([building("old")]), locate: places)
        await settle("waiting for the router") { router.calls.count == 1 }
        router.minutes = ["start>new": 5, "new>start": 5]
        let newer = request([building("new")])
        search.search(newer, locate: places)
        await settle("finished") { outcome(search) != nil }
        router.release()
        try await Task.sleep(for: .milliseconds(30))
        #expect(search.request == newer)
        #expect(try #require(outcome(search)).suggestions.fitting.map(\.building.id) == ["new"])
    }

    @Test func theSameSearchIsNotRepeatedWhileItRuns() async {
        let search = makeSearch()
        var fetches = 0
        func locate(_ identifiers: Set<String>) async -> PlaceDirectory.Fetched {
            fetches += 1
            return places(identifiers)
        }
        let same = request([building("b1")])
        search.search(same, locate: locate)
        search.search(same, locate: locate)
        await settle("waiting for the router") { !router.calls.isEmpty }
        search.search(same, locate: locate)
        #expect(fetches == 1)
        router.minutes = ["start>b1": 5, "b1>start": 5]
        router.release()
        await settle("finished") { outcome(search) != nil }
        // Once answered, the same conditions can be asked again: the time has moved on.
        search.search(same, locate: locate)
        await settle("asked again") { fetches == 2 }
    }

    /// 2026-09-21 14:13:20 UTC.
    @Test func anEndTimeCountsFromNow() async throws {
        router.minutes = ["start>b1": 5, "b1>start": 5]
        let search = makeSearch()
        search.search(request([building("b1")], limit: .until(hour: 15, minute: 14), mode: .car), locate: places)
        await settle("finished") { outcome(search) != nil }
        #expect(try #require(outcome(search)).suggestions.fitting.map(\.remainingMinutes) == [10])
    }

    @Test func aTimeThatHasPassedAsksForNothing() async {
        let search = makeSearch()
        let passed = request([building("b1")], limit: .until(hour: 14, minute: 0))
        search.search(passed) { _ in
            Issue.record("nothing to locate")
            return .init()
        }
        #expect(search.phase == .timeHasPassed)
        #expect(search.request == passed)
        #expect(!search.isSearching)
    }

    /// Apple Maps refused to say where some buildings are: nothing more is asked, and what
    /// is known so far is not taken for the whole answer.
    @Test func aRefusalWhileLocatingEndsTheSearch() async throws {
        let search = makeSearch()
        search.search(request([building("b1"), building("b2")])) { _ in
            var fetched = places(["place-b1"])
            fetched.refusal = .throttled
            return fetched
        }
        await settle("finished") { outcome(search) != nil }
        let found = try #require(outcome(search))
        #expect(found.refusal == .throttled)
        #expect(found.notAsked.map(\.id) == ["b1"])
        #expect(found.candidates.placeUnknown.map(\.id) == ["b2"])
        #expect(found.suggestions.fitting.isEmpty)
        #expect(router.calls.isEmpty)
    }

    // MARK: Age

    final class Clock {
        var date: Date
        init(_ date: Date) { self.date = date }
    }

    @Test(arguments: [30.0 * 60, 24 * 3600, -1])
    func anOldAnswerIsDropped(_ age: TimeInterval) async {
        router.minutes = ["start>b1": 5, "b1>start": 5]
        let clock = Clock(date)
        let search = FreeTimeSearch(router: router, calendar: calendar, now: { clock.date })
        search.search(request([building("b1")]), locate: places)
        await settle("finished") { outcome(search) != nil }
        clock.date = date.addingTimeInterval(30 * 60 - 1)
        search.dropIfOld()
        #expect(outcome(search) != nil, "still about now")
        clock.date = date.addingTimeInterval(age)
        search.dropIfOld()
        #expect(search.phase == .tooOld)
        #expect(search.request == nil)
        // Asking again brings a new answer.
        search.search(request([building("b1")]), locate: places)
        await settle("finished again") { outcome(search)?.startedAt == clock.date }
    }

    @Test func aPassedTimeIsNotSaidTheNextDay() {
        let clock = Clock(date)
        let search = FreeTimeSearch(router: router, calendar: calendar, now: { clock.date })
        search.search(request([building("b1")], limit: .until(hour: 14, minute: 0)), locate: places)
        clock.date = date.addingTimeInterval(12 * 3600)
        search.dropIfOld()
        #expect(search.phase == .tooOld)
    }

    @Test func onlyAnAnswerCanBeOld() async {
        let clock = Clock(date)
        let search = FreeTimeSearch(router: router, calendar: calendar, now: { clock.date })
        search.dropIfOld()
        #expect(search.phase == .idle)
        search.search(request([building("b1")]), locate: places)
        await settle("waiting for the router") { !router.calls.isEmpty }
        clock.date = date.addingTimeInterval(3600)
        search.dropIfOld()
        #expect(search.isSearching)
        search.cancel()
        search.dropIfOld()
        #expect(search.phase == .idle)
        router.release()
    }

    #if DEBUG
    // MARK: The hook for stopping a search by hand

    @Test func theRouterIsSlowOnlyWhenAsked() {
        for environment in [[:], [FreeTimeFaults.key: ""], [FreeTimeFaults.key: "other"]] {
            #expect(FreeTimeFaults.router(wrapping: router, environment: environment) is FakeRouter)
        }
        #expect(!(FreeTimeFaults.router(wrapping: router, environment: [FreeTimeFaults.key: "slowRoutes"]) is FakeRouter))
        // There and on within the deadline, or the check could not show a finished search.
        #expect(FreeTimeFaults.delay * 2 < .seconds(30))
    }

    /// Slow, but with the real answers, and nothing is asked for after a stop.
    @Test func theSlowRouterAnswersLateAndStops() async throws {
        router.minutes = ["start>b1": 5, "b1>start": 6]
        let slow = FreeTimeFaults.router(
            wrapping: router, delay: .milliseconds(100), environment: [FreeTimeFaults.key: "slowRoutes"]
        )
        let search = FreeTimeSearch(router: slow, calendar: calendar, now: { date })
        search.search(request([building("b1")]), locate: places)
        await settle("asking") { search.phase == .routing(done: 0) }
        #expect(router.calls.isEmpty)
        search.cancel()
        try await Task.sleep(for: .milliseconds(300))
        #expect(search.phase == .idle)
        #expect(router.calls.isEmpty, "stopped before Apple Maps was asked")
        search.search(request([building("b1")]), locate: places)
        await settle("finished") { outcome(search) != nil }
        #expect(try #require(outcome(search)).suggestions.fitting.map(\.backMinutes) == [6])
    }
    #endif
}
