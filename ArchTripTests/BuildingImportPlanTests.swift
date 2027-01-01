import Foundation
import Testing
@testable import ArchTrip

/// Every building here is made up.
struct BuildingImportPlanTests {
    private let date = Date(timeIntervalSince1970: 1_790_000_000)

    private func stored(_ id: String, _ name: String, _ address: String) -> Building {
        Building(id: id, name: name, address: address, createdAt: date)
    }

    private func status(_ name: String, _ city: String, existing: [Building]) -> BuildingImportPlan.Status? {
        BuildingImportPlan(items: [BuildingListItem(name: name, city: city)], existing: existing).rows.first?.status
    }

    @Test func aNewNameIsNew() {
        #expect(status("架空図書館", "架空市", existing: []) == .new)
        #expect(status("架空図書館", "架空市", existing: [stored("b1", "架空図書館 別館", "架空市")]) == .new)
    }

    @Test(arguments: ["架空市", "架空市中央区1-1", " 架空 市"])
    func theSameNameInTheSameCityIsRegistered(_ address: String) {
        #expect(status("架空図書館", "架空市", existing: [stored("b1", "架空図書館", address)]) == .registered(buildingID: "b1"))
    }

    @Test func widthCaseAndSpacesAreIgnored() {
        #expect(status("ＡＢＣ　ホール", "架空市", existing: [stored("b1", "abc ﾎｰﾙ", "架空市")]) == .registered(buildingID: "b1"))
    }

    /// Composed and decomposed kana are the same text.
    @Test func unicodeFormsAreIgnored() {
        #expect(status("ガラス館", "架空市", existing: [stored("b1", "カ\u{3099}ラス館", "架空市")]) == .registered(buildingID: "b1"))
    }

    @Test func theSameNameElsewhereIsLeftToTheUser() {
        let existing = [stored("b2", "架空図書館", "別の市"), stored("b1", "架空図書館", "")]
        #expect(status("架空図書館", "架空市", existing: existing) == .sameNameElsewhere(buildingIDs: ["b1", "b2"]))
        let withMatch = existing + [stored("b3", "架空図書館", "架空市")]
        #expect(status("架空図書館", "架空市", existing: withMatch) == .registered(buildingID: "b3"))
    }

    @Test func aCityMustStartTheAddress() {
        #expect(BuildingMatching.isIn(city: "京都", address: "京都市架空区"))
        #expect(!BuildingMatching.isIn(city: "京都", address: "東京都架空区"))
        #expect(!BuildingMatching.isIn(city: " ", address: "京都市架空区"))
        #expect(!BuildingMatching.isIn(city: "京都", address: ""))
    }

    @Test func repeatsInTheListAreAddedOnce() {
        let items = [
            BuildingListItem(name: "架空塔", city: "架空市", priority: 1), BuildingListItem(name: "架空橋", city: "架空市"),
            BuildingListItem(name: "架空 塔", city: "架空市", priority: 3),
        ]
        let plan = BuildingImportPlan(items: items, existing: [])
        #expect(plan.rows.map(\.status) == [.new, .new, .repeatedInList])
        #expect(plan.newItems == [items[0], items[1]])
    }

    /// Another way to write a city must not add the same building twice, whichever comes first.
    @Test(arguments: [["架空", "架空市"], ["架空市", "架空"], ["架空市", "架空県架空市"], ["架空市", "別の市"]])
    func theSameNameWithAnotherCityInTheListIsLeftToTheUser(_ cities: [String]) {
        let other = BuildingListItem(name: "架空橋", city: "架空市")
        let items = [other] + (cities + [cities[1], "遠い市"]).map { BuildingListItem(name: "架空塔", city: $0) }
        let plan = BuildingImportPlan(items: items, existing: [])
        #expect(plan.rows.map(\.status) == [.new, .new, .sameNameInList(position: 2), .repeatedInList, .sameNameInList(position: 2)])
        #expect(plan.newItems == [items[0], items[1]])
    }

    /// What is stored says more than the rest of the list.
    @Test func storedBuildingsComeBeforeTheList() {
        let items = ["架空市", "架空"].map { BuildingListItem(name: "架空塔", city: $0) }
        let registered = BuildingImportPlan(items: items, existing: [stored("b1", "架空塔", "架空市")])
        #expect(registered.rows.map(\.status) == [.registered(buildingID: "b1"), .registered(buildingID: "b1")])
        let elsewhere = BuildingImportPlan(items: items, existing: [stored("b1", "架空塔", "")])
        #expect(elsewhere.rows.map(\.status) == Array(repeating: .sameNameElsewhere(buildingIDs: ["b1"]), count: 2))
    }

    /// Only new buildings are added without a decision; the rows keep the list's order.
    @Test func newItemsLeaveOutEverythingElse() {
        let items = ["架空塔", "架空橋", "架空駅"].map { BuildingListItem(name: $0, city: "架空市") }
        let plan = BuildingImportPlan(items: items, existing: [stored("b1", "架空塔", "架空市"), stored("b2", "架空橋", "")])
        #expect(plan.rows.map(\.item) == items)
        #expect(plan.newItems == [items[2]])
    }
}
