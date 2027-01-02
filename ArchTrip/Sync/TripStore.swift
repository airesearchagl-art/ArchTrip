import FirebaseFirestore
import Foundation

/// Thin Firestore wrapper for the signed-in user's Trips, Events and Buildings.
/// Offline behavior comes from the SDK's persistent cache.
///
/// Queries are deliberately unordered: Firestore's `order(by:)` excludes documents
/// missing the ordered field, which would hide malformed documents instead of
/// reporting them. Callers sort on the client.
final class TripStore: TripDeleting {
    private let db: Firestore

    init(db: Firestore = Firestore.firestore()) {
        self.db = db
    }

    private func trips(uid: String) -> CollectionReference {
        db.collection(TripPath.collection(uid: uid))
    }

    private func events(uid: String, tripID: String) -> CollectionReference {
        db.collection(TripPath.events(uid: uid, tripID: tripID))
    }

    private func buildings(uid: String) -> CollectionReference {
        db.collection(BuildingPath.collection(uid: uid))
    }

    // MARK: Trips

    /// Writes the whole document to the local cache immediately. The completion fires
    /// once the server acknowledges, which can be much later while offline.
    func createTrip(_ trip: Trip, uid: String, serverAcknowledged: @escaping (Error?) -> Void) throws {
        try trips(uid: uid).document(trip.id).setData(from: trip, completion: serverAcknowledged)
    }

    /// Updates every field except `createdAt` (see `DocumentUpdate`). Fails visibly
    /// when the document does not exist.
    func updateTrip(_ trip: Trip, uid: String, serverAcknowledged: @escaping (Error?) -> Void) throws {
        // A Trip has no optional fields, so nothing is ever deleted and no previous copy is needed.
        let fields = try DocumentUpdate.fields(for: trip, replacing: trip)
        trips(uid: uid).document(trip.id).updateData(fields, completion: serverAcknowledged)
    }

    /// One-shot read. `.default` falls back to the cache while offline.
    func fetchTrips(uid: String, source: FirestoreSource = .default) async throws -> QueryResult<Trip> {
        let snapshot = try await trips(uid: uid).getDocuments(source: source)
        return Self.result(snapshot, as: Trip.self)
    }

    func listenTrips(uid: String, onChange: @escaping (Result<QueryResult<Trip>, Error>) -> Void) -> ListenerRegistration {
        Self.listen(trips(uid: uid), as: Trip.self, onChange: onChange)
    }

    // MARK: Events

    func createEvent(_ event: Event, uid: String, serverAcknowledged: @escaping (Error?) -> Void) throws {
        try events(uid: uid, tripID: event.tripId).document(event.id)
            .setData(from: event, completion: serverAcknowledged)
    }

    /// Updates every field except `createdAt`. `previous` is the stored Event being edited:
    /// an optional field (Building link, all-day flag, clock times) is removed only when it
    /// was stored and is nil now (see `DocumentUpdate`).
    func updateEvent(_ event: Event, replacing previous: Event, uid: String, serverAcknowledged: @escaping (Error?) -> Void) throws {
        let fields = try DocumentUpdate.fields(for: event, replacing: previous)
        events(uid: uid, tripID: event.tripId).document(event.id).updateData(fields, completion: serverAcknowledged)
    }

    /// Travel MVP: sets (`setting`) or clears (nil) the Event's travel point with a
    /// two-field update, `travelPoint` and `updatedAt` only (see `TravelPointUpdate`).
    /// Nothing else of the Event is sent, so what another screen or device wrote to it
    /// is left alone. Fails visibly when the document no longer exists.
    func setTravelPoint(_ setting: TravelPointSetting?, event: Event, uid: String, now: Date = Date(), serverAcknowledged: @escaping (Error?) -> Void) throws {
        let fields = try TravelPointUpdate.fields(setting: setting, createdAt: event.createdAt, now: now)
        events(uid: uid, tripID: event.tripId).document(event.id).updateData(fields, completion: serverAcknowledged)
    }

    func deleteEvent(_ event: Event, uid: String, serverAcknowledged: @escaping (Error?) -> Void) {
        events(uid: uid, tripID: event.tripId).document(event.id).delete(completion: serverAcknowledged)
    }

    func fetchEvents(uid: String, tripID: String, source: FirestoreSource = .default) async throws -> QueryResult<Event> {
        let snapshot = try await events(uid: uid, tripID: tripID).getDocuments(source: source)
        return Self.result(snapshot, as: Event.self, validate: Self.eventValidator(tripID: tripID))
    }

    func eventUpdates(uid: String, tripID: String) -> AsyncStream<Result<QueryResult<Event>, Error>> {
        AsyncStream { continuation in
            let registration = Self.listen(
                events(uid: uid, tripID: tripID),
                as: Event.self,
                validate: Self.eventValidator(tripID: tripID)
            ) { continuation.yield($0) }
            continuation.onTermination = { _ in registration.remove() }
        }
    }

    // MARK: Buildings

    func createBuilding(_ building: Building, uid: String, serverAcknowledged: @escaping (Error?) -> Void) throws {
        try buildings(uid: uid).document(building.id).setData(from: building, completion: serverAcknowledged)
    }

    /// Writes whole new documents as one atomic batch: the server takes all of them or none.
    /// The caller keeps the number below Firestore's 500 writes (`BuildingListReader.maxBuildings`).
    func createBuildings(_ newBuildings: [Building], uid: String, serverAcknowledged: @escaping (Error?) -> Void) throws {
        let batch = db.batch()
        for building in newBuildings {
            try batch.setData(from: building, forDocument: buildings(uid: uid).document(building.id))
        }
        batch.commit(completion: serverAcknowledged)
    }

    /// Updates every field except `createdAt`; an optional field that was stored and is nil
    /// now is removed (see `DocumentUpdate`). `previous` is the stored Building being edited.
    func updateBuilding(_ building: Building, replacing previous: Building, uid: String, serverAcknowledged: @escaping (Error?) -> Void) throws {
        let fields = try DocumentUpdate.fields(for: building, replacing: previous)
        buildings(uid: uid).document(building.id).updateData(fields, completion: serverAcknowledged)
    }

    /// Sets the Building's place with a two-field update, `applePlaceId` and `updatedAt`
    /// only (see `PlaceLinkUpdate`). Nothing else of the Building is sent, so what another
    /// screen or device wrote to it is left alone.
    func linkPlace(_ identifier: String?, to building: Building, uid: String, now: Date = Date(), serverAcknowledged: @escaping (Error?) -> Void) throws {
        let fields = try PlaceLinkUpdate.fields(identifier: identifier, building: building, now: now)
        buildings(uid: uid).document(building.id).updateData(fields, completion: serverAcknowledged)
    }

    /// Removes only the Building. Events linking to it keep their snapshot.
    func deleteBuilding(_ building: Building, uid: String, serverAcknowledged: @escaping (Error?) -> Void) {
        buildings(uid: uid).document(building.id).delete(completion: serverAcknowledged)
    }

    func fetchBuildings(uid: String, source: FirestoreSource = .default) async throws -> QueryResult<Building> {
        let snapshot = try await buildings(uid: uid).getDocuments(source: source)
        return Self.result(snapshot, as: Building.self, validate: \.invalidReason)
    }

    func listenBuildings(uid: String, onChange: @escaping (Result<QueryResult<Building>, Error>) -> Void) -> ListenerRegistration {
        Self.listen(buildings(uid: uid), as: Building.self, validate: \.invalidReason, onChange: onChange)
    }

    // MARK: Migration support

    /// Waits until every locally queued write has been acknowledged by the server, or
    /// throws `AccountError.timedOut` at the deadline. Firestore's callback can stay
    /// pending indefinitely while offline, so the wait is bounded by `BoundedWait`.
    func waitForPendingWrites(timeout: Duration) async throws {
        try await BoundedWait.run(timeout: timeout) { done in
            db.waitForPendingWrites(completion: done)
        }
    }

    /// Every Trip, Event and Building document ID, read from the server only
    /// (never the cache), including documents that fail to decode.
    func serverSnapshot(uid: String) async throws -> MigrationSnapshot {
        let trips = try await trips(uid: uid).getDocuments(source: .server)
        var eventIDsByTrip: [String: Set<String>] = [:]
        for trip in trips.documents {
            let events = try await events(uid: uid, tripID: trip.documentID).getDocuments(source: .server)
            eventIDsByTrip[trip.documentID] = Set(events.documents.map(\.documentID))
        }
        let buildings = try await buildings(uid: uid).getDocuments(source: .server)
        return MigrationSnapshot(
            tripIDs: Set(trips.documents.map(\.documentID)),
            eventIDsByTrip: eventIDsByTrip,
            buildingIDs: Set(buildings.documents.map(\.documentID))
        )
    }

    // MARK: Trip deletion (RF-03)

    /// The Trip and every Event document under it, read from the server only. Documents
    /// that fail to decode are listed as unreadable; they are deleted with the Trip.
    func inventory(uid: String, tripID: String) async throws -> TripDeletionInventory {
        let trip = try await trips(uid: uid).document(tripID).getDocument(source: .server)
        let snapshot = try await events(uid: uid, tripID: tripID).getDocuments(source: .server)
        let decoded = Self.result(snapshot, as: Event.self, validate: Self.eventValidator(tripID: tripID))
        return TripDeletionInventory(
            tripExists: trip.exists,
            eventIDs: snapshot.documents.map(\.documentID),
            unreadableEventIDs: decoded.failures.map(\.documentID)
        )
    }

    /// One atomic batch: the given Events and, when `andTrip`, the Trip document. Returns
    /// once the server acknowledges; throws `AccountError.timedOut` at the deadline (the
    /// batch then stays queued locally and may still apply once connected).
    func delete(eventIDs: [String], andTrip: Bool, uid: String, tripID: String, timeout: Duration) async throws {
        let batch = db.batch()
        for eventID in eventIDs {
            batch.deleteDocument(events(uid: uid, tripID: tripID).document(eventID))
        }
        if andTrip {
            batch.deleteDocument(trips(uid: uid).document(tripID))
        }
        try await BoundedWait.run(timeout: timeout) { done in
            batch.commit(completion: done)
        }
    }

    // MARK: Network

    func setNetworkEnabled(_ enabled: Bool) async throws {
        if enabled {
            try await db.enableNetwork()
        } else {
            try await db.disableNetwork()
        }
    }

    // MARK: Decoding

    private static func eventValidator(tripID: String) -> (Event) -> String? {
        { $0.tripId == tripID ? nil : "tripId field does not match parent Trip" }
    }

    private static func listen<Item: Decodable & Identifiable & Sendable>(
        _ query: Query,
        as type: Item.Type,
        validate: @escaping (Item) -> String? = { _ in nil },
        onChange: @escaping (Result<QueryResult<Item>, Error>) -> Void
    ) -> ListenerRegistration where Item.ID == String {
        query.addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
            if let snapshot {
                onChange(.success(result(snapshot, as: type, validate: validate)))
            } else if let error {
                onChange(.failure(error))
            }
        }
    }

    private static func result<Item: Decodable & Identifiable & Sendable>(
        _ snapshot: QuerySnapshot,
        as type: Item.Type,
        validate: (Item) -> String? = { _ in nil }
    ) -> QueryResult<Item> where Item.ID == String {
        let decoded = DocumentDecoding.decode(
            snapshot.documents.map { (id: $0.documentID, data: $0.data()) },
            as: type,
            validate: validate
        )
        return QueryResult(
            items: decoded.items,
            failures: decoded.failures,
            isFromCache: snapshot.metadata.isFromCache,
            hasPendingWrites: snapshot.metadata.hasPendingWrites
        )
    }
}
