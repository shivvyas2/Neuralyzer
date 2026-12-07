import AppKit
import NeuralyzerKit
import Observation

@MainActor @Observable
final class ScanStore {
    var hasAccess = false
    var results: [CategoryID: CategoryResult] = [:]
    var selection: Set<Item.ID> = []
    var scanning = false
    var used: Int64 = 0
    var total: Int64 = 0
    /// What waits in Downloads and on the Desktop, with the folder each belongs in.
    var proposals: [Proposal] = []
    var organizeSelection: Set<Proposal.ID> = []
    var canUndoOrganize = false

    /// Rebuilt on each use so time cutoffs, like Old Files' 90 days, always count from now.
    private var env: ScanEnvironment { .live() }
    private var polling: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var scanID = 0

    /// Categories with something in them, largest first.
    var categories: [CategoryResult] {
        results.values.sorted { $0.bytes > $1.bytes }
    }

    init() {
        hasAccess = checkAccess()
        refreshSpace()
    }

    func startAccessPolling() {
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let granted = self.checkAccess()
                if granted != self.hasAccess { self.hasAccess = granted }
                if granted { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func checkAccess() -> Bool {
        #if DEBUG
        if Snapshot.assumeAccess { return true }
        #endif
        return Access.hasFullDiskAccess(home: env.home)
    }

    func scan() {
        scanTask?.cancel()
        scanID += 1
        let id = scanID
        scanning = true
        results = [:]
        selection = []
        refreshSpace()
        planOrganize()
        let env = env
        scanTask = Task { [weak self] in
            for await result in DiskScanner().scan(env) {
                guard let self, self.scanID == id else { return }
                self.results[result.id] = result
                self.selection.formUnion(result.items.filter(\.preselected).map(\.id))
            }
            // A newer scan owns the spinner now.
            if self?.scanID == id { self?.scanning = false }
        }
    }

    /// What Neuralyzer suggests cleaning, largest first.
    var recommended: [Recommendation] { recommendations(categories) }

    func selectAllRecommended() {
        selection.formUnion(recommended.flatMap(\.items).map(\.id))
    }

    func items(in category: CategoryID) -> [Item] {
        results[category]?.items ?? []
    }

    func selectedItems(in category: CategoryID) -> [Item] {
        items(in: category).filter { selection.contains($0.id) }
    }

    func toggle(_ item: Item) {
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    func blockers(for items: [Item]) -> [String] {
        runningBlockers(for: items) { bundle in
            !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
        }
    }

    func clean(_ items: [Item]) async -> CleanReport {
        let report = await Cleaner(env: env).clean(items)
        drop(items)
        return report
    }

    /// Deletes for good only what this clean just moved to the Trash.
    func deleteTrashed(_ report: CleanReport) async {
        _ = await Cleaner(env: env).deleteTrashed(report.trashedURLs)
        refreshSpace()
    }

    /// Removes cleaned rows right away, then rescans so sizes are exact.
    private func drop(_ cleaned: [Item]) {
        let ids = Set(cleaned.map(\.id))
        for (id, result) in results {
            let left = result.items.filter { !ids.contains($0.id) }
            results[id] = left.isEmpty ? nil : CategoryResult(id: id, items: left)
        }
        selection.subtract(ids)
        refreshSpace()
    }

    // MARK: Organize

    /// Proposals grouped by the folder they move to, biggest group first.
    var organizeGroups: [(folder: URL, items: [Proposal])] {
        Dictionary(grouping: proposals, by: \.destination)
            .map { (folder: $0.key, items: $0.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }
            .sorted { ($0.items.count, $1.folder.path) > ($1.items.count, $0.folder.path) }
    }

    func planOrganize() {
        let env = env
        Task { [weak self] in
            let list = await OrganizePlanner().plan(env)
            let undo = await Organizer(env: env).lastBatch() != nil
            guard let self else { return }
            // Folders the person picked by hand survive a rescan.
            let chosen = Dictionary(uniqueKeysWithValues: self.retargeted.map { ($0.key, $0.value) })
            self.proposals = list.map { p in chosen[p.id].map { p.moving(to: $0) } ?? p }
            self.organizeSelection = Set(self.proposals.filter(\.confident).map(\.id))
            self.canUndoOrganize = undo
        }
    }

    private var retargeted: [Proposal.ID: URL] = [:]

    func toggle(_ item: Proposal) {
        if organizeSelection.contains(item.id) { organizeSelection.remove(item.id) } else { organizeSelection.insert(item.id) }
    }

    func selectAllProposals(_ on: Bool) {
        organizeSelection = on ? Set(proposals.map(\.id)) : []
    }

    func retarget(_ item: Proposal, to folder: URL) {
        retargeted[item.id] = folder
        proposals = proposals.map { $0.id == item.id ? $0.moving(to: folder) : $0 }
        organizeSelection.insert(item.id)
    }

    func organize(_ items: [Proposal]) async -> OrganizeReport {
        let report = await Organizer(env: env).apply(items)
        let ids = Set(items.map(\.id))
        proposals.removeAll { ids.contains($0.id) }
        organizeSelection.subtract(ids)
        ids.forEach { retargeted[$0] = nil }
        scan()
        return report
    }

    func undoOrganize() async -> OrganizeReport {
        let report = await Organizer(env: env).undoLast()
        scan()
        return report
    }

    func refreshSpace() {
        (used, total) = diskSpace(home: env.home)
    }

    func openFullDiskAccess() {
        NSWorkspace.shared.open(Access.fullDiskAccessURL)
    }
}
