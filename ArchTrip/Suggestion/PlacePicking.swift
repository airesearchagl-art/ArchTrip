import Foundation

/// Pure rules for picking the Apple Maps place of each listed building.
nonisolated enum PlacePicking {
    /// Buildings still to visit without a linked place. Stored coordinates don't count:
    /// where they came from is unknown, so they are never used for a suggestion (D-022).
    static func pending(in buildings: [Building]) -> [Building] {
        BuildingOrdering.sorted(buildings.filter { !$0.hasPlace && !$0.visited })
    }

    /// What to search for first: the name with the city, which the user can change.
    static func query(for building: Building) -> String {
        building.address.isEmpty ? building.name : "\(building.name) \(building.address)"
    }

    /// `building` with the place the user confirmed. Only the Place ID is taken, exactly as
    /// given; nothing else from the result is kept. Nil when the ID can't be stored or the
    /// building already has a place, which is never replaced here.
    static func linking(_ building: Building, to identifier: String?, now: Date = Date()) -> Building? {
        guard !building.hasPlace, PlaceLink.issue(forIdentifier: identifier) == nil else { return nil }
        var linked = building
        linked.applePlaceId = identifier
        linked.updatedAt = max(now, building.createdAt)
        return linked
    }
}
