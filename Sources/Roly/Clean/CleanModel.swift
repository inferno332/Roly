// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

@MainActor @Observable
final class CleanModel {
    private(set) var items: [CleanCategory: [CleanItem]] = [:] { didSet { countSafe() } }
    /// Large data to look at elsewhere. Never part of a total or a selection.
    private(set) var managed: [ManagedItem] = []
    /// Nil when sessions are not listed.
    private(set) var sessionDays: Int?
    private(set) var freeSpace: Int64?
    private(set) var hasScanned = false
    private(set) var isScanning = false
    /// The user ended the last scan. What it found stays until they scan again.
    private(set) var isStopped = false
    private(set) var isMoving = false
    private(set) var warnings: [String] = []
    private(set) var progress = ScanProgress(steps: [])
    private(set) var result: RemovalResult?
    private(set) var openApps = OpenApps() { didSet { countSafe() } }
    private(set) var isMoleMissing = false
    private(set) var skipped: Skipped?
    var selection: Set<CleanItem.ID> = []
    private var task: Task<Void, Never>?
    private let skipList: ProtectedPaths
    private let orphanScanner: OrphanScanner
    private let runningApps: @Sendable () -> OpenApps

    init(
        skipList: ProtectedPaths = ProtectedPaths(), orphanScanner: OrphanScanner = OrphanScanner(),
        runningApps: @escaping @Sendable () -> OpenApps = { OpenApps.running() }
    ) {
        (self.skipList, self.orphanScanner, self.runningApps) = (skipList, orphanScanner, runningApps)
    }

    /// The last copy of each duplicate. Never offered under another heading.
    private var kept: Set<String> = []
    /// Everything Mole's cache search reported in this scan.
    private var cachePaths: Set<String> = []

    /// The last "Always Skip", kept until the next action so it can be undone.
    struct Skipped { let title: String, paths: Set<String>, items: [CleanItem] }

    var selected: [CleanItem] { items.values.joined().filter { selection.contains($0.id) } }
    /// What moving the selection takes, with nothing counted twice.
    var moving: [CleanItem] { selected.withoutNested }
    var totalSize: Int64 { Array(items.values.joined()).totalSize }
    /// Apps and tools make this again, and no open app uses it.
    private(set) var readySize: Int64 = 0
    /// Safe as well, once the apps that use it have quit.
    private(set) var inUseSize: Int64 = 0
    /// Everything else is for the user to judge.
    var reviewSize: Int64 {
        let all = Array(items.values.joined())
        return all.totalSize - all.rebuildableSize
    }

    /// For the Overview, before the next scan.
    private func saveTotals() {
        UserDefaults.standard.set(Int(readySize), forKey: Self.lastReadyBytesKey)
        UserDefaults.standard.set(Int(inUseSize + reviewSize), forKey: Self.lastReviewBytesKey)
    }

    private func countSafe() {
        let safe = Array(items.values.joined()).rebuildable(whileOpen: openApps)
        if readySize != safe.ready { readySize = safe.ready }
        if inUseSize != safe.inUse { inUseSize = safe.inUse }
    }

    /// With sessions turned off the results stay, since the menu to turn them on is there.
    var hasResults: Bool { !items.isEmpty || !managed.isEmpty || (hasScanned && sessionDays == nil) }

    func items(in scope: CleanScope) -> [CleanItem] { scope.categories.flatMap { items[$0] ?? [] } }

    /// What a click on the whole scope selects: nothing hidden by a search, and nothing an open app uses.
    func selectable(in scope: CleanScope, matching filter: CleanFilter) -> [CleanItem.ID] {
        items(in: scope).filter { filter.matches($0) && openApps.owner(of: $0) == nil }.map(\.id)
    }

    static let hasScannedOnceKey = "cleanHasScannedOnce"
    static let lastReadyBytesKey = "cleanLastReadyBytes"
    static let lastReviewBytesKey = "cleanLastReviewBytes"

    func scan() {
        cancel()
        UserDefaults.standard.set(true, forKey: Self.hasScannedOnceKey)
        managed = []
        cachePaths = []
        sessionDays = SessionAge.saved
        items = [:]
        hasScanned = false
        selection = []
        warnings = []
        result = nil
        skipped = nil
        // Otherwise the page shows the last scan as done until the new one has started.
        progress = .scan(withMole: !isMoleMissing, withSessions: sessionDays != nil)
        isScanning = true
        isStopped = false
        checkMole()
        checkOpenApps()
        task = Task {
            await collect()
            guard !Task.isCancelled else { return }
            isScanning = false
            hasScanned = true
            saveTotals()
            // Nothing is selected here: what moves is the user's own choice.
            Notifier.shared.finished(
                String(localized: "The scan is done"),
                body: String(localized: "\(bytes(readySize)) is safe to clean, \(bytes(reviewSize)) is worth a look."), on: .clean)
        }
    }

    /// Ends the scan for good: coming back to the page must not start it over.
    func stop() {
        isStopped = true
        cancel()
    }

    private func cancel() {
        task?.cancel()
        isScanning = false
    }

    private func collect() async {
        let scanner = CleanScanner()
        let mole = try? MoleCLI.locate()
        let days = sessionDays
        progress = .scan(withMole: mole != nil, withSessions: days != nil)
        // Every search starts at once. Mole takes the longest and reports each section as it starts.
        let sections = AsyncStream.makeStream(of: String.self)
        let watcher = Task { for await name in sections.stream { progress.startCacheSection(name) } }
        defer {
            sections.continuation.finish()
            watcher.cancel()
        }
        await withTaskGroup(of: MoleSearch.self) { group in
            if let mole {
                group.addTask {
                    do { return .caches(try await mole.cleanPreview { sections.continuation.yield($0) }) } catch { return .failed(error) }
                }
                group.addTask {
                    do { return .builds(try await mole.purgePreview()) } catch { return .failed(error) }
                }
            }
            await searchWithoutMole(scanner, olderThan: days)
            // Mole's two searches take the longest. Each is shown as soon as it ends.
            for await search in group where !Task.isCancelled {
                switch search {
                case let .caches(preview): await show(caches: scanner.caches(from: preview.entries), managed: preview.managed)
                case let .builds(entries): await show(builds: scanner.projects(from: entries))
                case let .failed(error):
                    let message = error.localizedDescription
                    if !warnings.contains(message) { warnings.append(message) }
                }
            }
        }
    }

    private enum MoleSearch: Sendable { case caches(CleanPreview), builds([PreviewEntry]), failed(any Error) }

    private func searchWithoutMole(_ scanner: CleanScanner, olderThan days: Int?) async {
        async let found = DuplicateFinder().scan()
        async let large = scanner.largeFiles()
        async let bun = scanner.bunCache()
        // The first look into Downloads and Desktop waits until the user answers macOS.
        async let apps = AppCatalog().installedApps()

        let duplicates = await found
        // A stopped scan must not change what a newer one shows.
        guard !Task.isCancelled else { return }
        // The kept copies must be known before anything else is listed.
        kept = duplicates.kept
        await add(duplicates.items)
        progress.finish(.duplicates)
        await add(await large)
        progress.finish(.largeFiles)
        if let bun = await bun { await add([bun]) }
        let installed = await apps
        async let installers = scanner.installers(installed: installed)
        async let sessions = Self.sessions(scanner, olderThan: days)
        async let orphans = orphanScanner.scan(installed: installed)
        await add(await installers)
        progress.finish(.installers)
        await add(await sessions)
        progress.finish(.sessions)
        // Orphans go before Mole's caches, which can name the same folder.
        await add(await orphans)
        progress.finish(.orphans)
    }

    func show(builds found: [CleanItem]) async {
        await add(found.filter { !cachePaths.contains($0.location) })
        guard !Task.isCancelled else { return }
        progress.finish(.builds)
    }

    /// Mole can list the same folder as a cache and as a build folder. It stays with the caches, whichever search ends first.
    func show(caches found: [CleanItem], managed: [ManagedItem]) async {
        let caches = await found.checkingSync()
        guard !Task.isCancelled else { return }
        cachePaths = Set(found.flatMap(\.requests).map(\.path))
        var all = items
        let builds = all.removeValue(forKey: .project) ?? []
        merge(caches, into: &all)
        merge(builds.filter { !cachePaths.contains($0.location) }, into: &all)
        items = all
        // A cache row can hold more than the build folder that was ticked, so it does not take over the tick.
        selection.subtract(Set(builds.map(\.id)).subtracting((all[.project] ?? []).map(\.id)))
        self.managed = managed.filter { !cachePaths.contains($0.path) }
        progress.finish(.caches)
    }

    private nonisolated static func sessions(_ scanner: CleanScanner, olderThan days: Int?) async -> [CleanItem] {
        guard let days else { return [] }
        return await scanner.aiSessions(olderThan: days)
    }

    /// Puts what a search found on the page, less what may not be offered.
    func add(_ found: [CleanItem]) async {
        let new = await found.checkingSync()
        guard !Task.isCancelled else { return }
        merge(new, into: &items)
    }

    private func merge(_ new: [CleanItem], into items: inout [CleanCategory: [CleanItem]]) {
        // Mole and the orphan search can report the same cache.
        let known = Set(items.values.joined().flatMap(\.requests).map(\.path))
        let usable = new.usable(listed: known, kept: kept, protected: skipList.load())
        items.merge(Dictionary(grouping: usable, by: \.category)) { $0 + $1 }
    }

    /// Searches for sessions again and leaves every other group as it is.
    func listSessions(olderThan days: Int?) {
        cancel()
        SessionAge.saved = days
        sessionDays = days
        skipped = nil
        drop(items[.aiSession] ?? [])
        guard let days else { return }
        progress = ScanProgress(steps: [.sessions])
        isScanning = true
        task = Task {
            await add(await CleanScanner().aiSessions(olderThan: days))
            guard !Task.isCancelled else { return }
            progress.finish(.sessions)
            isScanning = false
        }
    }

    @ObservationIgnored private var lastFreeSpaceCheck: ContinuousClock.Instant?

    func checkFreeSpace() {
        if let last = lastFreeSpaceCheck, last.duration(to: .now) < .seconds(30), freeSpace != nil { return }
        lastFreeSpaceCheck = .now
        Task { [weak self] in
            let free = await Task.detached(priority: .utility) { () -> Int64? in
                var sampler = LiveSampler()
                return sampler.diskUsage().map(\.free)
            }.value
            guard let self, let free else { return }
            if self.freeSpace != free { self.freeSpace = free }
        }
    }

    func checkMole() {
        Task { [weak self] in
            let missing = await Task.detached(priority: .utility) { !MoleCLI.isInstalled }.value
            guard let self else { return }
            if self.isMoleMissing != missing { self.isMoleMissing = missing }
        }
    }

    /// Runs with every launch and quit: files of an open app cannot stay selected.
    func checkOpenApps() {
        guard hasResults || isScanning else { return }
        Task { [weak self] in
            guard let runningApps = self?.runningApps else { return }
            let now = await Task.detached(priority: .userInitiated) { runningApps() }.value
            guard let self else { return }
            let before = self.openApps, all = self.items.values.joined()
            self.openApps = now
            self.selection.subtract(all.filter { now.owner(of: $0) != nil }.map(\.id))
            let freed = all.filter { before.owner(of: $0) != nil && now.owner(of: $0) == nil }
            if !freed.isEmpty { Task { await self.remeasure(freed) } }
        }
    }

    /// An app writes its caches once more when it quits.
    private func remeasure(_ freed: [CleanItem]) async {
        for item in freed {
            let fresh = await item.remeasured()
            guard let list = items[item.category], let index = list.firstIndex(where: { $0 == item }) else { continue }
            if let fresh { items[item.category]?[index] = fresh } else { drop([item]) }
        }
    }

    func quit(_ app: OpenApp) async {
        warnings = []
        let hasQuit = await app.quit()
        checkOpenApps()
        if !hasQuit { warnings = [String(localized: "\(app.name) has not quit. It may be asking you to save changes.")] }
    }

    /// Replaces the selection. Leaves out what a search hides, so nothing is selected unseen.
    func select(_ categories: [CleanCategory], matching filter: CleanFilter) {
        selection = Set(categories.flatMap { items[$0] ?? [] }.filter { filter.matches($0) && openApps.owner(of: $0) == nil }.map(\.id))
    }

    /// Hides the item now and refuses to move it later.
    func protect(_ item: CleanItem) {
        let store = skipList, saved = store.load(), paths = item.skipPaths()
        do {
            try store.save(saved + paths)
            // A skipped folder can hold files of another row.
            let hidden = items.values.joined().filter { row in row.requests.contains { ProtectedPaths.blocks($0.path, paths) } }
            drop(hidden)
            skipped = Skipped(title: item.title, paths: Set(paths).subtracting(saved), items: hidden)
        } catch { warnings = [error.localizedDescription] }
    }

    func undoSkip() {
        guard let last = skipped else { return }
        let store = skipList
        do {
            try store.save(store.load().filter { !last.paths.contains($0) })
            items.merge(Dictionary(grouping: last.items, by: \.category)) { $0 + $1 }
            skipped = nil
        } catch { warnings = [error.localizedDescription] }
    }

    private func drop(_ gone: [CleanItem]) {
        let ids = Set(gone.map(\.id))
        selection.subtract(ids)
        items = items.mapValues { $0.filter { !ids.contains($0.id) } }.filter { !$0.value.isEmpty }
    }

    func dismissResult() { result = nil }


    func moveSelected(using history: HistoryStore) async {
        skipped = nil
        let back = orphanScanner.backAgain(moving)
        drop(back)
        if !back.isEmpty { warnings = back.map { String(localized: "\($0.title) is installed again, so its data was not moved.") } }
        let chosen = moving, ids = selection
        guard !chosen.isEmpty else { return }
        isMoving = true
        defer { isMoving = false }
        let title = chosen.count == 1
            ? String(localized: "Clean up \(chosen[0].title)")
            : String(localized: "Clean up \(chosen.count) groups")
        let runningApps = runningApps
        let outcome = await OperationGate.shared.run(title) {
            await history.remove(chosen.flatMap(\.requests).map(\.removal), title: title) {
                // An app may have opened after the files were selected.
                runningApps().owner(of: $0)?.name
            }
        }
        guard let outcome else { return }
        result = outcome
        // Also drops rows that were not selected but sat inside a moved folder.
        let moved = Set(chosen.flatMap(\.requests).map(\.path)).subtracting(outcome.failures.map(\.path))
        items = items.mapValues { $0.afterMoving(moved) }.filter { !$0.value.isEmpty }
        selection.subtract(ids)
        saveTotals()
    }
}
