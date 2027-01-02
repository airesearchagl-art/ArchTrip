import Foundation

/// What saving a read list would do, shown to the user before anything is saved.
nonisolated struct BuildingImportPlan: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case new
        /// The same name in the same city is stored already. Never overwritten, never added again.
        case registered(buildingID: String)
        /// The same name and city appear earlier in the list. Not added twice.
        case repeatedInList
        /// The same name is stored with another city or none (a Building linked to Apple Maps
        /// often has no address), so only the user can tell whether it is the same building.
        /// Not added unless the user says so.
        case sameNameElsewhere(buildingIDs: [String])
        /// The same name appears earlier in the list with another city, which may be another
        /// way to write the same one (架空 and 架空市). Not added unless the user says so.
        /// `position` is the first such building, counted from 1.
        case sameNameInList(position: Int)

        /// Whether the user may add the building at all.
        var isAddable: Bool {
            switch self {
            case .new, .sameNameElsewhere, .sameNameInList: true
            case .registered, .repeatedInList: false
            }
        }
    }

    struct Row: Equatable, Sendable {
        let item: BuildingListItem
        let status: Status
    }

    let rows: [Row]

    /// The items that need no decision from the user.
    var newItems: [BuildingListItem] {
        rows.filter { $0.status == .new }.map(\.item)
    }

    init(items: [BuildingListItem], existing: [Building]) {
        let storedByName = Dictionary(grouping: existing) { BuildingMatching.key($0.name) }
        var seen: Set<[String]> = []
        var firstPosition: [String: Int] = [:]
        rows = items.enumerated().map { index, item in
            let name = BuildingMatching.key(item.name)
            guard seen.insert([name, BuildingMatching.key(item.city)]).inserted else {
                return Row(item: item, status: .repeatedInList)
            }
            let earlier = firstPosition[name]
            firstPosition[name] = earlier ?? index + 1
            let sameName = (storedByName[name] ?? []).sorted { $0.id < $1.id }
            if let stored = sameName.first(where: { BuildingMatching.isIn(city: item.city, address: $0.address) }) {
                return Row(item: item, status: .registered(buildingID: stored.id))
            }
            if !sameName.isEmpty {
                return Row(item: item, status: .sameNameElsewhere(buildingIDs: sameName.map(\.id)))
            }
            return Row(item: item, status: earlier.map { .sameNameInList(position: $0) } ?? .new)
        }
    }
}

/// How names and cities are compared. Used only for comparing; stored text is never changed.
nonisolated enum BuildingMatching {
    /// Ignores upper and lower case, full and half width, and white space.
    static func key(_ text: String) -> String {
        String(String.UnicodeScalarView(
            text.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars.filter { !$0.properties.isWhitespace }
        ))
    }

    /// Whether `address` is the city itself or an address starting with it. Only the start
    /// counts: 東京都 contains 京都.
    static func isIn(city: String, address: String) -> Bool {
        let city = key(city)
        return !city.isEmpty && key(address).hasPrefix(city)
    }
}
