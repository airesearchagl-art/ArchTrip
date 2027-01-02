import Foundation

/// One building of a pasted list, checked but not yet saved.
///
/// The list carries a city name instead of a location: the user picks each place from
/// Apple Maps afterwards, and only its Place ID is stored (D-022).
nonisolated struct BuildingListItem: Equatable, Sendable {
    var name: String
    var architect: String = ""
    var completedYear: Int?
    var city: String
    var visitMinutes: Int = Building.defaultVisitMinutes
    var priority: Int = Building.defaultPriority
    var note: String = ""

    /// The Building to save. The city goes into `address`; there is no location yet.
    func makeBuilding(id: String = UUID().uuidString, now: Date = Date()) -> Building {
        Building(
            id: id,
            name: name,
            architect: architect,
            completedYear: completedYear,
            address: city,
            visitMinutes: visitMinutes,
            priority: priority,
            note: note,
            createdAt: now
        )
    }
}

/// Why a pasted list is refused.
nonisolated enum BuildingListIssue: Equatable, Sendable {
    case emptyText
    case textTooLong
    case notJSON
    /// Not an object holding exactly the format number and the buildings.
    case notABuildingList
    case unsupportedFormat(Int)
    case noBuildings
    case tooManyBuildings(Int)
    /// `position` counts from 1, as shown to the user.
    case item(position: Int, BuildingListItemIssue)
}

nonisolated enum BuildingListItemIssue: Equatable, Sendable {
    case notAnObject
    /// A field the format does not have. Coordinates and place IDs land here, so a list can
    /// never bring in a location.
    case unknownField(String)
    case missing(BuildingListField)
    case wrongType(BuildingListField)
    /// Too long, out of range, or a line break or control character where none is allowed.
    case invalidValue(BuildingListField)

    /// Whether an unknown field would say where the building is. Only for the words the
    /// user gets: a list is refused for any unknown field.
    static func isLocation(_ field: String) -> Bool {
        [
            "latitude", "longitude", "lat", "lng", "lon", "coordinate", "coordinates", "location",
            "placeid", "appleplaceid",
        ].contains(field.lowercased())
    }
}

nonisolated enum BuildingListField: String, CaseIterable, Sendable {
    case name, architect, completedYear, city, visitMinutes, priority, note
}

nonisolated enum BuildingListReading: Equatable, Sendable {
    case items([BuildingListItem])
    /// Nothing is taken from a refused list. Every building with a problem is named, with
    /// its first problem.
    case refused([BuildingListIssue])
}

/// Reads the list of buildings that Claude writes and the user pastes
/// (`docs/design/free-time-suggestion.md`). All or nothing: one bad building refuses the
/// whole list. Reading saves nothing.
nonisolated enum BuildingListReader {
    static let formatKey = "archTripBuildingList"
    static let buildingsKey = "buildings"
    static let supportedFormat = 1
    /// Defensive bounds of this project, far above a list made in one conversation.
    static let maxBuildings = 100
    static let maxTextBytes = 1_000_000

    static func read(_ text: String) -> BuildingListReading {
        guard text.utf8.count <= maxTextBytes else { return .refused([.textTooLong]) }
        let body = withoutCodeFence(text)
        guard !body.isEmpty else { return .refused([.emptyText]) }
        guard let root = try? JSONDecoder().decode(PastedJSON.self, from: Data(body.utf8)) else {
            return .refused([.notJSON])
        }
        guard case .object(let list) = root, case .integer(let format)? = list[formatKey] else {
            return .refused([.notABuildingList])
        }
        // Before looking at anything else: a later format may hold other fields.
        guard format == supportedFormat else { return .refused([.unsupportedFormat(format)]) }
        guard list.count == 2, case .array(let values)? = list[buildingsKey] else {
            return .refused([.notABuildingList])
        }
        guard !values.isEmpty else { return .refused([.noBuildings]) }
        guard values.count <= maxBuildings else { return .refused([.tooManyBuildings(values.count)]) }

        var items: [BuildingListItem] = []
        var issues: [BuildingListIssue] = []
        for (index, value) in values.enumerated() {
            do {
                items.append(try item(from: value))
            } catch {
                issues.append(.item(position: index + 1, error.issue))
            }
        }
        return issues.isEmpty ? .items(items) : .refused(issues)
    }

    /// The text inside a Markdown code block when the whole text is one, else the text
    /// itself; surrounding white space removed.
    private static func withoutCodeFence(_ text: String) -> String {
        let trimmed = trim(text)
        guard trimmed.hasPrefix("```"),
              let opening = trimmed.firstIndex(where: \.isNewline), let closing = trimmed.lastIndex(where: \.isNewline),
              trim(String(trimmed[closing...])) == "```" else { return trimmed }
        // Cut out as it is: a U+2028 inside a JSON string must not become a plain line break.
        return trim(String(trimmed[opening...closing]))
    }

    private static func item(from value: PastedJSON) throws(BuildingListItemError) -> BuildingListItem {
        guard case .object(let fields) = value else { throw .init(issue: .notAnObject) }
        let known = Set(BuildingListField.allCases.map(\.rawValue))
        if let unknown = fields.keys.filter({ !known.contains($0) }).min() {
            throw .init(issue: .unknownField(unknown))
        }
        var item = BuildingListItem(
            name: try required(.name, in: fields, maxLength: Building.nameMaxLength),
            city: try required(.city, in: fields, maxLength: Building.addressMaxLength)
        )
        item.architect = try string(.architect, in: fields, maxLength: Building.architectMaxLength) ?? ""
        item.completedYear = try integer(.completedYear, in: fields, range: Building.completedYearRange)
        item.visitMinutes = try integer(.visitMinutes, in: fields, range: Building.visitMinutesRange)
            ?? Building.defaultVisitMinutes
        item.priority = try integer(.priority, in: fields, range: Building.priorityRange) ?? Building.defaultPriority
        item.note = try string(.note, in: fields, maxLength: Building.noteMaxLength, allowsLineBreaks: true) ?? ""
        return item
    }

    private static func required(
        _ field: BuildingListField, in fields: [String: PastedJSON], maxLength: Int
    ) throws(BuildingListItemError) -> String {
        guard let text = try string(field, in: fields, maxLength: maxLength), !text.isEmpty else {
            throw .init(issue: .missing(field))
        }
        return text
    }

    /// The trimmed text of a field, or nil when it is absent or null.
    private static func string(
        _ field: BuildingListField, in fields: [String: PastedJSON], maxLength: Int, allowsLineBreaks: Bool = false
    ) throws(BuildingListItemError) -> String? {
        switch fields[field.rawValue] {
        case nil, .null?:
            return nil
        case .string(let raw)?:
            let text = trim(raw)
            let hasForbiddenCharacter = text.unicodeScalars.contains { scalar in
                if allowsLineBreaks, scalar == "\t" || CharacterSet.newlines.contains(scalar) { return false }
                return scalar.properties.generalCategory == .control || CharacterSet.newlines.contains(scalar)
            }
            guard text.count <= maxLength, !hasForbiddenCharacter else { throw .init(issue: .invalidValue(field)) }
            return text
        default:
            throw .init(issue: .wrongType(field))
        }
    }

    private static func integer(
        _ field: BuildingListField, in fields: [String: PastedJSON], range: ClosedRange<Int>
    ) throws(BuildingListItemError) -> Int? {
        switch fields[field.rawValue] {
        case nil, .null?:
            return nil
        case .integer(let number)?:
            guard range.contains(number) else { throw .init(issue: .invalidValue(field)) }
            return number
        default:
            throw .init(issue: .wrongType(field))
        }
    }

    private static func trim(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private nonisolated struct BuildingListItemError: Error {
    let issue: BuildingListItemIssue
}

/// JSON kept as it was written, so that unknown fields and wrong types are seen rather than
/// skipped.
private nonisolated enum PastedJSON: Decodable {
    case null
    case bool
    case integer(Int)
    case otherNumber
    case string(String)
    case array([PastedJSON])
    case object([String: PastedJSON])

    /// A building's field is at depth 3. Reading is recursive and may run on a thread with a
    /// small stack, so text nested deeper than any list could be is refused before it can
    /// exhaust the stack and end the app.
    private static let maxDepth = 8

    init(from decoder: any Decoder) throws {
        guard decoder.codingPath.count <= Self.maxDepth else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "nested too deeply"))
        }
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if (try? container.decode(Bool.self)) != nil {
            self = .bool
        } else if let number = try? container.decode(Int.self) {
            self = .integer(number)
        } else if (try? container.decode(Double.self)) != nil {
            self = .otherNumber
        } else if let text = try? container.decode(String.self) {
            self = .string(text)
        } else if let values = try? container.decode([PastedJSON].self) {
            self = .array(values)
        } else {
            self = .object(try container.decode([String: PastedJSON].self))
        }
    }
}
