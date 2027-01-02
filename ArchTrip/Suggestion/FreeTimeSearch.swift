import Foundation
import Observation

/// Finds the buildings that fit into the free time: locates them by Place ID, asks Apple
/// Maps for the way there and on, and keeps the answer in memory. Nothing here is saved.
///
/// Apple Maps is asked about the nearest buildings first and then about farther ones, until
/// `enough` of them fit, `maxAsked` were asked about, or Apple Maps stops answering. What
/// was not asked about is reported, never taken as not fitting.
///
/// Every search carries a token that is never reused, as in `TravelSearch`: whatever
/// arrives after a cancel, a newer search or the deadline changes nothing. At the deadline
/// the buildings Apple Maps has not answered for are reported as unknown, whether or not
/// the router ever returns.
@Observable
final class FreeTimeSearch {
    /// The search ends when this many buildings fit.
    nonisolated static let enough = 5
    /// Two requests per building, and Apple Maps refuses an app that asks too often.
    nonisolated static let maxAsked = 15

    nonisolated enum Limit: Hashable, Sendable {
        case hours(Int)
        /// A clock time today.
        case until(hour: Int, minute: Int)

        /// Nil when the clock time has passed.
        func minutes(from now: Date, calendar: Calendar) -> Int? {
            switch self {
            case .hours(let hours): hours * 60
            case .until(let hour, let minute):
                FreeTime.minutes(untilHour: hour, minute: minute, now: now, calendar: calendar)
            }
        }
    }

    /// Everything an answer depends on. An answer is shown only while this equals what is
    /// on screen.
    nonisolated struct Request: Equatable, Sendable {
        let start: TravelPoint
        /// Where the user has to be afterwards; back at the start when nil.
        let destination: TravelPoint?
        let limit: Limit
        let mode: TravelMode
        let buildings: [Building]
    }

    nonisolated struct Outcome: Equatable, Sendable {
        let candidates: VisitCandidates
        let suggestions: VisitSuggestions
        /// Reachable by distance, but the search ended before them. Nearest first.
        let notAsked: [Building]
        /// Where the candidates are, by Building ID, for handing them to Apple Maps.
        let points: [String: TravelPoint]
        /// Why Apple Maps gave no travel time, by Building ID.
        let failures: [String: PlaceFetchFailure]
        /// The moment the free time is counted from.
        let startedAt: Date
    }

    nonisolated enum Phase: Equatable, Sendable {
        case idle
        case timeHasPassed
        case locating
        /// How many buildings Apple Maps has answered for.
        case routing(done: Int)
        case finished(Outcome)
    }

    private(set) var phase: Phase = .idle
    /// The request `phase` belongs to.
    private(set) var request: Request?

    private let router: any TravelRouting
    private let timeout: Duration
    private let calendar: Calendar
    private let now: () -> Date
    private var token = 0
    private var tasks: [Task<Void, Never>] = []

    init(
        router: any TravelRouting, timeout: Duration = .seconds(30),
        calendar: Calendar = .autoupdatingCurrent, now: @escaping () -> Date = Date.init
    ) {
        self.router = router
        self.timeout = timeout
        self.calendar = calendar
        self.now = now
    }

    var isSearching: Bool {
        switch phase {
        case .locating, .routing: true
        case .idle, .timeHasPassed, .finished: false
        }
    }

    /// - Parameter locate: fetches the places of these Place IDs; one it leaves out could
    ///   not be fetched. Asked only for buildings whose visit fits at all.
    func search(_ request: Request, locate: @escaping (Set<String>) async -> [String: ResolvedPlace]) {
        if isSearching, request == self.request { return }
        cancelInFlight()
        self.request = request
        let startedAt = now()
        guard let freeMinutes = request.limit.minutes(from: startedAt, calendar: calendar) else {
            phase = .timeHasPassed
            return
        }
        phase = .locating
        let current = token
        let wanted = request.buildings.filter {
            !$0.visited && $0.visitMinutes + VisitSuggestions.marginMinutes <= freeMinutes
        }
        tasks.append(Task {
            let places = await locate(Set(wanted.compactMap(\.applePlaceId)))
            guard current == self.token else { return }
            var points: [String: TravelPoint] = [:]
            for building in wanted {
                guard let placeID = building.applePlaceId, let place = places[placeID] else { continue }
                points[building.id] = TravelPoint(
                    name: building.name, latitude: place.latitude, longitude: place.longitude, placeID: placeID
                )
            }
            self.route(request, points: points, startedAt: startedAt, freeMinutes: freeMinutes)
        })
    }

    /// Stops a search in flight; an answer already shown stays.
    func cancel() {
        guard isSearching else { return }
        cancelInFlight()
        phase = .idle
        request = nil
    }

    // MARK: Private

    private func route(_ request: Request, points: [String: TravelPoint], startedAt: Date, freeMinutes: Int) {
        let candidates = VisitCandidates(
            buildings: request.buildings, places: points.mapValues(\.mapPoint),
            start: request.start.mapPoint, destination: request.destination?.mapPoint,
            mode: request.mode, freeMinutes: freeMinutes
        )
        let current = token
        var asked: [Building] = []
        var times: [String: VisitTravelTimes] = [:]
        var failures: [String: PlaceFetchFailure] = [:]

        func suggestions() -> VisitSuggestions {
            VisitSuggestions(candidates: asked, travelTimes: times, freeMinutes: freeMinutes)
        }

        func finish() {
            cancelInFlight()
            for building in asked where times[building.id] == nil && failures[building.id] == nil {
                failures[building.id] = .timeout
            }
            phase = .finished(Outcome(
                candidates: candidates, suggestions: suggestions(),
                notAsked: Array(candidates.reachable.dropFirst(asked.count)),
                points: points, failures: failures, startedAt: startedAt
            ))
        }

        /// Asks about as many more buildings as could still be needed, all at once, and
        /// decides again when every one of them is answered.
        func askMore() {
            let refused = failures.values.contains { $0 == .throttled || $0 == .offline }
            let missing = min(Self.enough - suggestions().fitting.count, Self.maxAsked - asked.count)
            let next = refused ? [] : candidates.reachable.dropFirst(asked.count).prefix(max(0, missing))
            guard !next.isEmpty else { return finish() }
            asked += next
            for building in next {
                guard let point = points[building.id] else { continue }
                tasks.append(Task {
                    let answer = await self.travel(to: point, visitMinutes: building.visitMinutes, in: request, from: startedAt)
                    guard current == self.token else { return }
                    switch answer {
                    case .success(let answered): times[building.id] = answered
                    case .failure(let failure): failures[building.id] = failure
                    }
                    let done = times.count + failures.count
                    self.phase = .routing(done: done)
                    if done == asked.count { askMore() }
                })
            }
        }

        phase = .routing(done: 0)
        tasks.append(Task { [timeout] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, current == self.token else { return }
            finish()
        })
        askMore()
    }

    /// The way there leaving now, then the way on leaving after the visit.
    private func travel(
        to point: TravelPoint, visitMinutes: Int, in request: Request, from startedAt: Date
    ) async -> Result<VisitTravelTimes, PlaceFetchFailure> {
        do {
            let outbound = try await router.route(
                from: request.start, to: point, mode: request.mode, anchor: .departAt(startedAt)
            ).expectedTravelTime
            guard outbound >= 0, outbound < 86_400 else { return .failure(.server) }
            try Task.checkCancellation()
            let back = try await router.route(
                from: point, to: request.destination ?? request.start, mode: request.mode,
                anchor: .departAt(startedAt.addingTimeInterval(outbound + Double(visitMinutes) * 60))
            ).expectedTravelTime
            guard back >= 0, back < 86_400 else { return .failure(.server) }
            return .success(VisitTravelTimes(outbound: outbound, back: back))
        } catch {
            return .failure(MapKitPlaceFetcher.classify(error))
        }
    }

    private func cancelInFlight() {
        token += 1
        for task in tasks { task.cancel() }
        tasks = []
    }
}

private nonisolated extension TravelPoint {
    var mapPoint: MapPoint { MapPoint(latitude: latitude, longitude: longitude) }
}
