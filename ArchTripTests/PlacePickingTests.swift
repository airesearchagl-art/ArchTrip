import Foundation
import Testing
@testable import ArchTrip

/// Every building here is made up.
struct PlacePickingTests {
    private let date = Date(timeIntervalSince1970: 1_790_000_000)
    private let sampleID = "I63802885C8189B2B"

    @Test func pendingBuildingsAreUnvisitedAndUnlinked() {
        let buildings = [
            Building(id: "low", name: "架空橋", priority: 1, createdAt: date),
            Building(id: "high", name: "架空塔", priority: 3, createdAt: date),
            Building(id: "coordinates", name: "架空館", latitude: 1, longitude: 2, createdAt: date),
            Building(id: "linked", name: "架空堂", createdAt: date, applePlaceId: sampleID),
            Building(id: "visited", name: "架空寺", visited: true, createdAt: date),
        ]
        // Stored coordinates are no place.
        #expect(PlacePicking.pending(in: buildings).map(\.id) == ["high", "coordinates", "low"])
        #expect(PlacePicking.pending(in: []).isEmpty)
    }

    @Test func theFirstSearchIsTheNameWithTheCity() {
        #expect(PlacePicking.query(for: Building(name: "架空図書館", address: "架空市")) == "架空図書館 架空市")
        #expect(PlacePicking.query(for: Building(name: "架空図書館")) == "架空図書館")
    }

    @Test func linkingTakesOnlyThePlaceID() throws {
        let building = Building(
            id: "b1", name: "架空図書館", architect: "架空設計事務所", completedYear: 2001, address: "架空市",
            visitMinutes: 40, priority: 3, note: "メモ", createdAt: date
        )
        let later = date.addingTimeInterval(60)
        let linked = try #require(PlacePicking.linking(building, to: sampleID, now: later))
        var expected = building
        expected.applePlaceId = sampleID
        expected.updatedAt = later
        #expect(linked == expected)
        #expect(linked.isWritable)
        // A clock behind the stored time must not make the building invalid.
        #expect(PlacePicking.linking(building, to: sampleID, now: date.addingTimeInterval(-60))?.updatedAt == date)
    }

    @Test func anUnusableIDLinksNothing() {
        let building = Building(name: "架空図書館", createdAt: date)
        #expect(PlacePicking.linking(building, to: nil) == nil)
        #expect(PlacePicking.linking(building, to: "") == nil)
        #expect(PlacePicking.linking(building, to: String(repeating: "A", count: Building.applePlaceIdMaxLength + 1)) == nil)
    }

    @Test func aPlaceIsNeverReplaced() {
        let building = Building(name: "架空図書館", createdAt: date, applePlaceId: sampleID)
        #expect(PlacePicking.linking(building, to: "IOTHER00000000001") == nil)
    }
}
