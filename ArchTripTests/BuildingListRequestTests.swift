import Foundation
import Testing
@testable import ArchTrip

/// The words sent to Claude must ask for exactly what the reader accepts.
struct BuildingListRequestTests {
    @Test func theExampleIsReadAsItIsWritten() {
        #expect(BuildingListReader.read(BuildingListRequest.example) == .items([
            BuildingListItem(
                name: "架空図書館", architect: "架空設計事務所", completedYear: 2001, city: "架空市",
                visitMinutes: 40, priority: 3, note: "開館時間の注意と、調べたページ"
            ),
        ]))
    }

    /// Claude answers with a code block like the one in the request.
    @Test func theCodeBlockInTheRequestIsRead() throws {
        let parts = BuildingListRequest.text.components(separatedBy: "```")
        try #require(parts.count == 3)
        guard case .items(let items) = BuildingListReader.read("```\(parts[1])```") else {
            Issue.record("the code block is refused")
            return
        }
        #expect(items.count == 1)
    }

    /// A field added to or renamed in the reader must reach the request too.
    @Test func everyFieldIsShownAndExplained() throws {
        let root = try #require(JSONSerialization.jsonObject(with: Data(BuildingListRequest.example.utf8)) as? [String: Any])
        let building = try #require((root[BuildingListReader.buildingsKey] as? [[String: Any]])?.first)
        #expect(Set(building.keys) == Set(BuildingListField.allCases.map(\.rawValue)))
        let explanation = try #require(BuildingListRequest.text.components(separatedBy: "```").last)
        for field in BuildingListField.allCases {
            #expect(explanation.contains(field.rawValue), "\(field.rawValue)")
        }
    }

    @Test func theLimitsAreTheReadersOwn() {
        let text = BuildingListRequest.text
        #expect(text.contains("見学の分数、5〜480"))
        #expect(text.contains("優先度、1〜3"))
        #expect(text.contains("100件まで"))
        #expect(Building.visitMinutesRange == 5...480 && Building.priorityRange == 1...3 && BuildingListReader.maxBuildings == 100)
    }

    /// A city written in two ways would split the buildings of one city.
    @Test func theCityIsAskedForInOneWay() {
        #expect(BuildingListRequest.text.contains("cityには都道府県を付けず、同じ街はいつも同じ書き方に"))
    }

    /// What the request says may be left out can be left out, and nothing else.
    @Test func onlyNameAndCityAreRequired() {
        func reading(_ fields: String) -> BuildingListReading {
            BuildingListReader.read(#"{"archTripBuildingList": 1, "buildings": [{\#(fields)}]}"#)
        }
        #expect(reading(#""name": "架空塔", "city": "架空市""#) == .items([BuildingListItem(name: "架空塔", city: "架空市")]))
        #expect(reading(#""name": "架空塔""#) == .refused([.item(position: 1, .missing(.city))]))
        #expect(reading(#""city": "架空市""#) == .refused([.item(position: 1, .missing(.name))]))
    }

    /// Pasting the request instead of the answer must not add its example.
    @Test func theRequestItselfIsNotAList() {
        #expect(BuildingListReader.read(BuildingListRequest.text) == .refused([.notJSON]))
    }
}
