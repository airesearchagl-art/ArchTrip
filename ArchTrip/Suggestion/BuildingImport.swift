import Foundation
import Observation

/// One pasted list on its way in: read, checked by the user, added. Held only while the
/// import screen is open; nothing is saved before `add`.
@Observable
final class BuildingImport {
    enum Stage: Equatable {
        case waiting
        case reading
        case refused([BuildingListIssue])
        case checked([BuildingListItem])
        case added(buildingIDs: [String])
    }

    /// How far the stored buildings are known. Adding needs the server's list: one that only
    /// this device holds may miss a building another device added, which would be added twice.
    nonisolated enum StoredBuildings: Equatable {
        case loading
        case failed
        case onlyThisDevice
        case confirmed

        init(hasLoaded: Bool, loadFailed: Bool, isFromCache: Bool) {
            self = loadFailed ? .failed : !hasLoaded ? .loading : isFromCache ? .onlyThisDevice : .confirmed
        }
    }

    /// What the user decided about a row, and what the row was when they did.
    private struct Choice {
        let status: BuildingImportPlan.Status
        let isIncluded: Bool
    }

    private(set) var stage: Stage = .waiting
    private var choices: [Int: Choice] = [:]
    @ObservationIgnored private var readingTask: Task<Void, Never>?

    /// Reads the text away from the main actor: a broken text near the size limit takes
    /// seconds. A newer paste replaces one still being read.
    func read(_ text: String) {
        readingTask?.cancel()
        choices = [:]
        stage = .reading
        readingTask = Task {
            let reading = await Task.detached(priority: .userInitiated) { BuildingListReader.read(text) }.value
            guard !Task.isCancelled else { return }
            switch reading {
            case .items(let items): stage = .checked(items)
            case .refused(let issues): stage = .refused(issues)
            }
        }
    }

    /// The checked list against what is stored now, or nil when there is no checked list.
    func plan(existing: [Building]) -> BuildingImportPlan? {
        guard case .checked(let items) = stage else { return nil }
        return BuildingImportPlan(items: items, existing: existing)
    }

    /// New buildings are included unless the user leaves them out; uncertain ones only when
    /// the user says so. A decision no longer counts once the row means something else.
    func isIncluded(_ index: Int, in plan: BuildingImportPlan) -> Bool {
        let status = plan.rows[index].status
        guard status.isAddable else { return false }
        if let choice = choices[index], choice.status == status { return choice.isIncluded }
        return status == .new
    }

    func setIncluded(_ isIncluded: Bool, at index: Int, in plan: BuildingImportPlan) {
        choices[index] = Choice(status: plan.rows[index].status, isIncluded: isIncluded)
    }

    func includedItems(in plan: BuildingImportPlan) -> [BuildingListItem] {
        plan.rows.indices.filter { isIncluded($0, in: plan) }.map { plan.rows[$0].item }
    }

    /// Hands the included buildings to `save` once. When `save` returns false nothing was
    /// written, and the list stays as it is.
    func add(existing: [Building], now: Date = Date(), save: ([Building]) -> Bool) {
        guard let plan = plan(existing: existing) else { return }
        let buildings = includedItems(in: plan).map { $0.makeBuilding(now: now) }
        guard !buildings.isEmpty, save(buildings) else { return }
        stage = .added(buildingIDs: buildings.map(\.id))
    }
}
