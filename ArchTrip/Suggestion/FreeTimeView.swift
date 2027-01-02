import MapKit
import SwiftUI

/// "I have two hours here: what can I go and see?" Independent of the Trips: the user says
/// where they start and how long they have. Nothing chosen or answered here is saved.
struct FreeTimeView: View {
    private enum Side: Identifiable {
        case start
        case destination

        var id: Self { self }
    }

    private enum LimitChoice: Hashable {
        case hours(Int)
        case until
    }

    @Environment(AppSession.self) private var session
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @State private var start: TravelPoint?
    /// Where to go after the visit; back to the start when nil.
    @State private var destination: TravelPoint?
    @State private var limit: LimitChoice = .hours(2)
    @State private var until = Date().addingTimeInterval(2 * 60 * 60)
    @State private var mode: TravelMode = .walk
    @State private var picking: Side?
    @State private var picksPlaces = false
    @State private var search = FreeTimeSearch(router: FreeTimeView.makeRouter())

    private static func makeRouter() -> any TravelRouting {
        #if DEBUG
        return FreeTimeFaults.router(wrapping: MapKitTravelRouter())
        #else
        return MapKitTravelRouter()
        #endif
    }

    private var unvisited: [Building] { session.buildings.filter { !$0.visited } }

    /// What is on screen now. Nil until a starting point is picked.
    private var request: FreeTimeSearch.Request? {
        guard let start else { return nil }
        let searchLimit: FreeTimeSearch.Limit = switch limit {
        case .hours(let hours): .hours(hours)
        case .until: .until(hour: calendar.component(.hour, from: until), minute: calendar.component(.minute, from: until))
        }
        return .init(start: start, destination: destination, limit: searchLimit, mode: mode, buildings: unvisited)
    }

    var body: some View {
        Group {
            if !session.hasLoadedBuildings {
                ProgressView()
            } else if unvisited.isEmpty, session.buildingsFromCache {
                // An empty copy on this device doesn't mean that there are none.
                ContentUnavailableView(
                    "Buildings not loaded yet",
                    systemImage: "wifi.slash",
                    description: Text("Not connected to the server, and no building to visit is stored on this device.")
                )
            } else if unvisited.isEmpty, session.buildingFailures.isEmpty, !session.buildingsLoadFailed {
                ContentUnavailableView(
                    "No buildings to visit",
                    systemImage: "building.columns",
                    description: Text("Add buildings you want to visit in the Architecture tab.")
                )
            } else {
                form
            }
        }
        .navigationTitle("Free time")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $picking) { side in
            PointPickerView { point in
                switch side {
                case .start: start = point
                case .destination: destination = point
                }
            }
        }
        .sheet(isPresented: $picksPlaces) {
            PlacePickingView(buildingIDs: PlacePicking.pending(in: session.buildings).map(\.id))
        }
        // A search for other conditions is abandoned; an answer already shown is marked.
        .onChange(of: request) { search.cancel() }
        .onDisappear { search.cancel() }
        // An answer is about leaving now: looked at when it appears, every minute after, and
        // on the way back to the app.
        .task(id: search.phase) {
            while !Task.isCancelled {
                search.dropIfOld()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { search.dropIfOld() }
        }
    }

    private var form: some View {
        Form {
            if session.buildingsLoadFailed {
                Label("Couldn't load data", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            // A building that can't be read can't be suggested either.
            if !session.buildingFailures.isEmpty {
                DecodeFailureSection(failures: session.buildingFailures)
            }
            pointsSection
            conditionsSection
            searchSection
            answer
        }
    }

    // MARK: Conditions

    private var pointsSection: some View {
        Section {
            if let start {
                MapPreview(title: start.name, coordinate: start.coordinate, systemImage: "figure.walk.departure")
                    .frame(height: 120)
                    .listRowInsets(EdgeInsets())
                LabeledContent("Starting point") { Text(verbatim: start.name) }
                Button("Change the starting point") { picking = .start }
                if let destination {
                    MapPreview(title: destination.name, coordinate: destination.coordinate, systemImage: "flag.checkered")
                        .frame(height: 120)
                        .listRowInsets(EdgeInsets())
                    LabeledContent("After the visit") { Text(verbatim: destination.name) }
                    Button("Return to the starting point instead") { self.destination = nil }
                } else {
                    LabeledContent("After the visit") { Text("Back to the starting point") }
                    Button("Go on to another place instead") { picking = .destination }
                }
            } else {
                Button("Pick the starting point", systemImage: "mappin.and.ellipse") { picking = .start }
            }
        } footer: {
            Text("Search for the station or hotel you start from. It isn't saved.")
        }
    }

    private var conditionsSection: some View {
        Section {
            Picker("Free time", selection: $limit) {
                Text("\(1) hr").tag(LimitChoice.hours(1))
                Text("\(2) hr").tag(LimitChoice.hours(2))
                Text("\(3) hr").tag(LimitChoice.hours(3))
                Text("Until…").tag(LimitChoice.until)
            }
            .pickerStyle(.segmented)
            if limit == .until {
                DatePicker("Until what time today", selection: $until, displayedComponents: .hourAndMinute)
            }
            Picker("Mode", selection: $mode) {
                Text("Walk").tag(TravelMode.walk)
                Text("Transit").tag(TravelMode.transit)
                Text("Car").tag(TravelMode.car)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Time and mode")
        } footer: {
            if mode == .transit {
                Text("Transit: Apple Maps gives an estimated time only. Open Apple Maps for lines and times.")
            }
        }
    }

    private var searchSection: some View {
        Section {
            Button("Find buildings", systemImage: "magnifyingglass") { find() }
                .disabled(request == nil || search.isSearching)
            switch search.phase {
            case .locating:
                progress(Text("Locating the buildings…"))
            case .routing(let done):
                progress(Text("Checking travel times, nearest first: \(done) done"))
            case .idle, .timeHasPassed, .finished, .tooOld:
                EmptyView()
            }
        } footer: {
            Text("The starting point, any other place you go on to, and the buildings are sent to Apple Maps to get the travel times.")
        }
    }

    private func progress(_ text: Text) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            text
        }
        .foregroundStyle(.secondary)
    }

    private func find() {
        guard let request else { return }
        search.search(request) { [places = session.places] identifiers in
            await places.fetchAll(identifiers)
        }
    }

    // MARK: Answer

    @ViewBuilder
    private var answer: some View {
        if search.phase == .tooOld {
            Section {
                Label("The last answer was cleared because it was old. Search again.", systemImage: "arrow.clockwise")
                    .foregroundStyle(.secondary)
            }
        } else if let answered = search.request, !search.isSearching {
            if answered != request {
                Section {
                    Label("The inputs changed. Search again.", systemImage: "arrow.clockwise")
                        .foregroundStyle(.secondary)
                }
            } else if search.phase == .timeHasPassed {
                Section {
                    Label("That time has already passed today.", systemImage: "clock.badge.exclamationmark")
                        .foregroundStyle(.orange)
                }
            } else if case .finished(let outcome) = search.phase {
                if let refusal = outcome.refusal {
                    refusalSection(refusal)
                } else {
                    fittingSection(outcome, answered)
                }
                notFittingSection(outcome)
                unknownSection(outcome)
                notAskedSection(outcome)
            }
        }
    }

    /// The search ended before anything can be said about what fits.
    private func refusalSection(_ refusal: PlaceFetchFailure) -> some View {
        Section {
            Label {
                if refusal == .offline {
                    Text("Stopped while locating the buildings: no network connection.")
                } else {
                    Text("Stopped while locating the buildings: too many requests to Apple Maps. Try again in a while.")
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .foregroundStyle(.orange)
        }
    }

    private func fittingSection(_ outcome: FreeTimeSearch.Outcome, _ request: FreeTimeSearch.Request) -> some View {
        Section {
            if outcome.suggestions.fitting.isEmpty {
                Text("No building is known to fit into this time.")
                    .foregroundStyle(.secondary)
            } else {
                Label("Opening hours aren't included. Check them before you go.", systemImage: "clock.badge.questionmark")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                ForEach(outcome.suggestions.fitting, id: \.building.id) { suggestion in
                    Button {
                        openDirections(to: suggestion.building, outcome: outcome, request: request)
                    } label: {
                        SuggestionRow(suggestion: suggestion, returns: request.destination == nil)
                    }
                    .accessibilityHint(Text("Opens directions in Apple Maps"))
                }
            }
        } header: {
            Text("Buildings that fit, if you leave at \(DateFormatting.time(outcome.startedAt, locale: locale))")
        } footer: {
            if !outcome.suggestions.fitting.isEmpty {
                Text("Tap a building for directions in Apple Maps. The time left includes \(VisitSuggestions.marginMinutes) minutes to spare.")
            }
        }
    }

    @ViewBuilder
    private func notFittingSection(_ outcome: FreeTimeSearch.Outcome) -> some View {
        if !outcome.suggestions.notFitting.isEmpty {
            Section {
                ForEach(outcome.suggestions.notFitting, id: \.building.id) { misfit in
                    LabeledContent {
                        Text("\(misfit.missingMinutes) min short")
                    } label: {
                        Text(verbatim: misfit.building.name)
                    }
                }
            } header: {
                Text("Doesn't fit")
            }
        }
    }

    @ViewBuilder
    private func unknownSection(_ outcome: FreeTimeSearch.Outcome) -> some View {
        if !outcome.suggestions.travelUnknown.isEmpty {
            Section {
                ForEach(outcome.suggestions.travelUnknown) { building in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: building.name)
                        Text(TravelView.text(for: outcome.failures[building.id] ?? .server))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            } header: {
                Text("Travel time unknown")
            }
        }
    }

    /// Every other building, by the reason why Apple Maps was not asked about it.
    @ViewBuilder
    private func notAskedSection(_ outcome: FreeTimeSearch.Outcome) -> some View {
        let candidates = outcome.candidates
        let groups: [(title: LocalizedStringKey, buildings: [Building])] = [
            (outcome.refusal == nil
                ? "Farther away, not checked: \(outcome.notAsked.count)"
                : "Place found, travel time not checked: \(outcome.notAsked.count)", outcome.notAsked),
            ("Place not picked yet: \(candidates.withoutPlace.count)", candidates.withoutPlace),
            ("Place couldn't be fetched: \(candidates.placeUnknown.count)", candidates.placeUnknown),
            ("Too far for this time: \(candidates.tooFar.count)", candidates.tooFar),
            ("The visit alone takes too long: \(candidates.visitTooLong.count)", candidates.visitTooLong),
        ]
        if groups.contains(where: { !$0.buildings.isEmpty }) {
            Section {
                ForEach(groups.indices.filter { !groups[$0].buildings.isEmpty }, id: \.self) { index in
                    DisclosureGroup {
                        ForEach(groups[index].buildings) { building in
                            NotAskedRow(building: building)
                        }
                    } label: {
                        Text(groups[index].title)
                    }
                }
                if !candidates.withoutPlace.isEmpty {
                    Button("Pick places", systemImage: "mappin.and.ellipse") { picksPlaces = true }
                }
            } header: {
                Text("Not checked")
            } footer: {
                if !outcome.notAsked.isEmpty, outcome.refusal == nil {
                    Text("The search goes from near to far and ends once \(FreeTimeSearch.enough) buildings fit, \(FreeTimeSearch.maxAsked) were checked, or Apple Maps stops answering.")
                }
            }
        }
    }

    /// The fetched place goes as MapKit's own item while it is still held, so Maps shows it
    /// by name.
    private func openDirections(to building: Building, outcome: FreeTimeSearch.Outcome, request: FreeTimeSearch.Request) {
        guard let point = outcome.points[building.id] else { return }
        let item = point.placeID.flatMap { session.places.place(for: $0)?.mapItem }
        MKMapItem.openMaps(
            with: [MapKitTravelRouter.mapItem(for: request.start), item ?? MapKitTravelRouter.mapItem(for: point)],
            launchOptions: [MKLaunchOptionsDirectionsModeKey: MapKitTravelRouter.launchDirectionsMode(for: request.mode)]
        )
    }
}

/// One building that fits, with the minutes that show why.
private struct SuggestionRow: View {
    let suggestion: VisitSuggestion
    /// Whether the way after the visit leads back to the start.
    let returns: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: suggestion.building.name)
                .font(.headline)
                .foregroundStyle(.primary)
            Group {
                if returns {
                    Text("\(suggestion.outboundMinutes) min there, \(suggestion.building.visitMinutes) min visit, \(suggestion.backMinutes) min back")
                } else {
                    Text("\(suggestion.outboundMinutes) min there, \(suggestion.building.visitMinutes) min visit, \(suggestion.backMinutes) min to the next place")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
            HStack(spacing: 12) {
                Text("\(suggestion.remainingMinutes) min left").foregroundStyle(.green)
                Text(suggestion.building.priorityLabel).foregroundStyle(suggestion.building.priorityColor)
            }
            .font(.caption)
            // The user's own words, often about opening hours.
            if !suggestion.building.note.isEmpty {
                Text(verbatim: suggestion.building.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

/// The name, and for a building without a place the address the user stored, so that one
/// whose city is unknown can be told apart. A linked building's address is not shown.
private struct NotAskedRow: View {
    let building: Building

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: building.name)
            if !building.hasPlace {
                (building.address.isEmpty ? Text("No address") : Text(verbatim: building.address))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Picks a point for this screen only. Any result can be chosen: no Place ID is needed to
/// travel from it.
private struct PointPickerView: View {
    let onPick: (TravelPoint) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var search = PlaceSearch(searcher: MapKitPlaceSearcher())

    var body: some View {
        NavigationStack {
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
                }
                PlaceResultsMap(search: search)
                if search.isActive {
                    PlaceSearchSections(search: search, needsIdentifier: false) { result in
                        onPick(TravelPoint(
                            name: result.name.isEmpty ? result.address : result.name,
                            latitude: result.latitude, longitude: result.longitude, placeID: result.identifier
                        ))
                        dismiss()
                    }
                }
            }
            .navigationTitle("Pick a point")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: query) { search.queryChanged(query) }
            .onDisappear { search.cancel() }
        }
    }
}
