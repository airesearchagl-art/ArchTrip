import Foundation

/// A point on the map, held only while the free time screen is open. Never stored.
nonisolated struct MapPoint: Hashable, Sendable {
    let latitude: Double
    let longitude: Double

    /// Great-circle distance in metres, on a sphere. Used only to decide which buildings are
    /// worth asking Apple Maps about.
    func distance(to other: MapPoint) -> Double {
        let radius = 6_371_000.0
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let halfLat = (lat2 - lat1) / 2
        let halfLon = (other.longitude - longitude) * .pi / 360
        let h = sin(halfLat) * sin(halfLat) + cos(lat1) * cos(lat2) * sin(halfLon) * sin(halfLon)
        return 2 * radius * asin(min(1, h.squareRoot()))
    }
}

/// The buildings worth asking Apple Maps about, chosen without any request.
///
/// Nearness is a distance, never an address: no city is asked for, and a building whose
/// address is missing or written another way is treated like any other. Every unvisited
/// building ends up in exactly one of the lists, so that none goes missing silently.
nonisolated struct VisitCandidates: Equatable, Sendable {
    /// Apple Maps is asked for the way there and back of this many buildings at most.
    static let limit = 5

    /// Nearest first.
    let nearest: [Building]
    /// Near enough, but behind the nearest `limit`: nothing is known about them.
    let beyondLimit: [Building]
    /// The straight line there and back is already too long for the free time.
    let tooFar: [Building]
    /// The visit alone does not fit the free time, however near the building is.
    let visitTooLong: [Building]
    /// No Apple Maps place has been picked, so they cannot be suggested.
    let withoutPlace: [Building]
    /// A place has been picked, but where it is could not be fetched.
    let placeUnknown: [Building]

    /// - Parameters:
    ///   - places: where each Building is, by Building ID. The caller passes only places
    ///     fetched from Apple Maps by Place ID, never stored coordinates (D-022).
    ///   - destination: where the user has to be afterwards; the start when nil.
    init(
        buildings: [Building], places: [String: MapPoint],
        start: MapPoint, destination: MapPoint? = nil, mode: TravelMode, freeMinutes: Int
    ) {
        let end = destination ?? start
        var near: [(building: Building, distance: Double)] = []
        var tooFar: [Building] = []
        var visitTooLong: [Building] = []
        var withoutPlace: [Building] = []
        var placeUnknown: [Building] = []
        for building in buildings where !building.visited {
            let travelMinutes = freeMinutes - building.visitMinutes - VisitSuggestions.marginMinutes
            if travelMinutes < 0 {
                visitTooLong.append(building)
            } else if !building.hasPlace {
                withoutPlace.append(building)
            } else if let place = places[building.id] {
                let distance = start.distance(to: place) + place.distance(to: end)
                if distance > Double(travelMinutes) * mode.metresPerMinuteAtMost {
                    tooFar.append(building)
                } else {
                    near.append((building, distance))
                }
            } else {
                placeUnknown.append(building)
            }
        }
        near.sort { ($0.distance, $0.building.id) < ($1.distance, $1.building.id) }
        nearest = near.prefix(Self.limit).map(\.building)
        beyondLimit = near.dropFirst(Self.limit).map(\.building)
        self.tooFar = tooFar
        self.visitTooLong = visitTooLong
        self.withoutPlace = withoutPlace
        self.placeUnknown = placeUnknown
    }
}

nonisolated extension TravelMode {
    /// Faster than anyone gets along a straight line, door to door (8, 120 and 320 km/h).
    /// Only tells what is out of reach: whether a building fits is decided by Apple Maps.
    var metresPerMinuteAtMost: Double {
        let kilometresPerHour: Double = switch self {
        case .walk: 8
        case .car: 120
        case .transit: 320
        }
        return kilometresPerHour * 1000 / 60
    }
}

/// The travel times Apple Maps gave for one building.
nonisolated struct VisitTravelTimes: Equatable, Sendable {
    let outbound: TimeInterval
    let back: TimeInterval
}

/// One building that fits, with the minutes that show why.
nonisolated struct VisitSuggestion: Equatable, Sendable {
    let building: Building
    let outboundMinutes: Int
    let backMinutes: Int
    /// What is left of the free time. Includes the margin, so it is never below it.
    let remainingMinutes: Int

    var travelMinutes: Int { outboundMinutes + backMinutes }
}

/// Which candidates fit into the free time. Opening hours are not known here: the screen
/// must say that they have to be checked.
nonisolated struct VisitSuggestions: Equatable, Sendable {
    /// Kept free on top of travel and visit.
    static let marginMinutes = 10

    struct Misfit: Equatable, Sendable {
        let building: Building
        /// How many more minutes of free time it would take.
        let missingMinutes: Int
    }

    /// Highest priority first, then the shortest travel.
    let fitting: [VisitSuggestion]
    let notFitting: [Misfit]
    /// Apple Maps gave no usable time, so nothing is claimed about them.
    let travelUnknown: [Building]

    /// - Parameter travelTimes: by Building ID. A building without an entry is `travelUnknown`.
    init(candidates: [Building], travelTimes: [String: VisitTravelTimes], freeMinutes: Int) {
        var fitting: [VisitSuggestion] = []
        var notFitting: [Misfit] = []
        var travelUnknown: [Building] = []
        for building in candidates {
            guard let times = travelTimes[building.id],
                  let outbound = Self.minutes(times.outbound), let back = Self.minutes(times.back) else {
                travelUnknown.append(building)
                continue
            }
            let remaining = freeMinutes - outbound - building.visitMinutes - back
            if remaining >= Self.marginMinutes {
                fitting.append(VisitSuggestion(
                    building: building, outboundMinutes: outbound, backMinutes: back, remainingMinutes: remaining
                ))
            } else {
                notFitting.append(Misfit(building: building, missingMinutes: Self.marginMinutes - remaining))
            }
        }
        self.fitting = fitting.sorted { lhs, rhs in
            if lhs.building.priority != rhs.building.priority { return lhs.building.priority > rhs.building.priority }
            return (lhs.travelMinutes, lhs.building.id) < (rhs.travelMinutes, rhs.building.id)
        }
        self.notFitting = notFitting
        self.travelUnknown = travelUnknown
    }

    /// Whole minutes, rounded up so that a suggestion never promises more time than there is.
    /// Nil for anything that is not a time of less than a day.
    private static func minutes(_ seconds: TimeInterval) -> Int? {
        guard seconds >= 0, seconds < 86_400 else { return nil }
        return Int((seconds / 60).rounded(.up))
    }
}

nonisolated enum FreeTime {
    /// Whole minutes from `now` until the given clock time today, rounded down. Nil when that
    /// time has passed: the user is asked again rather than given tomorrow.
    static func minutes(untilHour hour: Int, minute: Int, now: Date, calendar: Calendar) -> Int? {
        guard let end = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now), end > now else { return nil }
        return Int(end.timeIntervalSince(now) / 60)
    }
}
