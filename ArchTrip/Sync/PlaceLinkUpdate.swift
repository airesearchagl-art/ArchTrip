import FirebaseFirestore
import Foundation

nonisolated enum PlaceLinkUpdateError: Error, Equatable {
    /// The ID can't be stored, or the Building already has a place: nothing is sent.
    case notLinkable
}

/// The fields that link a Building to the place the user picked: its Place ID, exactly as
/// given, and `updatedAt`, nothing else. The rest of the Building is not sent, so a change
/// another device has just made to it is not undone. The server merges the two fields into
/// the stored document and validates the result as a whole (the rules).
nonisolated enum PlaceLinkUpdate {
    static let fieldName = "applePlaceId"
    static let updatedAtField = "updatedAt"

    static func fields(identifier: String?, building: Building, now: Date = Date()) throws -> [String: Any] {
        guard let identifier, PlacePicking.canLink(building, to: identifier) else { throw PlaceLinkUpdateError.notLinkable }
        return [fieldName: identifier, updatedAtField: Timestamp(date: max(now, building.createdAt))]
    }
}
