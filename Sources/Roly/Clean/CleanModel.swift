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
    /// False when no AI tool is used on this Mac. Its group would only ask people what it means.
    private(set) var hasAISessions = false
    private(set) var freeSpace: Int64?
    private(set) var hasScanned = false
    /// Mole has added to the last scan already.
    private(set) var hasSearchedDeeper = false
    private(set) var isScanning = false
    /// The user ended the last scan. What it found stays until they scan again.
    private(set) var isStopped = false
    /// One of Roly's own searches gave up, so the list can lack something.
    private(set) var hasFailedSearch = false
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
    private let buildFolders: BuildFolderFinder
    private let runningApps: @Sendable () -> OpenApps
    private let cachesInUse: @Sendable ([String]) async -> Set<String>
    private let idleDownloads: @Sendable ([String]) async -> Set<String>

    init(
        skipList: ProtectedPaths = ProtectedPaths(), orphanScanner: OrphanScanner = OrphanScanner(),
        buildFolders: BuildFolderFinder = BuildFolderFinder(),
        idleDownloads: @escaping @Sendable ([String]) async -> Set<String> = { await CleanScanner().idleDownloads($0) },
        cachesInUse: @escaping @Sendable ([String]) async -> Set<String> = { await CacheFinder().inUse($0) },
        runningApps: @escaping @Sendable () -> OpenApps = { OpenApps.running() }
    ) {
        (self.skipList, self.orphanScanner) = (skipList, orphanScanner)
        (self.buildFolders, self.cachesInUse, self.runningApps) = (buildFolders, cachesInUse, runningApps)
        self.idleDownloads = idleDownloads
    }

    /// The last copy of each duplicate, and what came out of a listed archive. Never offered under another heading.
    private var kept: Set<String> = []
    /// What Mole must not add in this scan: caches a program uses, and what is in the Trash already.
    private var leftOut: Set<String> = []
    /// The rows that moved, for when they are put back.
    @ObservationIgnored private var movedRows: [CleanItem] = []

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

    /// While a search runs that only adds, what is listed can move already.
    var canMove: Bool { !isMoving && (!isScanning || progress.isReadyToMove) }

    /// With sessions turned off the results stay, since the menu to turn them on is there.
    var hasResults: Bool { !items.isEmpty || !managed.isEmpty || (hasScanned && hasAISessions && sessionDays == nil) }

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
        clear()
        sessionDays = SessionAge.saved
        hasAISessions = CleanScanner().hasAISessions
        // Otherwise the page shows the last scan as done until the new one has started.
        begin(.scan(withSessions: sessionDays != nil))
        isStopped = false
        checkMole()
        checkOpenApps()
        task = Task {
            await collect()
            finish()
        }
    }

    /// Forgets the last scan, but not what moved, which can still be put back.
    func clear() {
        managed = []
        leftOut = []
        kept = []
        items = [:]
        hasScanned = false
        hasFailedSearch = false
        hasSearchedDeeper = false
        selection = []
        warnings = []
        result = nil
        skipped = nil
    }

    private func finish() {
        guard !Task.isCancelled else { return }
        isScanning = false
        hasScanned = true
        saveTotals()
        CleanReminderWatch.saveLook()
        // Nothing is selected here: what moves is the user's own choice.
        Notifier.shared.finished(
            String(localized: "The scan is done"),
            body: String(localized: "\(bytes(readySize)) is safe to clean, \(bytes(reviewSize)) is worth a look."), on: .clean)
    }

    var canSearchDeeper: Bool { hasScanned && !isScanning && !isMoving && !isMoleMissing && !hasSearchedDeeper }

    /// Lets Mole add what Roly's own rules do not name. That takes about three times as long as the scan, so it runs only when asked.
    func searchDeeper() {
        guard canSearchDeeper else { return }
        isStopped = false
        warnings = []
        begin(ScanProgress(steps: [.moreCaches]))
        task = Task {
            await askMole()
            finish()
        }
    }

    private func askMole() async {
        // Mole reports each section as it starts.
        let sections = AsyncStream.makeStream(of: String.self)
        let watcher = Task { for await name in sections.stream { progress.startCacheSection(name) } }
        defer {
            sections.continuation.finish()
            watcher.cancel()
        }
        do {
            show(more: try await MoleCLI.locate().cleanPreview { sections.continuation.yield($0) })
        } catch {
            if !Task.isCancelled { fail(.moreCaches, error) }
        }
    }

    func begin(_ progress: ScanProgress) {
        self.progress = progress
        isScanning = true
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
        let days = sessionDays, buildFolders = buildFolders
        // Every search starts at once.
        await withTaskGroup(of: LongSearch.self) { group in
            group.addTask { .managed(await ManagedData().search()) }
            group.addTask {
                do { return .builds(try await buildFolders.search()) } catch { return .failed(.builds, error) }
            }
            await searchFiles(scanner, olderThan: days)
            // These take the longest. Each is shown as soon as it ends.
            for await search in group where !Task.isCancelled {
                switch search {
                case let .managed(found):
                    showManaged(found)
                    progress.finish(.managed)
                case let .builds(entries):
                    await add(scanner.projects(from: entries))
                    if !Task.isCancelled { progress.finish(.builds) }
                case let .failed(step, error): fail(step, error)
                }
            }
        }
    }

    private enum LongSearch: Sendable { case managed([ManagedItem]), builds([PreviewEntry]), failed(ScanProgress.Step, any Error) }

    /// The search has ended all the same, so nothing waits for it.
    func fail(_ step: ScanProgress.Step, _ error: any Error) {
        let message = error.localizedDescription
        if !warnings.contains(message) { warnings.append(message) }
        if step != .moreCaches { hasFailedSearch = true }
        progress.finish(step)
    }

    private func searchFiles(_ scanner: CleanScanner, olderThan days: Int?) async {
        async let archives = scanner.unpackedArchives()
        async let unfinished = scanner.unfinishedDownloads()
        async let screenshots = scanner.screenshots()
        async let downloads = scanner.oldDownloads()
        async let caches = CacheFinder().search()
        // The first look into Downloads and Desktop waits until the user answers macOS.
        async let apps = AppCatalog().installedApps()

        let personal = await PersonalFiles().paths()
        async let large = scanner.largeFiles(personal)
        let duplicates = await DuplicateFinder().scan(personal)
        // A stopped scan must not change what a newer one shows.
        guard !Task.isCancelled else { return }
        // The kept copies must be known before anything else is listed.
        kept.formUnion(duplicates.kept)
        await add(duplicates.items)
        progress.finish(.duplicates)
        // These say more about a file than its size or age, so they go first. Archives come before all, because what
        // came out of them stays off the page.
        await add(await archives)
        await add(await screenshots)
        await add(await large)
        // What is listed already is not listed again.
        await add(await downloads)
        await add(await unfinished, ending: .largeFiles)
        let installed = await apps
        async let installers = scanner.installers(installed: installed)
        async let sessions = Self.sessions(scanner, olderThan: days)
        async let orphans = orphanScanner.scan(installed: installed)
        await add(await installers, ending: .installers)
        await add(await sessions, ending: .sessions)
        // Orphans go before the caches, which can name the same folder.
        await add(await orphans, ending: .orphans)
        show(caches: await caches)
    }

    func show(caches found: CacheFinder.Result) {
        guard !Task.isCancelled else { return }
        leftOut.formUnion(found.inUse)
        addCaches(found.entries)
        progress.finish(.caches)
    }

    /// Mole's list, less everything that is on the page, was moved, or is in use.
    func show(more found: CleanPreview) {
        guard !Task.isCancelled else { return }
        addCaches(found.entries)
        showManaged(managed + found.managed, except: Set(found.entries.map(\.path)))
        hasSearchedDeeper = true
        progress.finish(.moreCaches)
    }

    /// Lists each folder once, and none that is a cache as well.
    private func showManaged(_ found: [ManagedItem], except entries: Set<String> = []) {
        var known = leftOut.union(entries).union(listed)
        managed = found.filter { known.insert($0.path).inserted }.sorted { $0.size > $1.size }
    }

    /// Compares path by path: one row can hold files that are listed and files that are new.
    private func addCaches(_ found: [PreviewEntry]) {
        merge(CleanScanner().caches(from: found.apart(from: listed.union(leftOut))))
    }

    private nonisolated static func sessions(_ scanner: CleanScanner, olderThan days: Int?) async -> [CleanItem] {
        guard let days else { return [] }
        return await scanner.aiSessions(olderThan: days)
    }

    /// Puts what a search found on the page, less what may not be offered.
    func add(_ found: [CleanItem]) async {
        let new = await found.checkingSync()
        guard !Task.isCancelled else { return }
        merge(new)
    }

    /// The last results of a search, which end its step.
    func add(_ found: [CleanItem], ending step: ScanProgress.Step) async {
        await add(found)
        // The steps belong to a newer scan once this one was stopped.
        guard !Task.isCancelled else { return }
        progress.finish(step)
    }

    /// Every path on the page.
    private var listed: Set<String> { Set(items.values.joined().flatMap(\.requests).map(\.path)) }

    /// Two searches can report the same folder.
    private func merge(_ new: [CleanItem]) {
        let rows = new.usable(listed: listed, kept: kept, protected: skipList.load())
        kept.formUnion(rows.originals)
        place(rows)
    }

    /// New files of a folder that has a row join that row, unless it is ticked: what was ticked must not grow.
    private func place(_ rows: [CleanItem]) {
        // The totals are counted once, at the end.
        var all = items
        for row in rows {
            // Mole can file the same folder under another heading.
            let headings = row.category.isRebuildable ? CleanCategory.allCases.filter(\.isRebuildable) : [row.category]
            let found = headings.lazy.compactMap { heading in
                all[heading]?.firstIndex { $0.location == row.location }.map { (heading, $0) }
            }.first
            guard let (heading, index) = found, let same = all[heading]?[index] else {
                all[row.category, default: []].append(row)
                continue
            }
            if !selection.contains(same.id) { all[heading]?[index] = same.adding(row) }
        }
        items = all
    }

    /// Searches for sessions again and leaves every other group as it is.
    func listSessions(olderThan days: Int?) {
        cancel()
        SessionAge.saved = days
        sessionDays = days
        skipped = nil
        drop(items[.aiSession] ?? [])
        guard let days else { return }
        begin(ScanProgress(steps: [.sessions]))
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
            // Mole may have listed more in the same folder since, and a ticked row takes nothing in.
            let places = Set(last.items.map(\.location))
            selection.subtract(items.values.joined().filter { places.contains($0.location) }.map(\.id))
            place(last.items)
            skipped = nil
        } catch { warnings = [error.localizedDescription] }
    }

    private func drop(_ gone: [CleanItem]) {
        let ids = Set(gone.map(\.id))
        selection.subtract(ids)
        items = items.mapValues { $0.filter { !ids.contains($0.id) } }.filter { !$0.value.isEmpty }
    }

    func dismissResult() { result = nil }


    /// A build or a server can have started in a project since the scan.
    private func withoutBusyBuilds(_ chosen: [CleanItem]) async -> [CleanItem] {
        let builds = chosen.filter { $0.category == .project }
        guard !builds.isEmpty else { return chosen }
        do {
            let idle = try await buildFolders.stillListed(builds.flatMap(\.requests).map(\.path))
            return leaveOut(builds.filter { !$0.requests.allSatisfy { idle.contains($0.path) } }, of: chosen)
        } catch {
            warnings.append(error.localizedDescription)
            return chosen.filter { $0.category != .project }
        }
    }

    /// A tool such as Cargo is not an app, so `runningApps` does not have it.
    private func withoutBusyCaches(_ chosen: [CleanItem]) async -> [CleanItem] {
        let caches = chosen.filter(\.category.isRebuildable)
        guard !caches.isEmpty else { return chosen }
        let used = await cachesInUse(caches.flatMap(\.requests).map(\.path))
        leftOut.formUnion(used)
        return leaveOut(caches.filter { $0.requests.contains { used.contains($0.path) } }, of: chosen)
    }

    /// An unfinished download can have gone on since the scan. Archives keep what came out of them, and are checked by that.
    private func withoutBusyDownloads(_ chosen: [CleanItem]) async -> [CleanItem] {
        let downloads = chosen.filter { $0.category == .downloadRemains && $0.requests.allSatisfy(\.keptPaths.isEmpty) }
        guard !downloads.isEmpty else { return chosen }
        let idle = await idleDownloads(downloads.flatMap(\.requests).map(\.path))
        return leaveOut(downloads.filter { !$0.requests.allSatisfy { idle.contains($0.path) } }, of: chosen)
    }

    private func leaveOut(_ busy: [CleanItem], of chosen: [CleanItem]) -> [CleanItem] {
        drop(busy)
        warnings += busy.map { String(localized: "\($0.title) is in use or has changed since the scan, so it was not moved.") }
        let gone = Set(busy.map(\.id))
        return chosen.filter { !gone.contains($0.id) }
    }

    /// Leaves out what may not move any more.
    private func stillMovable(_ chosen: [CleanItem]) async -> [CleanItem] {
        let back = orphanScanner.backAgain(chosen)
        drop(back)
        if !back.isEmpty { warnings = back.map { String(localized: "\($0.title) is installed again, so its data was not moved.") } }
        let gone = Set(back.map(\.id))
        return await withoutBusyDownloads(withoutBusyCaches(withoutBusyBuilds(chosen.filter { !gone.contains($0.id) })))
    }

    private static func title(of chosen: [CleanItem]) -> String {
        chosen.count == 1
            ? String(localized: "Clean up \(chosen[0].title)")
            : String(localized: "Clean up \(chosen.count) groups")
    }

    func moveSelected(using history: HistoryStore) async {
        skipped = nil
        let picked = moving, ids = selection
        guard !picked.isEmpty else { return }
        isMoving = true
        defer { isMoving = false }
        let runningApps = runningApps
        let done = await OperationGate.shared.run(Self.title(of: picked)) { () -> (chosen: [CleanItem], outcome: RemovalResult)? in
            // Only now, because another operation can have kept this one waiting.
            // What was unticked meanwhile stays.
            let chosen = await stillMovable(picked.filter { selection.contains($0.id) })
            guard !chosen.isEmpty else { return nil }
            let outcome = await history.remove(chosen.flatMap(\.requests).map(\.removal), title: Self.title(of: chosen)) {
                // An app may have opened after the files were selected.
                runningApps().owner(of: $0)?.name
            }
            return (chosen, outcome)
        }
        guard let (chosen, outcome) = done ?? nil else { return }
        result = outcome
        // Also drops rows that were not selected but sat inside a moved folder.
        let moved = Set(chosen.flatMap(\.requests).map(\.path)).subtracting(outcome.failures.map(\.path))
        items = items.mapValues { $0.afterMoving(moved) }.filter { !$0.value.isEmpty }
        selection.subtract(ids)
        // Mole may have measured these before they moved.
        leftOut.formUnion(moved)
        movedRows += chosen.compactMap { $0.keeping { moved.contains($0.path) } }
        saveTotals()
    }

    /// A scan that ran while a duplicate was in the Trash saw only the other copy, and can have listed it as a large file.
    private func keepOriginals(of rows: [CleanItem]) {
        let originals = rows.originals
        kept.formUnion(originals)
        drop(Array(items.values.joined()).holding(originals))
    }

    /// Lists what is back in its place, without another scan. Nothing of it is selected.
    func relist(_ restored: Set<String>) {
        if result?.isUndone(by: restored) == true { result = nil }
        // A row can have a path that leads through a link.
        let back = Set(movedRows.flatMap(\.requests).map(\.path).filter { restored.contains(PathGuard.place(of: $0)) })
        guard !back.isEmpty else { return }
        // A duplicate or an archive is no longer one when the copy it relies on went as well.
        let rows = movedRows.compactMap { $0.keeping { back.contains($0.path) } }.filter(\.hasItsCopies)
        movedRows = movedRows.compactMap { $0.keeping { !back.contains($0.path) } }
        leftOut.subtract(back)
        keepOriginals(of: rows)
        // Sessions can have been turned off since.
        merge(rows.filter { $0.category != .aiSession || sessionDays != nil })
        saveTotals()
    }
}
