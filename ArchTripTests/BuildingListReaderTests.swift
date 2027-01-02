import Foundation
import Testing
@testable import ArchTrip

/// Every building here is made up.
struct BuildingListReaderTests {
    private func list(_ buildings: String, format: String = "1") -> String {
        #"{"archTripBuildingList": \#(format), "buildings": [\#(buildings)]}"#
    }

    private let complete = """
        {"name": "架空図書館", "architect": "架空設計事務所", "completedYear": 2001, "city": "架空市", \
        "visitMinutes": 40, "priority": 3, "note": "開館時間は要確認。\\n出典: 架空のページ"}
        """

    private var completeItem: BuildingListItem {
        BuildingListItem(
            name: "架空図書館", architect: "架空設計事務所", completedYear: 2001, city: "架空市",
            visitMinutes: 40, priority: 3, note: "開館時間は要確認。\n出典: 架空のページ"
        )
    }

    private func itemIssue(_ building: String) -> BuildingListItemIssue? {
        guard case .refused(let issues) = BuildingListReader.read(list(building)), issues.count == 1,
              case .item(position: 1, let issue) = issues[0] else { return nil }
        return issue
    }

    @Test func readsEveryField() {
        #expect(BuildingListReader.read(list(complete)) == .items([completeItem]))
    }

    @Test func optionalFieldsMayBeAbsentOrNull() {
        let expected = BuildingListReading.items([BuildingListItem(name: "架空美術館", city: "架空市")])
        #expect(BuildingListReader.read(list(#"{"name": "架空美術館", "city": "架空市"}"#)) == expected)
        let nulls = #"{"name": "架空美術館", "city": "架空市", "architect": null, "completedYear": null, "visitMinutes": null, "priority": null, "note": null}"#
        #expect(BuildingListReader.read(list(nulls)) == expected)
    }

    @Test func keepsTheOrderOfTheList() {
        let text = list((1...100).map { #"{"name": "架空\#($0)", "city": "架空市"}"# }.joined(separator: ","))
        guard case .items(let items) = BuildingListReader.read(text) else {
            Issue.record("refused")
            return
        }
        #expect(items.map(\.name) == (1...100).map { "架空\($0)" })
    }

    @Test(arguments: ["```json\n", "```\n", "\n\n ```json\r\n"])
    func readsInsideOneCodeBlock(_ opening: String) {
        #expect(BuildingListReader.read(opening + list(complete) + "\n```\n") == .items([completeItem]))
    }

    @Test func trimsText() {
        let reading = BuildingListReader.read(list(#"{"name": "  架空美術館 ", "city": "\n架空市　"}"#))
        #expect(reading == .items([BuildingListItem(name: "架空美術館", city: "架空市")]))
    }

    @Test(arguments: ["", "  \n ", "```\n```"])
    func emptyTextIsRefused(_ text: String) {
        #expect(BuildingListReader.read(text) == .refused([.emptyText]))
    }

    @Test func textThatIsNotAListIsRefused() {
        #expect(BuildingListReader.read("架空図書館、架空市") == .refused([.notJSON]))
        #expect(BuildingListReader.read("どうぞ。\n" + list(complete)) == .refused([.notJSON]))
        #expect(BuildingListReader.read("```json\n" + list(complete) + "\nどうぞ。") == .refused([.notJSON]))
        #expect(BuildingListReader.read(String(list(complete).dropLast())) == .refused([.notJSON]))
        #expect(BuildingListReader.read("[\(complete)]") == .refused([.notABuildingList]))
        #expect(BuildingListReader.read(#"{"buildings": [\#(complete)]}"#) == .refused([.notABuildingList]))
        #expect(BuildingListReader.read(#"{"archTripBuildingList": 1}"#) == .refused([.notABuildingList]))
        #expect(BuildingListReader.read(list(complete, format: #""1""#)) == .refused([.notABuildingList]))
        #expect(BuildingListReader.read(list(complete, format: "true")) == .refused([.notABuildingList]))
        #expect(BuildingListReader.read(#"{"archTripBuildingList": 1, "buildings": {}}"#) == .refused([.notABuildingList]))
        #expect(BuildingListReader.read(#"{"archTripBuildingList": 1, "buildings": [], "trips": []}"#) == .refused([.notABuildingList]))
    }

    @Test func otherFormatsAreRefusedBeforeTheirFields() {
        #expect(BuildingListReader.read(list(complete, format: "2")) == .refused([.unsupportedFormat(2)]))
        #expect(BuildingListReader.read(#"{"archTripBuildingList": 2, "places": []}"#) == .refused([.unsupportedFormat(2)]))
    }

    @Test func countAndSizeAreBounded() {
        #expect(BuildingListReader.read(list("")) == .refused([.noBuildings]))
        let tooMany = Array(repeating: complete, count: 101).joined(separator: ",")
        #expect(BuildingListReader.read(list(tooMany)) == .refused([.tooManyBuildings(101)]))
        #expect(BuildingListReader.read(String(repeating: " ", count: 1_000_001)) == .refused([.textTooLong]))
    }

    /// A list can never bring in a location.
    @Test(arguments: ["latitude", "longitude", "applePlaceId", "address", "visited", "Name"])
    func unknownFieldsAreRefused(_ field: String) {
        #expect(itemIssue(#"{"name": "架空美術館", "city": "架空市", "\#(field)": null}"#) == .unknownField(field))
    }

    /// Only the words shown differ: these say that the place is picked later.
    @Test func fieldsThatSayWhereABuildingIs() {
        for field in ["latitude", "Longitude", "lat", "lng", "lon", "coordinate", "coordinates", "location", "placeID", "applePlaceId"] {
            #expect(BuildingListItemIssue.isLocation(field), "\(field)")
        }
        for field in ["address", "visited", "Name", "", "latitudes"] + BuildingListField.allCases.map(\.rawValue) {
            #expect(!BuildingListItemIssue.isLocation(field), "\(field)")
        }
    }

    @Test func nameAndCityAreRequired() {
        #expect(itemIssue(#"{"city": "架空市"}"#) == .missing(.name))
        #expect(itemIssue(#"{"name": "　 ", "city": "架空市"}"#) == .missing(.name))
        #expect(itemIssue(#"{"name": "架空美術館"}"#) == .missing(.city))
        #expect(itemIssue(#"{"name": "架空美術館", "city": null}"#) == .missing(.city))
        #expect(itemIssue(#""架空美術館""#) == .notAnObject)
    }

    @Test(arguments: [
        (#""name": 1"#, BuildingListField.name), (#""city": ["架空市"]"#, .city), (#""architect": {}"#, .architect),
        (#""note": false"#, .note), (#""completedYear": "2001""#, .completedYear), (#""completedYear": 2001.5"#, .completedYear),
        (#""visitMinutes": "40""#, .visitMinutes), (#""visitMinutes": true"#, .visitMinutes), (#""priority": "high""#, .priority),
    ])
    func wrongTypesAreRefused(_ pair: String, _ field: BuildingListField) {
        let required = [#""name": "架空美術館""#, #""city": "架空市""#].filter { !$0.hasPrefix("\"\(field.rawValue)\"") }
        #expect(itemIssue("{" + (required + [pair]).joined(separator: ", ") + "}") == .wrongType(field))
    }

    @Test(arguments: [
        (BuildingListField.completedYear, [1, 2100], [0, 2101, -5]),
        (.visitMinutes, [5, 480], [4, 481, 0]),
        (.priority, [1, 3], [0, 4]),
    ])
    func numbersHaveTheBuildingsRanges(_ field: BuildingListField, _ valid: [Int], _ invalid: [Int]) {
        for number in valid {
            #expect(itemIssue(#"{"name": "架空美術館", "city": "架空市", "\#(field.rawValue)": \#(number)}"#) == nil)
        }
        for number in invalid {
            #expect(itemIssue(#"{"name": "架空美術館", "city": "架空市", "\#(field.rawValue)": \#(number)}"#) == .invalidValue(field))
        }
    }

    @Test(arguments: [(BuildingListField.name, 200), (.architect, 200), (.city, 300), (.note, 2000)])
    func textsHaveTheBuildingsLengths(_ field: BuildingListField, _ limit: Int) {
        func building(_ length: Int) -> String {
            var fields = ["name": "架空美術館", "city": "架空市"]
            fields[field.rawValue] = String(repeating: "あ", count: length)
            return "{" + fields.map { #""\#($0.key)": "\#($0.value)""# }.joined(separator: ", ") + "}"
        }
        #expect(itemIssue(building(limit)) == nil)
        #expect(itemIssue(building(limit + 1)) == .invalidValue(field))
    }

    @Test func onlyTheNoteMayHaveLineBreaks() {
        #expect(itemIssue(#"{"name": "架空\n美術館", "city": "架空市"}"#) == .invalidValue(.name))
        #expect(itemIssue(#"{"name": "架空美術館", "city": "架空\u2028市"}"#) == .invalidValue(.city))
        #expect(itemIssue(#"{"name": "架空美術館", "city": "架空市", "architect": "a\tb"}"#) == .invalidValue(.architect))
        #expect(itemIssue(#"{"name": "架空美術館", "city": "架空市", "note": "a\u0000b"}"#) == .invalidValue(.note))
        #expect(itemIssue(#"{"name": "架空美術館", "city": "架空市", "note": "a\n\tb"}"#) == nil)
    }

    /// A copied text may hold line separators other than \n, also inside a code block.
    @Test(arguments: ["\u{2028}", "\u{2029}", "\u{85}"])
    func otherLineSeparatorsAreReadInTheNote(_ separator: String) {
        let text = list(#"{"name": "架空美術館", "city": "架空市", "note": "a\#(separator)b"}"#)
        let expected = BuildingListReading.items([BuildingListItem(name: "架空美術館", city: "架空市", note: "a\(separator)b")])
        #expect(BuildingListReader.read(text) == expected)
        #expect(BuildingListReader.read("```json\n\(text)\n```") == expected)
        #expect(BuildingListReader.read("```json\r\n\(text)\r\n```") == expected)
    }

    /// Deep nesting must be refused, not end the app. Read on a thread with the 512 KB stack
    /// of a secondary thread on iOS: the main thread of a test may have more.
    @Test(arguments: [9, 100, 300, 500, 100_000], ["[", #"{"a":"#])
    func deepNestingIsRefusedOnASmallStack(_ depth: Int, _ opening: String) async {
        let value = String(repeating: opening, count: depth) + "1" + String(repeating: opening == "[" ? "]" : "}", count: depth)
        let texts = [value, list(value), list(#"{"name": "架空美術館", "city": "架空市", "note": \#(value)}"#)]
        let readings = await withCheckedContinuation { continuation in
            let thread = Thread { continuation.resume(returning: texts.map(BuildingListReader.read)) }
            thread.stackSize = 512 * 1024
            thread.start()
        }
        #expect(readings == Array(repeating: .refused([.notJSON]), count: 3))
    }

    /// A little nesting is still reported as the field's wrong type.
    @Test func shallowNestingNamesTheField() {
        #expect(itemIssue(#"{"name": "架空美術館", "city": "架空市", "note": [[1]]}"#) == .wrongType(.note))
    }

    /// One bad building refuses the list, and every bad building is named.
    @Test func nothingIsTakenFromAPartlyBadList() {
        let text = list([complete, #"{"name": "架空塔"}"#, complete, #"{"name": "架空橋", "city": "架空市", "priority": 9}"#].joined(separator: ","))
        #expect(BuildingListReader.read(text) == .refused([
            .item(position: 2, .missing(.city)), .item(position: 4, .invalidValue(.priority)),
        ]))
    }

    @Test func makesAWritableBuildingWithoutALocation() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let building = completeItem.makeBuilding(id: "b1", now: now)
        #expect(building == Building(
            id: "b1", name: "架空図書館", architect: "架空設計事務所", completedYear: 2001, address: "架空市",
            visitMinutes: 40, priority: 3, note: "開館時間は要確認。\n出典: 架空のページ", createdAt: now
        ))
        #expect(building.isWritable)
        #expect(!building.hasCoordinate)
        #expect(!building.hasPlace)
        #expect(!building.visited)
    }
}
