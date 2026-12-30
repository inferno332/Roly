// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

/// Notices apps the user removed without Roly and offers to look at the data they left.
@MainActor @Observable
final class RemovedAppsModel {
    static let enabledKey = "tellsLeftovers"
    /// An update takes the app away for a moment, so wait before believing it is gone.
    private let patience: Duration

    struct Removed: Identifiable {
        let app: InstalledApp
        let leftovers: [Leftover]
        var id: String { app.id }
    }

    /// Shown in a sheet.
    var reviewing: Removed?
    var chosen: Set<Leftover.ID> = []
    private(set) var isMoving = false
    private(set) var result: RemovalResult?
    private(set) var message: String?

    @ObservationIgnored private(set) var found: [Removed.ID: Removed] = [:]
    @ObservationIgnored private var waiting: [Removed.ID] = []
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored var roster: AppRoster?
    @ObservationIgnored private var check: Task<Void, Never>?
    /// Moves whose app was installed again since. They do not explain why it is gone the next time.
    @ObservationIgnored private var outdated: Set<HistoryBatch.ID> = []
    private let history: HistoryStore
    private let catalog: AppCatalog
    private let home: URL

    init(history: HistoryStore, catalog: AppCatalog = AppCatalog(), home: URL = .homeDirectory, patience: Duration = .seconds(10)) {
        (self.history, self.catalog, self.home, self.patience) = (history, catalog, home, patience)
        Notifier.shared.onClick(.leftovers) { [weak self] id, _ in
            PageRequest.shared.show(.apps)
            self?.review(id)
        }
        applySetting()
    }

    func applySetting() {
        let isOn = UserDefaults.standard.bool(forKey: Self.enabledKey)
        guard isOn != (watcher != nil) else { return }
        check?.cancel()
        guard isOn else {
            (watcher, roster) = (nil, nil)
            return
        }
        watcher = FolderWatcher(AppCatalog.defaultFolders) { [weak self] in MainActor.assumeIsolated { self?.foldersChanged() } }
        check = Task {
            let earlier = Set(history.batches.map(\.id)), apps = await catalog.installedApps()
            guard !Task.isCancelled else { return }
            roster = AppRoster(apps)
            noteReturned(apps, since: earlier)
        }
    }

    func foldersChanged() {
        // Without a first list there is nothing to compare with.
        guard roster != nil else { return }
        check?.cancel()
        check = Task {
            try? await Task.sleep(for: patience)
            let earlier = Set(history.batches.map(\.id)), now = await catalog.installedApps()
            guard !Task.isCancelled, let gone = roster?.update(to: now) else { return }
            let removed = gone.filter { !wasRemovedHere($0) }
            noteReturned(now, since: earlier)
            guard !removed.isEmpty else { return }
            // The roster names each app once, so the next change must not stop this. A search that is cut short
            // misses apps in other folders and finds no sizes.
            Task { await tell(removed, installed: now) }
        }
    }

    private func tell(_ removed: [InstalledApp], installed: [InstalledApp]) async {
        // An app dragged to the desktop or another folder still needs its data.
        let all = installed + (await catalog.appsElsewhere(home: home))
        for app in removed where !Self.contains(app, in: all) { await tell(app, installed: all) }
    }

    private static func contains(_ app: InstalledApp, in apps: [InstalledApp]) -> Bool {
        apps.contains { $0.bundleID.lowercased() == app.bundleID.lowercased() }
    }

    /// Uninstalling with Roly already showed the data.
    private func wasRemovedHere(_ app: InstalledApp) -> Bool {
        let place = PathGuard.place(of: app.url.path)
        return history.batches.contains { !outdated.contains($0.id) && $0.items.contains { $0.original.path == place } }
    }

    /// `earlier` are the moves from before the apps were listed. A later one can have taken an app that is still on the list.
    private func noteReturned(_ installed: [InstalledApp], since earlier: Set<HistoryBatch.ID>) {
        let places = Set(installed.map { PathGuard.place(of: $0.url.path) })
        outdated = Set(history.batches.filter { earlier.contains($0.id) && $0.items.contains { places.contains($0.original.path) } }.map(\.id)).union(outdated)
    }

    private func tell(_ app: InstalledApp, installed: [InstalledApp]) async {
        let leftovers = await catalog.leftovers(of: app, installed: installed).items
        let certain = leftovers.filter(\.isCertain)
        guard !certain.isEmpty else { return }
        found[app.id] = Removed(app: app, leftovers: leftovers)
        Notifier.shared.post(.leftovers, title: String(localized: "\(app.displayName) left data behind"),
                             body: String(localized: "\(bytes(certain.reduce(0) { $0 + $1.size })) in your Library. Review it to decide what goes."), subject: app.id)
    }

    /// An app whose notification was clicked while another one is on screen waits until that one is closed.
    func review(_ id: Removed.ID) {
        guard let removed = found[id], reviewing?.id != id else { return }
        guard reviewing == nil else {
            if !waiting.contains(id) { waiting.append(id) }
            return
        }
        (chosen, result, message) = ([], nil, nil)
        reviewing = removed
    }

    /// Call when the sheet is gone.
    func reviewNext() {
        while reviewing == nil, !waiting.isEmpty { review(waiting.removeFirst()) }
    }

    func trash(_ removed: Removed) async {
        let data = removed.leftovers.filter { chosen.contains($0.id) }
        isMoving = true
        defer { isMoving = false }
        let title = String(localized: "Data of \(removed.app.displayName)")
        await OperationGate.shared.run(title) {
            // It may have been installed again since the notification, or be in another folder.
            let apps = await catalog.installedApps() + catalog.appsElsewhere(home: home)
            guard !Self.contains(removed.app, in: apps) else {
                message = String(localized: "\(removed.app.displayName) is installed again, so its data was not moved.")
                return
            }
            let (own, failures) = catalog.recheck(data, of: removed.app, installed: apps)
            var outcome = await history.remove(own.map { .init(path: $0.path, size: $0.size, purpose: .leftover) }, title: title)
            outcome.failures += failures
            result = outcome
            found[removed.id] = nil
        }
    }
}
