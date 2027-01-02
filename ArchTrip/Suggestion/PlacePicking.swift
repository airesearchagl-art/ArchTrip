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

    /// Whether the result the user confirmed can become the building's place. A place that
    /// is already there is never replaced here.
    static func canLink(_ building: Building, to identifier: String?) -> Bool {
        !building.hasPlace && PlaceLink.issue(forIdentifier: identifier) == nil
    }
}
