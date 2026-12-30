// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RolyCore

@MainActor @Observable
final class AppsModel {
    private(set) var apps: [InstalledApp] = []
    /// Sizes and data are kept per version, so an app that updated in place is measured again.
    /// The last known ones are saved, so the list starts out complete and in order.
    private var sizes: [String: Int64]
    /// The sizes the list is ordered by. They change only once every app is measured:
    /// a row that moves while the user clicks would select a different app.
    private var orderSizes: [String: Int64]
    /// Measured since Roly started or since the last refresh.
    @ObservationIgnored private var measured: Set<String> = []
    @ObservationIgnored private let sizeStore: JSONStore<[String: Int64]>
    /// What was found for each app that was selected.
    private var found: [String: LeftoverSearch] = [:]
    /// What stops the selected app from moving, when anything does.
    private(set) var blocker: AppBlocker?
    /// The selected apps that macOS may not let Roly move.
    private(set) var blockedApps: [InstalledApp] = []
    /// Files in /Library that stay behind, for each selected app. Only shown.
    private(set) var systemFiles: [InstalledApp.ID: [String]] = [:]
    /// Casks of uninstalled apps that Homebrew still lists.
    private(set) var staleCasks: [String] = []
    private(set) var isLoading = false
    private(set) var isFindingLeftovers = false
    private(set) var isMoving = false
    private(set) var message: String?
    private(set) var result: RemovalResult?
    var selectedIDs: Set<InstalledApp.ID> = []
    var chosenLeftovers: Set<Leftover.ID> = []
    /// Clears the data but leaves the app installed.
    var keepsApp = false
    private var runningIDs: Set<InstalledApp.ID> = []
    /// The selection that `keepsApp` and `message` belong to.
    @ObservationIgnored private var inspectedIDs: Set<InstalledApp.ID> = []
    private let catalog: AppCatalog
    private let home: URL

    init(catalog: AppCatalog = AppCatalog(), home: URL = .homeDirectory, folder: URL = AppSupport.folder) {
        (self.catalog, self.home) = (catalog, home)
        sizeStore = JSONStore(name: "app-sizes.json", folder: folder)
        let saved = sizeStore.load() ?? [:]
        (sizes, orderSizes) = (saved, saved)
    }

    var selectedApps: [InstalledApp] { apps.filter { selectedIDs.contains($0.id) } }
    /// Set only while exactly one app is selected.
    var selected: InstalledApp? {
        let apps = selectedApps
        return apps.count == 1 ? apps[0] : nil
    }
    var isBatch: Bool { selectedApps.count > 1 }
    var leftovers: [Leftover] { selected.flatMap { found[$0.cacheKey]?.items } ?? [] }
    var skippedSearch: LeftoverSearch.Skipped? { selected.flatMap { found[$0.cacheKey]?.skipped } }
    func size(of app: InstalledApp) -> Int64? { sizes[app.cacheKey] }
    func orderSize(of app: InstalledApp) -> Int64? { orderSizes[app.cacheKey] }
    /// What is certain to belong to the app, once it was looked for.
    func dataSize(of app: InstalledApp) -> Int64? {
        found[app.cacheKey].map { $0.items.filter(\.isCertain).reduce(0) { $0 + $1.size } }
    }

    /// All apps once every one is measured.
    var totalSize: Int64? {
        let all = apps.compactMap(size(of:))
        return all.count == apps.count && !apps.isEmpty ? all.reduce(0, +) : nil
    }

    /// Adds up what is measured so far, or was the last time Roly ran.
    var knownSize: Int64 { sizes.values.reduce(0, +) }

    var selectedSize: Int64 {
        (keepsApp ? 0 : selected.flatMap(size(of:)) ?? 0)
            + selectedData.reduce(0) { $0 + $1.size }
    }

    var removalCount: Int { (keepsApp ? 0 : 1) + selectedData.count }
    private var selectedData: [Leftover] { leftovers.filter { chosenLeftovers.contains($0.id) } }

    /// What uninstalling every selected app would move.
    var plan: UninstallPlan {
        UninstallPlan(entries: selectedApps.map { app in
            .init(app: app, size: size(of: app) ?? 0, leftovers: found[app.cacheKey]?.items ?? [], isRunning: runningIDs.contains(app.id))
        }, chosen: chosenLeftovers)
    }

    /// Refreshed with every launch and quit. Covers all apps, not only selected ones.
    private var openPaths: Set<String> = []
    func isRunning(_ app: InstalledApp) -> Bool { openPaths.contains(app.url.path) || openPaths.contains(app.url.lastPathComponent) }

    var isSelectedRunning: Bool { selected.map { runningIDs.contains($0.id) } ?? false }
    func checkRunning() {
        runningIDs = Set(selectedApps.filter { !running($0).isEmpty }.map(\.id))
        // Only the name of an app that macOS runs from a made-up place.
        let open = Set(NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleURL.map { InstalledApp.isSame(running: $0.path, as: "/" + $0.lastPathComponent) ? $0.lastPathComponent : $0.path }
        })
        if open != openPaths { openPaths = open }
    }

    /// `refresh` measures and searches everything again, as after an update.
    func load(refresh: Bool = false) async {
        isLoading = true
        if refresh { measured = [] }
        if orderSizes != sizes { orderSizes = sizes }
        let installed = await catalog.installedApps()
        // Shown at once; asking Spotlight takes longer.
        if apps.isEmpty { apps = installed }
        selectWanted(isComplete: false)
        AppIconStore.shared.prewarm(installed.prefix(40).map(\.url.path))
        let elsewhere = await catalog.appsElsewhere(home: home)
        isLoading = false
        // A search that was cut short finds nothing, which must not drop apps from the list.
        guard !Task.isCancelled else { return }
        apps = installed + elsewhere
        // A restored app must not be offered for removal by Homebrew.
        staleCasks = HomebrewRecord().stale(staleCasks)
        let gone = selectedIDs.subtracting(apps.map(\.id))
        if !gone.isEmpty { selectedIDs.subtract(gone) }
        selectWanted(isComplete: true)
        // What the user took the tick off stays that way, although it is looked for again.
        let unticked = Set(found.values.flatMap(\.items).map(\.id)).subtracting(chosenLeftovers)
        // Kept until here, so the page never says that an app has no data only because the list is loading.
        if refresh || isOutdated { found = [:] }
        isOutdated = false
        // An app that was updated since it was selected counts as another version, and has to be searched again.
        if selectedApps.contains(where: { found[$0.cacheKey] == nil }) {
            await findLeftovers()
            chosenLeftovers.subtract(unticked)
        }
        await measure(apps)
        guard !Task.isCancelled else { return }
        // An uninstalled app or an old version needs no size any more.
        let current = Set(apps.map(\.cacheKey))
        sizes = sizes.filter { current.contains($0.key) }
        orderSizes = sizes
        try? sizeStore.save(sizes)
    }

    /// Measures the apps not measured yet, batching updates so the list and departure station
    /// do not rebuild 100+ times per second while sizes stream in.
    private func measure(_ apps: [InstalledApp]) async {
        let waiting = apps.filter { !measured.contains($0.cacheKey) }
        guard !waiting.isEmpty else { return }
        let keys = Dictionary(waiting.map { ($0.url, $0.cacheKey) }) { first, _ in first }
        var pending: [String: Int64] = [:]
        var lastFlush = ContinuousClock.now
        await FileSize.measure(waiting.map(\.url)) { url, size in
            guard let key = keys[url] else { return }
            pending[key] = size
            measured.insert(key)
            let now = ContinuousClock.now
            if lastFlush.duration(to: now) >= .milliseconds(180) {
                for (k, v) in pending { sizes[k] = v }
                pending.removeAll(keepingCapacity: true)
                lastFlush = now
            }
        }
        if !pending.isEmpty {
            for (k, v) in pending { sizes[k] = v }
        }
    }

    /// Something came back from the Trash since the last load, so data is looked for again.
    @ObservationIgnored private var isOutdated = false

    /// What was put back can be an app, or data of one that is still installed.
    func relist(_ restored: Set<String>) {
        if result?.isUndone(by: restored) == true { dismissResult() }
        isOutdated = true
    }

    /// Apps that were dropped on Roly, until the list has them.
    @ObservationIgnored private var wanted: [URL] = []

    /// Selects dropped apps, so that what belongs to them can be reviewed. Those not in the list yet follow with `load`.
    func review(_ urls: [URL]) {
        // What is moving now must stay what was confirmed.
        guard !isMoving else { return }
        wanted = urls
        selectWanted(isComplete: false)
    }

    private func selectWanted(isComplete: Bool) {
        guard !wanted.isEmpty, !isMoving else { return }
        let listed = Dictionary(apps.map { ($0.url.standardizedFileURL.path, $0.id) }) { first, _ in first }
        let found = wanted.compactMap { listed[$0.standardizedFileURL.path] }
        guard isComplete || found.count == wanted.count else { return }
        let missing = wanted.filter { listed[$0.standardizedFileURL.path] == nil }.map { $0.deletingPathExtension().lastPathComponent }
        wanted = []
        if !found.isEmpty { selectedIDs = Set(found) }
        guard !missing.isEmpty else { return }
        // Keeps the message through the search that the new selection starts.
        (inspectedIDs, keepsApp) = (selectedIDs, false)
        message = String(localized: "Not in the list: \(missing.formatted(.list(type: .and))). Roly leaves out the apps of macOS and those outside your Applications and home folders.")
    }

    /// Shows the app's data for review, with the app itself kept.
    func selectDataOnly(_ app: InstalledApp) {
        selectedIDs = [app.id]
        // Already inspected, so the search does not undo the choice below.
        (inspectedIDs, keepsApp, message) = (selectedIDs, true, nil)
    }

    func dismissResult() {
        result = nil
        staleCasks = []
    }

    /// Runs again whenever the selection changes; the old search is cancelled.
    /// Apps that stay selected keep their results and the user's choices.
    func findLeftovers() async {
        let ids = selectedIDs
        let keys = Set(selectedApps.map(\.cacheKey))
        found = found.filter { keys.contains($0.key) }
        chosenLeftovers.formIntersection(found.values.flatMap(\.items).filter { ids.count == 1 || $0.isCertain }.map(\.id))
        if inspectedIDs != ids {
            inspectedIDs = ids
            keepsApp = false
            message = nil
        }
        checkRunning()
        blocker = selected.flatMap { AppBlocker.check($0.url) }
        blockedApps = selectedApps.filter { AppBlocker.check($0.url) != nil }
        systemFiles = Dictionary(uniqueKeysWithValues: selectedApps.map { ($0.id, SystemFiles().paths(of: $0)) })
        isFindingLeftovers = true
        for app in selectedApps where found[app.cacheKey] == nil {
            let search = await catalog.leftovers(of: app, installed: apps)
            // A newer search owns the state once the selection changed.
            guard !Task.isCancelled, selectedIDs == ids else { return }
            guard found[app.cacheKey] == nil else { continue }
            found[app.cacheKey] = search
            // Sensitive and very large data waits for the user's own tick.
            chosenLeftovers.formUnion(search.items.filter(\.startsTicked).map(\.id))
        }
        // The total must not leave out an app that is still being measured.
        await measure(selectedApps)
        guard !Task.isCancelled, selectedIDs == ids else { return }
        isFindingLeftovers = false
    }

    func uninstall(using history: HistoryStore) async {
        guard let app = selected else { return }
        // What was confirmed, in case the operation has to wait.
        let data = selectedData, isDataOnly = keepsApp
        isMoving = true
        // The last try may have ended with "Nothing was moved".
        message = nil
        defer { isMoving = false }
        await OperationGate.shared.run(isDataOnly ? dataTitle(app) : uninstallTitle(app)) {
            await uninstall(app, data: data, isDataOnly: isDataOnly, using: history)
        }
    }

    private func uninstall(_ app: InstalledApp, data: [Leftover], isDataOnly: Bool, using history: HistoryStore) async {
        // Before the app quits, so nothing slow stands between that and the move.
        let installed = await installedNow()
        // Moving the files of an open app can lose its unsaved work.
        if !(await quit([app])).isEmpty {
            message = String(localized: "\(app.displayName) did not quit within 10 seconds. It may be asking you to save changes. Nothing was moved.")
            return
        }
        if isDataOnly {
            result = await removeData(data, of: app, installed: installed, using: history)
            found[app.cacheKey] = nil
            keepsApp = false
            await findLeftovers()
            return
        }
        var outcome = await removeApp(app, using: history)
        // Keep the data when the app itself could not be moved.
        if !outcome.moved.isEmpty {
            let rest = await removeData(data, of: app, installed: installed, using: history)
            outcome.moved += rest.moved
            outcome.failures += rest.failures
            forget([app.id])
        }
        result = outcome
    }

    /// Takes the plan that was on screen, so nothing else is moved. Open apps
    /// are asked to quit; those that do not stay where they are.
    func uninstall(_ plan: UninstallPlan, using history: HistoryStore) async {
        isMoving = true
        defer { isMoving = false }
        await OperationGate.shared.run(String(localized: "Uninstall \(plan.entries.count) apps")) { await move(plan, using: history) }
    }

    private func move(_ plan: UninstallPlan, using history: HistoryStore) async {
        let installed = await installedNow(), open = await quit(plan.running.map(\.app))
        var outcome = RemovalResult(), moved: Set<InstalledApp.ID> = [], notMoved = open.map(\.displayName)
        for app in plan.entries.map(\.app) where !open.contains(app) {
            // It may have been opened again since.
            guard running(app).isEmpty else { notMoved.append(app.displayName); continue }
            let part = await removeApp(app, using: history)
            if !part.moved.isEmpty { moved.insert(app.id) }
            outcome.moved += part.moved
            outcome.failures += part.failures
        }
        for (app, items) in plan.data(afterMoving: moved) {
            let part = await removeData(items, of: app, installed: installed, using: history)
            outcome.moved += part.moved
            outcome.failures += part.failures
        }
        forget(moved)
        checkRunning()
        // Keeps the message through the search that the new selection starts.
        inspectedIDs = selectedIDs
        result = outcome
        message = notMoved.isEmpty ? nil : String(localized: "Not uninstalled because still open after 10 seconds: \(notMoved.formatted(.list(type: .and))). They may be asking you to save changes.")
    }

    /// The list on screen can be hours old.
    private func installedNow() async -> [InstalledApp] {
        await catalog.installedApps() + catalog.appsElsewhere(home: home)
    }

    private func removeApp(_ app: InstalledApp, using history: HistoryStore) async -> RemovalResult {
        if let failure = catalog.replacement(of: app) { return RemovalResult(failures: [failure]) }
        return await history.remove(
            // Outside the Applications folders an app is a file like any other, so the stricter rules for those apply.
            [.init(path: app.url.path, size: size(of: app) ?? 0, purpose: app.isElsewhere ? .userFile : .app)], title: uninstallTitle(app))
    }

    private func removeData(
        _ data: [Leftover], of app: InstalledApp, installed: [InstalledApp], using history: HistoryStore
    ) async -> RemovalResult {
        let (own, failures) = catalog.recheck(data, of: app, installed: installed)
        var outcome = await history.remove(
            own.map { .init(path: $0.path, size: $0.size, purpose: .leftover) }, title: dataTitle(app))
        outcome.failures += failures
        return outcome
    }

    private func uninstallTitle(_ app: InstalledApp) -> String { String(localized: "Uninstall \(app.displayName)") }
    private func dataTitle(_ app: InstalledApp) -> String { String(localized: "Data of \(app.displayName)") }

    private func forget(_ ids: Set<InstalledApp.ID>) {
        staleCasks = HomebrewRecord().stale(apps.filter { ids.contains($0.id) }.compactMap(\.cask))
        apps.removeAll { ids.contains($0.id) }
        selectedIDs.subtract(ids)
    }
}
