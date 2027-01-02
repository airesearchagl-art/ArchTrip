import MapKit
import SwiftUI

/// The buildings whose place is still to be picked, one tap each. The list is fixed when it
/// opens, so a building stays in view after its place is picked.
struct PlacePickingView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var buildingIDs: [String]

    init(buildingIDs: [String]) {
        _buildingIDs = State(initialValue: buildingIDs)
    }

    private var buildings: [Building] {
        buildingIDs.compactMap(session.building(id:))
    }

    var body: some View {
        NavigationStack {
            List {
                // The app's own alert can't appear over this sheet.
                if session.saveFailure != nil {
                    Label("The server didn't accept the change, so it was undone on this device.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                Section {
                    // One kind of row throughout, and a destination that belongs to the
                    // stack: a row changing while its building is open must not disturb the
                    // way back.
                    ForEach(buildings) { building in
                        NavigationLink(value: PlacePickRoute(buildingID: building.id)) {
                            row(building)
                        }
                        .disabled(building.hasPlace)
                    }
                } header: {
                    Text("Places picked: \(buildings.filter(\.hasPlace).count) of \(buildings.count)")
                } footer: {
                    Text("Pick each place from the Apple Maps results. You can stop here and go on later from the + menu.")
                }
            }
            .navigationTitle("Pick places")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: PlacePickRoute.self) { route in
                if let building = session.building(id: route.buildingID) {
                    PlacePickView(building: building)
                } else {
                    ContentUnavailableView("This building is no longer available", systemImage: "building.columns")
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ building: Building) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: building.name)
            if building.hasPlace {
                Label("Linked to Apple Maps", systemImage: "mappin.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else if !building.address.isEmpty {
                Text(verbatim: building.address)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct PlacePickRoute: Hashable {
    let buildingID: String
}

/// Apple Maps results for one building. The search starts by itself, because opening this
/// screen asks for it. A picked result is confirmed on a map before its ID is saved.
private struct PlacePickView: View {
    let building: Building

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var query: String
    @State private var search = PlaceSearch(searcher: MapKitPlaceSearcher())
    @State private var candidate: PlaceResult?
    @State private var isFinished = false

    init(building: Building) {
        self.building = building
        _query = State(initialValue: PlacePicking.query(for: building))
    }

    private var results: [PlaceResult] {
        PlaceSearchKind.allCases.flatMap { kind -> [PlaceResult] in
            if case .results(let results) = search.state(of: kind) { return results }
            return []
        }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Search for a place or address", text: $query)
                        .submitLabel(.search)
                        .onSubmit { search.search(query) }
                    if search.isSearching {
                        ProgressView()
                    } else {
                        Button("Search") { search.search(query) }
                            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .buttonStyle(.borderless)
                    }
                }
            } footer: {
                Text("Search Apple Maps and link a place. Only its ID is saved.")
            }
            // Apple's addresses below are shown together with their map.
            if !results.isEmpty {
                Section {
                    Map {
                        ForEach(results) { result in
                            Marker(result.name, systemImage: "building.columns.fill", coordinate: result.coordinate)
                        }
                    }
                    .allowsHitTesting(false)
                    .frame(height: 200)
                    .listRowInsets(EdgeInsets())
                    // New results frame the map again.
                    .id(results.map(\.id))
                }
            }
            if search.isActive {
                PlaceSearchSections(search: search) { candidate = $0 }
            }
        }
        .navigationTitle(Text(verbatim: building.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !search.isActive { search.search(query) }
        }
        .onChange(of: query) { search.queryChanged(query) }
        .onDisappear { search.cancel() }
        // Leaves once the confirmation is gone: one transition at a time.
        .sheet(item: $candidate, onDismiss: { if isFinished { dismiss() } }) { candidate in
            PlaceCandidateView(
                candidate: candidate,
                duplicates: PlaceLink.duplicates(of: candidate.allIdentifiers, in: session.buildings, excluding: building.id),
                onLink: { link(candidate) },
                onBack: { self.candidate = nil }
            )
        }
    }

    /// Saves only the ID. The building is looked up as it is stored now: one deleted or
    /// linked in the meantime is left alone.
    private func link(_ candidate: PlaceResult) {
        if let stored = session.building(id: building.id), PlacePicking.canLink(stored, to: candidate.identifier) {
            session.linkPlace(candidate.identifier, to: stored)
        }
        isFinished = true
        self.candidate = nil
    }
}
