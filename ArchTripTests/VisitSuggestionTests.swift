import Foundation
import Testing
@testable import ArchTrip

/// Every building and place here is made up; the places are points near 0°, 0°.
struct VisitSuggestionTests {
    private let date = Date(timeIntervalSince1970: 1_790_000_000)
    private let start = MapPoint(latitude: 0, longitude: 0)

    private func building(
        _ id: String, address: String = "架空市", minutes: Int = 40, priority: Int = 2, visited: Bool = false
    ) -> Building {
        Building(id: id, name: "架空\(id)", address: address, visitMinutes: minutes, priority: priority, visited: visited, createdAt: date)
    }

    /// A point `steps` × about 1.1 km east of the start.
    private func east(_ steps: Double) -> MapPoint { MapPoint(latitude: 0, longitude: steps / 100) }

    private func times(_ outbound: Double, _ back: Double) -> VisitTravelTimes {
        VisitTravelTimes(outbound: outbound * 60, back: back * 60)
    }

    // MARK: Distance

    @Test func distanceOnTheSphere() {
        let degree = 6_371_000 * Double.pi / 180
        #expect(abs(start.distance(to: MapPoint(latitude: 0, longitude: 1)) - degree) < 0.01)
        #expect(abs(start.distance(to: MapPoint(latitude: 1, longitude: 0)) - degree) < 0.01)
        #expect(start.distance(to: start) == 0)
        // Across the date line, and half as far per degree of longitude at 60° north.
        #expect(abs(MapPoint(latitude: 0, longitude: 179.5).distance(to: MapPoint(latitude: 0, longitude: -179.5)) - degree) < 0.01)
        #expect(abs(MapPoint(latitude: 60, longitude: 0).distance(to: MapPoint(latitude: 60, longitude: 1)) - degree / 2) < 5)
        #expect(abs(start.distance(to: MapPoint(latitude: 0, longitude: 180)) - 180 * degree) < 0.01)
    }

    // MARK: Candidates

    @Test func theNearestFiveAreAskedAbout() {
        let buildings = [6, 2, 5, 1, 7, 3, 4].map { building("b\($0)", priority: $0 > 5 ? 3 : 1) }
        let places = Dictionary(uniqueKeysWithValues: (1...7).map { ("b\($0)", east(Double($0))) })
        let candidates = VisitCandidates(buildings: buildings, city: "架空市", places: places, start: start, freeMinutes: 120)
        #expect(candidates.nearest.map(\.id) == ["b1", "b2", "b3", "b4", "b5"])
    }

    @Test func equalDistancesAreOrderedByID() {
        let candidates = VisitCandidates(
            buildings: [building("b2"), building("b1")], city: "架空市",
            places: ["b1": east(1), "b2": east(-1)], start: start, freeMinutes: 120
        )
        #expect(candidates.nearest.map(\.id) == ["b1", "b2"])
    }

    @Test func visitedBuildingsAndOtherCitiesAreLeftOut() {
        let candidates = VisitCandidates(
            buildings: [building("seen", visited: true), building("other", address: "別の市"), building("none", address: ""), building("here", address: "架空市中央区")],
            city: "架空市", places: ["seen": start, "other": start, "none": start, "here": start], start: start, freeMinutes: 120
        )
        #expect(candidates.nearest.map(\.id) == ["here"])
        #expect(candidates.withoutPlace.isEmpty)
        #expect(candidates.visitTooLong.isEmpty)
    }

    @Test func aBuildingWithoutAPlaceIsReported() {
        // Stored coordinates are not a place (D-022).
        var unlinked = building("b1")
        unlinked.latitude = 0
        unlinked.longitude = 0
        let candidates = VisitCandidates(buildings: [unlinked], city: "架空市", places: [:], start: start, freeMinutes: 120)
        #expect(candidates.nearest.isEmpty)
        #expect(candidates.withoutPlace.map(\.id) == ["b1"])
    }

    /// Near buildings that could never fit must not use up the five requests.
    @Test func visitsLongerThanTheFreeTimeDoNotTakeAPlace() {
        let long = (1...5).map { building("long\($0)", minutes: 51) }
        let places = Dictionary(uniqueKeysWithValues: long.map { ($0.id, east(1)) } + [("far", east(3))])
        let candidates = VisitCandidates(
            buildings: long + [building("far", minutes: 50)], city: "架空市", places: places, start: start, freeMinutes: 60
        )
        #expect(candidates.nearest.map(\.id) == ["far"])
        #expect(candidates.visitTooLong.count == 5)
    }

    @Test func anotherDestinationCountsTowardTheDistance() {
        let places = ["behind": east(-1), "onTheWay": east(5)]
        let buildings = [building("behind"), building("onTheWay")]
        let back = VisitCandidates(buildings: buildings, city: "架空市", places: places, start: start, freeMinutes: 120)
        #expect(back.nearest.map(\.id) == ["behind", "onTheWay"])
        let onward = VisitCandidates(
            buildings: buildings, city: "架空市", places: places, start: start, destination: east(10), freeMinutes: 120
        )
        #expect(onward.nearest.map(\.id) == ["onTheWay", "behind"])
    }

    // MARK: Fitting

    /// The example of the design: 12 minutes there, 40 there, 12 back, 56 of 120 left.
    @Test func aFittingVisitShowsItsMinutes() {
        let result = VisitSuggestions(candidates: [building("b1")], travelTimes: ["b1": times(12, 12)], freeMinutes: 120)
        #expect(result.fitting == [
            VisitSuggestion(building: building("b1"), outboundMinutes: 12, backMinutes: 12, remainingMinutes: 56),
        ])
        #expect(result.notFitting.isEmpty)
        #expect(result.travelUnknown.isEmpty)
    }

    @Test func tenMinutesMustBeLeft() {
        let exact = VisitSuggestions(candidates: [building("b1")], travelTimes: ["b1": times(5, 5)], freeMinutes: 60)
        #expect(exact.fitting.map(\.remainingMinutes) == [10])
        let short = VisitSuggestions(candidates: [building("b1")], travelTimes: ["b1": times(5, 6)], freeMinutes: 60)
        #expect(short.fitting.isEmpty)
        #expect(short.notFitting == [.init(building: building("b1"), missingMinutes: 1)])
    }

    /// Each way is rounded up, so the minutes shown add up and never promise too much.
    @Test func travelIsRoundedUp() {
        let result = VisitSuggestions(
            candidates: [building("b1")], travelTimes: ["b1": VisitTravelTimes(outbound: 301, back: 300)], freeMinutes: 120
        )
        #expect(result.fitting.first?.outboundMinutes == 6)
        #expect(result.fitting.first?.backMinutes == 5)
        #expect(result.fitting.first?.travelMinutes == 11)
        #expect(result.fitting.first?.remainingMinutes == 69)
    }

    @Test func priorityComesFirstThenTheShortestTravel() {
        let candidates = [building("near", priority: 1), building("b", priority: 3), building("a", priority: 3), building("quick", priority: 3)]
        let travel = ["near": times(1, 1), "b": times(8, 12), "a": times(10, 10), "quick": times(9, 2)]
        let result = VisitSuggestions(candidates: candidates, travelTimes: travel, freeMinutes: 120)
        #expect(result.fitting.map(\.building.id) == ["quick", "a", "b", "near"])
    }

    @Test func unusableTravelTimesAreUnknownNotUnfit() {
        let bad: [Double] = [-1, .nan, .infinity, 86_400]
        var travel: [String: VisitTravelTimes] = [:]
        for (index, seconds) in bad.enumerated() {
            travel["out\(index)"] = VisitTravelTimes(outbound: seconds, back: 60)
            travel["back\(index)"] = VisitTravelTimes(outbound: 60, back: seconds)
        }
        let candidates = (travel.keys.sorted() + ["none"]).map { building($0) }
        let result = VisitSuggestions(candidates: candidates, travelTimes: travel, freeMinutes: 120)
        #expect(result.travelUnknown == candidates)
        #expect(result.fitting.isEmpty)
        #expect(result.notFitting.isEmpty)
    }

    @Test(arguments: [0, -30])
    func withoutFreeTimeNothingFits(_ freeMinutes: Int) {
        let candidates = VisitCandidates(
            buildings: [building("b1", minutes: 5)], city: "架空市", places: ["b1": start], start: start, freeMinutes: freeMinutes
        )
        #expect(candidates.nearest.isEmpty)
        let result = VisitSuggestions(candidates: [building("b1", minutes: 5)], travelTimes: ["b1": times(0, 0)], freeMinutes: freeMinutes)
        #expect(result.fitting.isEmpty)
    }

    // MARK: Until a clock time

    @Test func minutesUntilAClockTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 1, hour: 14, minute: 10, second: 30)))
        #expect(FreeTime.minutes(untilHour: 16, minute: 0, now: now, calendar: calendar) == 109)
        #expect(FreeTime.minutes(untilHour: 14, minute: 11, now: now, calendar: calendar) == 0)
        #expect(FreeTime.minutes(untilHour: 14, minute: 10, now: now, calendar: calendar) == nil)
        #expect(FreeTime.minutes(untilHour: 9, minute: 0, now: now, calendar: calendar) == nil)
    }
}
