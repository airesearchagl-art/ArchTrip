import MapKit
import SwiftUI

/// The results of both Apple Maps searches, listed apart. Used wherever a Building's place
/// is picked; what happens with a tapped result is up to the caller.
struct PlaceSearchSections: View {
    let search: PlaceSearch
    /// Whether a result without a usable Place ID is shown but can't be picked.
    var needsIdentifier = true
    let onPick: (PlaceResult) -> Void

    var body: some View {
        resultSection(.pointOfInterest, title: "Places", empty: "No places found.", failed: "Couldn't search places.")
        resultSection(.address, title: "Addresses", empty: "No addresses found.", failed: "Couldn't search addresses.")
    }

    /// One kind's results, with its own progress, empty and failure states, so one search
    /// failing never hides the other's results.
    private func resultSection(
        _ kind: PlaceSearchKind, title: LocalizedStringKey, empty: LocalizedStringKey, failed: LocalizedStringKey
    ) -> some View {
        Section {
            switch search.state(of: kind) {
            case .idle:
                EmptyView()
            case .searching:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Searching…")
                }
                .foregroundStyle(.secondary)
            case .empty:
                Text(empty)
                    .foregroundStyle(.secondary)
            case .failed:
                Label(failed, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case .results(let results):
                ForEach(results) { result in
                    resultRow(result)
                }
            }
        } header: {
            Text(title)
        }
    }

    /// A result with a usable ID opens the confirmation; one without stays visible, greyed
    /// out, with the reason. The reason comes from the ID, never from the search kind.
    @ViewBuilder
    private func resultRow(_ result: PlaceResult) -> some View {
        let title = result.name.isEmpty ? result.address : result.name
        let subtitle = result.address == title ? "" : result.address
        if needsIdentifier, let issue = result.linkIssue {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).foregroundStyle(.secondary)
                if !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Label(
                    issue == .noIdentifier ? "This result can't be linked to a place." : "This place's ID can't be saved.",
                    systemImage: "nosign"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
            .multilineTextAlignment(.leading)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Can't be linked"))
        } else {
            Button {
                onPick(result)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).foregroundStyle(.primary)
                    if !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
            }
        }
    }
}

/// Where the results of both searches are. Apple's addresses in `PlaceSearchSections` are
/// shown together with this map.
struct PlaceResultsMap: View {
    let search: PlaceSearch

    private var results: [PlaceResult] {
        PlaceSearchKind.allCases.flatMap { kind -> [PlaceResult] in
            if case .results(let results) = search.state(of: kind) { return results }
            return []
        }
    }

    var body: some View {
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
    }
}
