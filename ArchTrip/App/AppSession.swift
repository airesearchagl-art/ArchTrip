import FirebaseAuth
import FirebaseFirestore
import Foundation
import Observation

/// App-wide Firebase state: the signed-in user, their Trips and Buildings (one
/// listener each), and write results.
///
/// G4: the app never creates an anonymous user. An existing (persisted) user is used
/// as is; with no user the app shows Email/Password sign-in.
@Observable
final class AppSession {
    enum State: Equatable {
        case notConfigured
        case connecting
        case signedOut
        case ready(uid: String)
    }

    struct SaveFailure: Identifiable {
        let id = UUID()
        let detail: String
    }

    private(set) var state: State = .notConfigured
    private(set) var accountKind: AccountKind?
    private(set) var maskedEmail: String?
    private(set) var trips: [Trip] = []
    private(set) var tripFailures: [DecodeFailure] = []
    private(set) var hasLoadedTrips = false
    private(set) var tripsLoadFailed = false
    private(set) var tripsFromCache = false
    private(set) var tripsHavePendingWrites = false
    private(set) var buildings: [Building] = []
    private(set) var buildingFailures: [DecodeFailure] = []
    private(set) var hasLoadedBuildings = false
    private(set) var buildingsLoadFailed = false
    /// The buildings come from this device alone: what other devices added may be missing.
    private(set) var buildingsFromCache = false
    private(set) var isNetworkEnabled = true
    private(set) var saveFailure: SaveFailure?
    /// Developer diagnostics log (English, not user-facing).
    private(set) var log: [String] = []
    /// In-memory Apple Maps place lookups for linked Buildings (v0.2). Nothing it holds
    /// is persisted or logged; it is cleared with the user's data.
    let places = PlaceDirectory(fetcher: MapKitPlaceFetcher())
    /// RF-03: stopped Trip deletions kept on this device until the server confirms them
    /// (Trip IDs and counts only). Read by the Trip list, written by the deletion run.
    let deletionLedger = TripDeletionLedger()

    @ObservationIgnored private(set) var store: TripStore?
    @ObservationIgnored private var authHandle: AuthStateDidChangeListenerHandle?
    @ObservationIgnored private var tripsListener: ListenerRegistration?
    @ObservationIgnored private var buildingsListener: ListenerRegistration?

    var uid: String? {
        if case .ready(let uid) = state { return uid }
        return nil
    }

    func start(firebaseConfigured: Bool) {
        guard firebaseConfigured else {
            state = .notConfigured
            append("GoogleService-Info.plist not bundled; Firebase disabled")
            return
        }
        guard authHandle == nil else { return }
        store = TripStore()
        state = .connecting
        append("Firebase configured")
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            self?.handleAuthChange(user)
        }
    }

    // MARK: Account

    /// Email/Password sign-in for an install without a user (e.g. a second device).
    /// Returns nil on success. The credential is not stored anywhere.
    func signIn(_ input: EmailPasswordInput) async -> SignInFailure? {
        guard store != nil else { return .other(code: 0) }
        do {
            _ = try await Auth.auth().signIn(withEmail: input.email, password: input.password)
            append("Signed in with Email/Password")
            return nil
        } catch {
            let failure = SignInFailure(error: error)
            append("Email/Password sign-in failed: \(failure)")
            return failure
        }
    }

    /// Migration operations bound to the current default user, or nil when not signed in.
    func migrationSteps() -> MigrationSteps? {
        guard let uid, let store else { return nil }
        return .firebase(auth: Auth.auth(), store: store, uid: uid)
    }

    /// Re-reads the current Auth user, e.g. after linking a credential (same UID).
    func refreshAccount() {
        guard store != nil else { return }
        apply(authUser: Auth.auth().currentUser.map(AuthUserSnapshot.init))
    }

    /// Developer log entry with booleans only (no UID, email or document IDs).
    func logMigrationEvidence(_ line: String) {
        append("Migration \(line)")
    }

    func trip(id: String) -> Trip? {
        trips.first { $0.id == id }
    }

    /// Stopped deletions of the signed-in user, most recent first.
    var pendingTripDeletions: [PendingTripDeletion] {
        guard let uid else { return [] }
        return deletionLedger.records(for: uid)
    }

    /// The server operations a Trip deletion runs through: the store, or in a Debug build
    /// launched with `ARCHTRIP_DEBUG_DELETION_FAULT`, the store wrapped by the simulator
    /// fault hook (see `TripDeletionFaults.swift`). Nil without a store.
    var tripDeleter: any TripDeleting {
        guard let store else { return UnavailableTripDeleter() }
        #if DEBUG
        if let faulty = FaultInjectingTripDeleter(wrapping: store) { return faulty }
        #endif
        return store
    }

    func building(id: String) -> Building? {
        buildings.first { $0.id == id }
    }

    // MARK: Writes
    //
    // Creates write the whole document; updates leave `createdAt` alone (RF-01, see
    // `DocumentUpdate`). Each write lands in the local cache at once and reports the
    // server's verdict later through `saveFailure`.

    func createTrip(_ trip: Trip) {
        guard let uid, let store else { return }
        write("create trip \(trip.id.prefix(8))") { try store.createTrip(trip, uid: uid, serverAcknowledged: $0) }
    }

    func updateTrip(_ trip: Trip) {
        guard let uid, let store else { return }
        write("update trip \(trip.id.prefix(8))") { try store.updateTrip(trip, uid: uid, serverAcknowledged: $0) }
    }

    func createEvent(_ event: Event) {
        guard let uid, let store else { return }
        write("create event \(event.id.prefix(8))") { try store.createEvent(event, uid: uid, serverAcknowledged: $0) }
    }

    /// `previous` is the stored Event the editor loaded; see `TripStore.updateEvent`.
    func updateEvent(_ event: Event, replacing previous: Event) {
        guard let uid, let store else { return }
        write("update event \(event.id.prefix(8))") {
            try store.updateEvent(event, replacing: previous, uid: uid, serverAcknowledged: $0)
        }
    }

    func deleteEvent(_ event: Event) {
        guard let uid, let store else { return }
        store.deleteEvent(event, uid: uid) { [weak self] error in
            self?.handleServerResult(error, action: "delete event \(event.id.prefix(8))")
        }
        append("Deleted event \(event.id.prefix(8)) in local cache")
    }

    /// Save state of travel point writes per Event, decided by the server's replies.
    let travelPointWrites = TravelPointWriteTracker()

    /// Travel MVP: sets or clears the Event's travel point by its own two-field update
    /// (`travelPoint` and `updatedAt`; see `TravelPointUpdate`). The write lands in the
    /// local cache at once like every other, and its state is "syncing" until the server
    /// answers; only the latest write of an Event can change what is shown for it, so a
    /// late reply to an earlier write never overwrites a newer operation.
    func setTravelPoint(_ setting: TravelPointSetting?, for event: Event) {
        guard let uid, let store else { return }
        let token = travelPointWrites.begin(eventID: event.id)
        let action = "\(setting == nil ? "clear" : "set") travel point of event \(event.id.prefix(8))"
        let sent = write(action) { done in
            try store.setTravelPoint(setting, event: event, uid: uid) { [weak self] error in
                self?.travelPointWrites.finish(eventID: event.id, token: token, error: error)
                done(error)
            }
        }
        if !sent {
            travelPointWrites.finish(eventID: event.id, token: token, error: TravelPointUpdateError.notWritable)
        }
        #if DEBUG
        if setting == nil { TravelPointFaults.noteCleared(event.id) }
        #endif
    }

    func createBuilding(_ building: Building) {
        guard let uid, let store else { return }
        write("create building \(building.id.prefix(8))") { try store.createBuilding(building, uid: uid, serverAcknowledged: $0) }
    }

    /// The Buildings of one pasted list, all or none. False when nothing was written.
    func createBuildings(_ buildings: [Building]) -> Bool {
        guard let uid, let store else { return false }
        return write("create \(buildings.count) buildings") { try store.createBuildings(buildings, uid: uid, serverAcknowledged: $0) }
    }

    /// `previous` is the stored Building the editor loaded; see `TripStore.updateBuilding`.
    func updateBuilding(_ building: Building, replacing previous: Building) {
        guard let uid, let store else { return }
        write("update building \(building.id.prefix(8))") {
            try store.updateBuilding(building, replacing: previous, uid: uid, serverAcknowledged: $0)
        }
    }

    /// Links a Building to the place the user picked by its own two-field update
    /// (`applePlaceId` and `updatedAt`; see `PlaceLinkUpdate`).
    func linkPlace(_ identifier: String?, to building: Building) {
        guard let uid, let store else { return }
        write("link place of building \(building.id.prefix(8))") {
            try store.linkPlace(identifier, to: building, uid: uid, serverAcknowledged: $0)
        }
    }

    /// Deletes only the Building; Events that link to it are left untouched.
    func deleteBuilding(_ building: Building) {
        guard let uid, let store else { return }
        store.deleteBuilding(building, uid: uid) { [weak self] error in
            self?.handleServerResult(error, action: "delete building \(building.id.prefix(8))")
        }
        append("Deleted building \(building.id.prefix(8)) in local cache")
    }

    func dismissSaveFailure() {
        saveFailure = nil
    }

    /// RF-03: the deletion screen reports its outcome here (a Trip ID prefix and counts,
    /// never titles). The writes themselves go through `TripStore` as one batch each.
    func logTripDeletion(_ line: String) {
        append("Trip deletion \(line)")
    }

    // MARK: Diagnostics

    func readTripsForDiagnostics() async {
        guard let uid, let store else { return }
        do {
            let result = try await store.fetchTrips(uid: uid)
            append("Read \(result.items.count) trips, \(result.failures.count) failures (fromCache=\(result.isFromCache))")
        } catch {
            append("Read failed: \(error.localizedDescription)")
        }
    }

    func setNetworkEnabled(_ enabled: Bool) async {
        guard let store else { return }
        do {
            try await store.setNetworkEnabled(enabled)
            isNetworkEnabled = enabled
            append("Firestore network \(enabled ? "enabled" : "disabled")")
        } catch {
            append("Network toggle failed: \(error.localizedDescription)")
        }
    }

    // MARK: Private

    private func handleAuthChange(_ user: User?) {
        apply(authUser: user.map(AuthUserSnapshot.init))
    }

    /// Applies an Auth state. No user means signed out: there is deliberately no
    /// automatic anonymous sign-in. The same UID (e.g. after linking) keeps listeners.
    func apply(authUser: AuthUserSnapshot?) {
        guard let authUser else {
            detachUserData()
            accountKind = nil
            maskedEmail = nil
            state = .signedOut
            return
        }
        if case .app(let kind) = AuthRoute.route(for: authUser) {
            accountKind = kind
        }
        maskedEmail = authUser.email.map(AccountDisplay.maskedEmail)
        if case .ready(let uid) = state, uid == authUser.uid { return }

        detachUserData()
        state = .ready(uid: authUser.uid)
        append("Signed in (\(accountKind == .anonymous ? "anonymous" : "email/password"))")
        tripsListener = store?.listenTrips(uid: authUser.uid) { [weak self] result in
            self?.applyTrips(result)
        }
        buildingsListener = store?.listenBuildings(uid: authUser.uid) { [weak self] result in
            self?.applyBuildings(result)
        }
    }

    private func detachUserData() {
        tripsListener?.remove()
        tripsListener = nil
        buildingsListener?.remove()
        buildingsListener = nil
        trips = []
        tripFailures = []
        hasLoadedTrips = false
        buildings = []
        buildingFailures = []
        hasLoadedBuildings = false
        buildingsFromCache = false
        places.clear()
    }

    private func applyBuildings(_ result: Result<QueryResult<Building>, Error>) {
        switch result {
        case .success(let snapshot):
            buildings = snapshot.items
            buildingFailures = snapshot.failures
            buildingsFromCache = snapshot.isFromCache
            buildingsLoadFailed = false
            hasLoadedBuildings = true
            // Document references: which places the stored Buildings still refer to.
            places.updateDocumentReferences(Set(snapshot.items.compactMap(\.applePlaceId)))
            for failure in snapshot.failures {
                append("Building \(failure.documentID) failed to decode: \(failure.reason)")
            }
        case .failure(let error):
            buildingsLoadFailed = true
            hasLoadedBuildings = true
            append("Buildings listener error: \(error.localizedDescription)")
        }
    }

    private func applyTrips(_ result: Result<QueryResult<Trip>, Error>) {
        switch result {
        case .success(let snapshot):
            trips = snapshot.items
            tripFailures = snapshot.failures
            tripsFromCache = snapshot.isFromCache
            tripsHavePendingWrites = snapshot.hasPendingWrites
            tripsLoadFailed = false
            hasLoadedTrips = true
            for failure in snapshot.failures {
                append("Trip \(failure.documentID) failed to decode: \(failure.reason)")
            }
        case .failure(let error):
            tripsLoadFailed = true
            hasLoadedTrips = true
            append("Trips listener error: \(error.localizedDescription)")
        }
    }

    /// Returns false when nothing was sent because the operation threw (encoding).
    @discardableResult
    private func write(_ action: String, _ operation: (@escaping (Error?) -> Void) throws -> Void) -> Bool {
        do {
            try operation { [weak self] error in
                self?.handleServerResult(error, action: action)
            }
            append("Wrote \(action) to local cache")
            return true
        } catch {
            reportSaveFailure("Encoding failed for \(action): \(error.localizedDescription)")
            return false
        }
    }

    private func handleServerResult(_ error: Error?, action: String) {
        if let error {
            let error = error as NSError
            reportSaveFailure(
                "Server rejected \(action): \(error.localizedDescription)",
                log: "Server rejected \(action): \(error.localizedDescription) [\(error.domain) \(error.code)]"
            )
        } else {
            append("Server acknowledged \(action)")
        }
    }

    /// Alerts the user with `detail`; the log line may add technical context.
    private func reportSaveFailure(_ detail: String, log: String? = nil) {
        append(log ?? detail)
        saveFailure = SaveFailure(detail: detail)
    }

    private func append(_ message: String) {
        let time = Date().formatted(.dateTime.hour().minute().second().locale(Locale(identifier: "en_US_POSIX")))
        log.insert("\(time) \(message)", at: 0)
        if log.count > 100 { log.removeLast() }
    }
}

/// Stands in before Firebase is configured: every operation reports the server as unreachable.
private struct UnavailableTripDeleter: TripDeleting {
    func waitForPendingWrites(timeout: Duration) async throws { throw AccountError.timedOut }
    func inventory(uid: String, tripID: String) async throws -> TripDeletionInventory {
        throw NSError(domain: "FIRFirestoreErrorDomain", code: 14)
    }
    func delete(eventIDs: [String], andTrip: Bool, uid: String, tripID: String, timeout: Duration) async throws {
        throw NSError(domain: "FIRFirestoreErrorDomain", code: 14)
    }
}
