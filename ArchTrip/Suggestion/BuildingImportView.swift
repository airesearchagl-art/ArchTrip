import SwiftUI
import UIKit

/// Paste a list, look at what would be added, add it, then pick each place. Nothing is
/// saved before "Add".
struct BuildingImportView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var model = BuildingImport()
    @State private var hasCopiedRequest = false

    var body: some View {
        if case .added(let buildingIDs) = model.stage {
            PlacePickingView(buildingIDs: buildingIDs)
        } else {
            NavigationStack {
                List { content }
                    .navigationTitle("Paste a list")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Add") {
                                model.add(existing: session.buildings, save: session.createBuildings)
                            }
                            .disabled(!canAdd)
                        }
                    }
            }
        }
    }

    private var storedBuildings: BuildingImport.StoredBuildings {
        .init(hasLoaded: session.hasLoadedBuildings, loadFailed: session.buildingsLoadFailed, isFromCache: session.buildingsFromCache)
    }

    private var canAdd: Bool {
        guard storedBuildings == .confirmed, let plan = model.plan(existing: session.buildings) else { return false }
        return !model.includedItems(in: plan).isEmpty
    }

    @ViewBuilder
    private var content: some View {
        switch model.stage {
        case .waiting:
            Section {
                pasteButton
            } footer: {
                Text("Paste the list Claude made. Nothing is saved until you add the buildings.")
            }
            requestSection
        case .reading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Reading the list…").foregroundStyle(.secondary)
            }
        case .refused(let issues):
            Section {
                ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                    BuildingListIssueRow(issue: issue)
                }
            } header: {
                Text("This list can't be added")
            } footer: {
                Text("Nothing was added. Ask Claude to fix the list, then paste it again.")
            }
            Section { pasteButton }
            requestSection
        case .checked:
            switch storedBuildings {
            case .loading:
                ProgressView()
            case .failed:
                Label("Couldn't load data", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case .onlyThisDevice, .confirmed:
                if let plan = model.plan(existing: session.buildings) { checkedSections(plan) }
            }
        case .added:
            EmptyView()
        }
    }

    @ViewBuilder
    private func checkedSections(_ plan: BuildingImportPlan) -> some View {
        // Goes by itself once the server answers; the list stays as it is meanwhile.
        if storedBuildings == .onlyThisDevice {
            Section {
                Label("Can't add yet: not connected to the server", systemImage: "wifi.slash")
                    .foregroundStyle(.orange)
            } footer: {
                Text("Buildings added on another device may be missing here and would be added twice. Connect to the network and keep this screen open. You can add the list once it's connected.")
            }
        }
        // A stored building that can't be read can't be compared either.
        if !session.buildingFailures.isEmpty {
            DecodeFailureSection(failures: session.buildingFailures)
        }
        Section {
            ForEach(plan.rows.indices, id: \.self) { index in
                BuildingImportRow(
                    row: plan.rows[index],
                    isIncluded: Binding(
                        get: { model.isIncluded(index, in: plan) },
                        set: { model.setIncluded($0, at: index, in: plan) }
                    )
                )
            }
        } header: {
            Text("Adding \(model.includedItems(in: plan).count) of \(plan.rows.count)")
        } footer: {
            Text("Check the contents. After adding, pick each place from Apple Maps.")
        }
    }

    /// Copies the words that make Claude answer with a list this screen can read. Below the
    /// paste button, because copying replaces a list already on the clipboard.
    private var requestSection: some View {
        Section {
            Button {
                UIPasteboard.general.string = BuildingListRequest.text
                hasCopiedRequest = true
            } label: {
                if hasCopiedRequest {
                    Label("Copied", systemImage: "checkmark")
                } else {
                    Label("Copy the request for Claude", systemImage: "doc.on.doc")
                }
            }
            // "Copied" is shown briefly: the clipboard may hold something else later.
            .task(id: hasCopiedRequest) {
                guard hasCopiedRequest else { return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                hasCopiedRequest = false
            }
        } header: {
            Text("No list yet?")
        } footer: {
            Text("Choose the buildings in a conversation with Claude, then send this request. Copy the list Claude answers with and paste it here. Copying the request replaces what is on the clipboard.")
        }
    }

    /// The system's paste control: the tap itself is the permission. Its action is not
    /// promised to run on the main actor, so it only hands the text over.
    private var pasteButton: some View {
        PasteButton(payloadType: String.self) { @Sendable [model] texts in
            let text = texts.joined(separator: "\n")
            Task { @MainActor in model.read(text) }
        }
    }
}

/// One building of the list as it was read, and what adding it would mean.
private struct BuildingImportRow: View {
    let row: BuildingImportPlan.Row
    @Binding var isIncluded: Bool

    @Environment(AppSession.self) private var session

    var body: some View {
        if row.status.isAddable {
            Toggle(isOn: $isIncluded) { details }
        } else {
            details
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: row.item.name)
                .font(.headline)
                .foregroundStyle(row.status.isAddable ? .primary : .secondary)
            if !row.item.architect.isEmpty || row.item.completedYear != nil {
                Text(verbatim: [row.item.architect, row.item.completedYear.map(String.init) ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
            }
            Label {
                Text(verbatim: row.item.city)
            } icon: {
                Image(systemName: "mappin")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Label("\(row.item.visitMinutes) min", systemImage: "clock")
                // The same words and colours as in the building list.
                let preview = row.item.makeBuilding()
                Text(preview.priorityLabel).foregroundStyle(preview.priorityColor)
            }
            .font(.caption)
            if !row.item.note.isEmpty {
                Text(verbatim: row.item.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            status
                .font(.caption)
        }
        .padding(.vertical, 2)
        .labelStyle(OneLineLabelStyle())
    }

    @ViewBuilder
    private var status: some View {
        switch row.status {
        case .new:
            EmptyView()
        case .registered:
            Label("Already registered. It won't be changed.", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        case .repeatedInList:
            Label("The same building is earlier in this list.", systemImage: "doc.on.doc")
                .foregroundStyle(.secondary)
        case .sameNameElsewhere(let buildingIDs):
            Label("A building with this name is registered. Turn this on only if it's a different one.", systemImage: "questionmark.circle")
                .foregroundStyle(.orange)
            ForEach(buildingIDs.compactMap(session.building(id:))) { stored in
                // A linked building's stored address is not shown, as everywhere else.
                if stored.hasPlace {
                    Text("Registered: \(Text("Linked to Apple Maps"))")
                } else if stored.address.isEmpty {
                    Text("Registered: \(Text("No address"))")
                } else {
                    Text("Registered: \(stored.address)")
                }
            }
            .foregroundStyle(.secondary)
        case .sameNameInList(let position):
            Label("Building \(position) in this list has the same name. Turn this on only if it's a different one.", systemImage: "questionmark.circle")
                .foregroundStyle(.orange)
        }
    }
}

/// The icon and the text on one line, in every row. With the default style, rows with a
/// switch put the icon on a line of its own.
private struct OneLineLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            configuration.icon.accessibilityHidden(true)
            configuration.title
        }
    }
}

/// Why a list was refused, in words the user can hand back to Claude.
private struct BuildingListIssueRow: View {
    let issue: BuildingListIssue

    var body: some View {
        if case .item(let position, let itemIssue) = issue {
            VStack(alignment: .leading, spacing: 2) {
                Text("Building \(position)").font(.headline)
                itemIssue.message.lineLimit(3)
            }
        } else {
            message
        }
    }

    private var message: Text {
        switch issue {
        case .emptyText: Text("There is no text to paste.")
        case .textTooLong: Text("The text is too long.")
        case .notJSON: Text("This can't be read as a list. Copy only the list, without the text around it.")
        case .notABuildingList: Text("This isn't a building list for ArchTrip.")
        case .unsupportedFormat(let format): Text("This version can't read list format \(format).")
        case .noBuildings: Text("The list has no buildings.")
        case .tooManyBuildings(let count): Text("The list has \(count) buildings. Up to \(BuildingListReader.maxBuildings) can be added at once.")
        case .item(_, let itemIssue): itemIssue.message
        }
    }
}

private extension BuildingListItemIssue {
    var message: Text {
        switch self {
        case .notAnObject: Text("This building can't be read.")
        case .unknownField(let name) where Self.isLocation(name):
            Text("The list can't say where a building is (\(name)). You pick the place from Apple Maps after adding.")
        case .unknownField(let name): Text("This item can't be in the list: \(name)")
        case .missing(let field): Text("Missing: \(Text(field.label))")
        case .wrongType(let field): Text("Wrong kind of value: \(Text(field.label))")
        case .invalidValue(let field): Text("Too long, out of range or not allowed: \(Text(field.label))")
        }
    }
}

private extension BuildingListField {
    var label: LocalizedStringKey {
        switch self {
        case .name: "Name"
        case .architect: "Architect"
        case .completedYear: "Completed year"
        case .city: "City"
        case .visitMinutes: "Visit duration"
        case .priority: "Priority"
        case .note: "Note"
        }
    }
}
