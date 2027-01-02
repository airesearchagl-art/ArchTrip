import Foundation
import Testing
@testable import ArchTrip

/// The import screen's steps without the screen. Every building here is made up.
@MainActor
struct BuildingImportTests {
    private let date = Date(timeIntervalSince1970: 1_790_000_000)
    private let threeBuildings = """
    {"archTripBuildingList": 1, "buildings": [
      {"name": "架空図書館", "city": "架空市", "architect": "架空設計事務所", "visitMinutes": 40},
      {"name": "架空塔", "city": "架空市"},
      {"name": "架空橋", "city": "架空市"}
    ]}
    """

    private func stored(_ id: String, _ name: String, _ address: String) -> Building {
        Building(id: id, name: name, address: address, createdAt: date)
    }

    /// Waits for the reading, which runs away from the main actor.
    private func read(_ text: String, with model: BuildingImport) async throws {
        model.read(text)
        #expect(model.stage == .reading)
        for _ in 0..<1_000 where model.stage == .reading {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(model.stage != .reading)
    }

    private func add(_ model: BuildingImport, existing: [Building] = []) -> [Building] {
        var saved: [Building] = []
        model.add(existing: existing, now: date) { saved += $0; return true }
        return saved
    }

    @Test func nothingIsSavedBeforeAdding() async throws {
        let model = BuildingImport()
        #expect(model.plan(existing: []) == nil)
        #expect(add(model).isEmpty)
        try await read(threeBuildings, with: model)
        #expect(model.plan(existing: [])?.rows.map(\.status) == [.new, .new, .new])

        let saved = add(model)
        #expect(saved.map(\.name) == ["架空図書館", "架空塔", "架空橋"])
        #expect(saved[0].address == "架空市" && saved[0].architect == "架空設計事務所" && saved[0].visitMinutes == 40)
        #expect(saved.allSatisfy { $0.isWritable && $0.createdAt == date && !$0.hasPlace && !$0.hasCoordinate })
        #expect(model.stage == .added(buildingIDs: saved.map(\.id)))
    }

    @Test func addingTwiceSavesOnce() async throws {
        let model = BuildingImport()
        try await read(threeBuildings, with: model)
        #expect(add(model).count == 3)
        #expect(add(model).isEmpty)
    }

    @Test func aFailedSaveKeepsTheList() async throws {
        let model = BuildingImport()
        try await read(threeBuildings, with: model)
        model.add(existing: [], now: date) { _ in false }
        #expect(model.plan(existing: []) != nil)
        #expect(add(model).count == 3)
    }

    @Test func aRefusedListAddsNothingAndCanBeReplaced() async throws {
        let model = BuildingImport()
        try await read(#"{"archTripBuildingList": 1, "buildings": [{"name": "架空塔", "city": "架空市", "latitude": 1}]}"#, with: model)
        #expect(model.stage == .refused([.item(position: 1, .unknownField("latitude"))]))
        #expect(model.plan(existing: []) == nil)
        #expect(add(model).isEmpty)
        try await read(threeBuildings, with: model)
        #expect(add(model).count == 3)
    }

    @Test func aNewerPasteReplacesAnOlderOne() async throws {
        let model = BuildingImport()
        // Long enough to still be read when the next paste comes.
        model.read("[" + String(repeating: "1,", count: 400_000))
        try await read(threeBuildings, with: model)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.plan(existing: [])?.rows.count == 3)
    }

    @Test func registeredBuildingsAreNeverAdded() async throws {
        let model = BuildingImport()
        try await read(threeBuildings, with: model)
        let existing = [stored("b1", "架空塔", "架空市")]
        let plan = try #require(model.plan(existing: existing))
        #expect(!model.isIncluded(1, in: plan))
        model.setIncluded(true, at: 1, in: plan)
        #expect(!model.isIncluded(1, in: plan))
        #expect(add(model, existing: existing).map(\.name) == ["架空図書館", "架空橋"])
    }

    @Test func aRepeatIsNeverAdded() async throws {
        let model = BuildingImport()
        try await read(#"{"archTripBuildingList": 1, "buildings": [{"name": "架空塔", "city": "架空市"}, {"name": "架空 塔", "city": "架空市"}]}"#, with: model)
        let plan = try #require(model.plan(existing: []))
        model.setIncluded(true, at: 1, in: plan)
        #expect(add(model).count == 1)
    }

    @Test func anUncertainBuildingNeedsTheUsersWord() async throws {
        let existing = [stored("b1", "架空塔", "")]
        let model = BuildingImport()
        try await read(threeBuildings, with: model)
        let plan = try #require(model.plan(existing: existing))
        #expect(plan.rows[1].status == .sameNameElsewhere(buildingIDs: ["b1"]))
        #expect(model.includedItems(in: plan).map(\.name) == ["架空図書館", "架空橋"])
        model.setIncluded(true, at: 1, in: plan)
        #expect(add(model, existing: existing).map(\.name) == ["架空図書館", "架空塔", "架空橋"])
    }

    @Test func aNewBuildingCanBeLeftOut() async throws {
        let model = BuildingImport()
        try await read(threeBuildings, with: model)
        let plan = try #require(model.plan(existing: []))
        for index in plan.rows.indices { model.setIncluded(false, at: index, in: plan) }
        #expect(add(model).isEmpty)
        #expect(model.plan(existing: []) != nil, "nothing to add is not an import")
        model.setIncluded(true, at: 2, in: plan)
        #expect(add(model).map(\.name) == ["架空橋"])
    }

    /// Another device may add a building while the list is on screen. A row turned on as new
    /// must not pass as a confirmed uncertain one.
    @Test func aDecisionEndsWhenTheRowMeansSomethingElse() async throws {
        let model = BuildingImport()
        try await read(threeBuildings, with: model)
        let before = try #require(model.plan(existing: []))
        model.setIncluded(false, at: 1, in: before)
        model.setIncluded(true, at: 1, in: before)
        let after = try #require(model.plan(existing: [stored("b1", "架空塔", "別の市")]))
        #expect(!model.isIncluded(1, in: after))
    }

    @Test func aNewPasteForgetsDecisions() async throws {
        let model = BuildingImport()
        try await read(threeBuildings, with: model)
        model.setIncluded(false, at: 0, in: try #require(model.plan(existing: [])))
        try await read(threeBuildings, with: model)
        #expect(add(model).count == 3)
    }

    /// Adding needs the server's list: this device alone may not know what another one added.
    @Test func onlyTheServersListAllowsAdding() {
        typealias Stored = BuildingImport.StoredBuildings
        #expect(Stored(hasLoaded: false, loadFailed: false, isFromCache: false) == .loading)
        #expect(Stored(hasLoaded: true, loadFailed: false, isFromCache: true) == .onlyThisDevice)
        #expect(Stored(hasLoaded: true, loadFailed: false, isFromCache: false) == .confirmed)
        for isFromCache in [true, false] {
            #expect(Stored(hasLoaded: true, loadFailed: true, isFromCache: isFromCache) == .failed)
        }
    }
}
