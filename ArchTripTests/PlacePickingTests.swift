import FirebaseFirestore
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

    /// Only the two fields are sent, so a change made on another device stays.
    @Test func linkingSendsOnlyThePlaceIDAndUpdatedAt() throws {
        let building = Building(id: "b1", name: "架空図書館", address: "架空市", note: "メモ", createdAt: date)
        let later = date.addingTimeInterval(60)
        let fields = try PlaceLinkUpdate.fields(identifier: sampleID, building: building, now: later)
        #expect(Set(fields.keys) == ["applePlaceId", "updatedAt"])
        #expect(fields["applePlaceId"] as? String == sampleID)
        #expect((fields["updatedAt"] as? Timestamp)?.dateValue() == later)
        // updatedAt never precedes createdAt (the rules require it).
        let early = try PlaceLinkUpdate.fields(identifier: sampleID, building: building, now: date.addingTimeInterval(-60))
        #expect((early["updatedAt"] as? Timestamp)?.dateValue() == date)
    }

    @Test func anUnusableIDLinksNothing() {
        let building = Building(name: "架空図書館", createdAt: date)
        #expect(PlacePicking.canLink(building, to: sampleID))
        let unusable: [String?] = [nil, "", String(repeating: "A", count: Building.applePlaceIdMaxLength + 1)]
        for identifier in unusable {
            #expect(!PlacePicking.canLink(building, to: identifier))
            #expect(throws: PlaceLinkUpdateError.notLinkable) { try PlaceLinkUpdate.fields(identifier: identifier, building: building) }
        }
    }

    @Test func aPlaceIsNeverReplaced() {
        let building = Building(name: "架空図書館", createdAt: date, applePlaceId: sampleID)
        #expect(!PlacePicking.canLink(building, to: "IOTHER00000000001"))
        #expect(throws: PlaceLinkUpdateError.notLinkable) { try PlaceLinkUpdate.fields(identifier: "IOTHER00000000001", building: building) }
    }
}
