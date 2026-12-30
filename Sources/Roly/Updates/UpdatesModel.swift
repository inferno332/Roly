// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RolyCore

@MainActor @Observable
final class UpdatesModel {
    enum Progress: Equatable { case queued, updating, updated, failed(UpdateFailure) }
    struct Batch { var done = 0; let total: Int }

    private(set) var updates: [AppUpdate] = []
    private(set) var hasChecked = false
    private(set) var isChecking = false
    private(set) var checkedAt: Date?
    private(set) var lastCheck = UpdateCheck()
    /// What macOS offers for itself. Not part of the count on the tab: many people wait with these on purpose.
    private(set) var system: [SystemUpdate] = []
    private(set) var upToDate: [InstalledApp] = []
    private(set) var withoutSource: [InstalledApp] = []
    private(set) var progress: [AppUpdate.ID: Progress] = [:]
    /// How the last round ended.
    private(set) var batchSummary: String?
    private(set) var batch: Batch?
    private(set) var isStopping = false
    private(set) var skipped = SkippedUpdates()
    private let checker = UpdateChecker()
    private let records: JSONStore<UpdateRecord>

    init(folder: URL = AppSupport.folder, lastCheck: UpdateCheck = UpdateCheck()) {
        records = JSONStore(name: "updates.json", folder: folder)
        self.lastCheck = lastCheck
        guard let record = records.load() else { return }
        updates = record.updates
        checkedAt = record.date
        hasChecked = true
        if let failed = record.failed { self.lastCheck.failed = failed }
        dropSettled()
    }

    /// What the page shows can be out of date when the user comes back to it.
    func refresh() {
        dropSettled()
        let found = SystemUpdate.pending()
        if system != found { system = found }
    }

    /// Takes out what was installed outside Roly since the check.
    func dropSettled() {
        guard !isBusy, !isChecking else { return }
        let left = updates.filter { progress[$0.id] != nil || !UpdateChecker.isSettled($0) }
        guard left.count < updates.count else { return }
        updates = left
        persist()
    }

    /// Finished rows stay at the bottom until the next check.
    var visible: [AppUpdate] {
        let shown = updates.filter { !skipped.hides($0) }
        return shown.filter { progress[$0.id] != .updated } + shown.filter { progress[$0.id] == .updated }
    }
    var hasCoverage: Bool { !upToDate.isEmpty || !withoutSource.isEmpty }
    /// Whether there is anything to list, rather than the start page.
    var hasResults: Bool { !updates.isEmpty || hasCoverage || hasChecked && !system.isEmpty }
    var hidden: [AppUpdate] { updates.filter(skipped.hides) }
    var pendingCount: Int { visible.count { progress[$0.id] != .updated } }
    var isBusy: Bool { batch != nil || progress.values.contains { $0 == .updating || $0 == .queued } }
    /// Homebrew is the only source that installs without opening another app.
    var automatic: [AppUpdate] {
        visible.filter { if case .homebrew = $0.source { progress[$0.id] != .updated } else { false } }
    }
    /// Apps that would be closed by the update.
    var openApps: [AppUpdate] { automatic.filter(isOpen) }

    /// Every source answered, and none has anything newer.
    var isEverythingCurrent: Bool { pendingCount == 0 && system.isEmpty && problem == nil }

    /// What went wrong with the last check, if anything.
    var problem: String? {
        if lastCheck.isOffline { return String(localized: "Could not reach the update servers. Check your connection and try again.") }
        guard !lastCheck.failed.isEmpty else { return nil }
        let names = lastCheck.failed.prefix(5).formatted(.list(type: .and))
        let more = lastCheck.failed.count - 5
        return more > 0
            ? String(localized: "\(lastCheck.failed.count) apps could not be checked: \(names) and \(more) more.")
            : String(localized: "\(lastCheck.failed.count) apps could not be checked: \(names).")
    }

    func isOpen(_ update: AppUpdate) -> Bool { !open(update).isEmpty }

    /// Homebrew replaces these, so they have to quit first. One cask can hold several apps.
    private func open(_ update: AppUpdate) -> [(url: URL, process: NSRunningApplication)] {
        if case .homebrew(_, true) = update.source { RunningApp.find(update.allApps) } else { [] }
    }

    /// The names of the open apps that an update asks to quit.
    func openNames(_ update: AppUpdate) -> String {
        let names = open(update).map { $0.url == update.app ? update.name : $0.url.deletingPathExtension().lastPathComponent }
        return names.isEmpty ? update.name : Set(names).sorted().formatted(.list(type: .and))
    }

    func skipVersion(_ update: AppUpdate) { change { $0.skipVersion(of: update) } }
    func ignoreApp(_ update: AppUpdate) { change { $0.ignoreApp(update) } }
    func showAgain(_ update: AppUpdate) { change { $0.show(update) } }
    private func change(_ edit: (inout SkippedUpdates) -> Void) {
        edit(&skipped)
        skipped.save()
    }

    func check() async {
        isChecking = true
        progress = [:]
        let apps = await AppCatalog().installedApps()
        async let online = checker.online(for: apps)
        var homebrew = HomebrewAnswer()
        var homebrewFailed = false
        do { homebrew = try await checker.homebrew() } catch { homebrewFailed = true }
        var result = await online
        if UpdateChecker.hasHomebrew {
            result.asked += 1
            if homebrewFailed { result.failed.append("Homebrew") }
        }
        result.pinnedCasks = homebrew.pinnedCasks
        result.updates = UpdateChecker.merge(online: result.updates, homebrew: homebrew.updates, apps: apps).filter { !UpdateChecker.isSettled($0) }
        lastCheck = result
        if !result.isOffline {
            upToDate = UpdateCoverage.upToDate(apps: apps, check: result, homebrewAnswered: !homebrewFailed)
            withoutSource = UpdateCoverage.withoutSource(apps: apps, check: result)
        }
        // Without a connection the old list is still the best there is.
        if !result.isOffline {
            updates = result.updates
            checkedAt = .now
            persist()
        }
        isChecking = false
        hasChecked = true
        refresh()
    }

    private func persist() {
        try? records.save(UpdateRecord(date: checkedAt ?? .now, updates: updates.filter { progress[$0.id] != .updated }, failed: lastCheck.failed))
    }

    /// Updates all that Homebrew can do, except the open apps the user chose to leave.
    func applyAll(leaving left: Set<AppUpdate.ID>) async {
        let queue = automatic.filter { !left.contains($0.id) }
        guard !queue.isEmpty else { return }
        batch = Batch(total: queue.count)
        isStopping = false
        let agreed = Set(queue.flatMap(open).map(\.url))
        queue.forEach { progress[$0.id] = .queued }
        await OperationGate.shared.run(String(localized: "Update \(queue.count) with Homebrew")) {
            for update in queue where !isStopping {
                await install(update, closing: agreed)
                batch?.done += 1
            }
        }
        for update in queue where progress[update.id] == .queued { progress[update.id] = nil }
        let updated = queue.count { progress[$0.id] == .updated }
        let summary = String(localized: "\(updated) of \(queue.count) were installed.")
        batchSummary = summary
        batch = nil
        isStopping = false
        guard updated > 0 else { return }
        Notifier.shared.finished(String(localized: "The updates are done"), body: summary, on: .updates)
    }

    /// Lets the update that is running finish, and starts no other.
    func stop() { isStopping = true }

    func apply(_ update: AppUpdate) async {
        switch update.source {
        case .homebrew:
            progress[update.id] = .queued
            let agreed = Set(open(update).map(\.url))
            let didRun: Void? = await OperationGate.shared.run(String(localized: "Update \(update.name)")) { await install(update, closing: agreed) }
            if didRun == nil { progress[update.id] = nil }
        case let .appStore(page):
            var parts = URLComponents(url: page, resolvingAgainstBaseURL: false)
            parts?.scheme = "macappstore"
            if let url = parts?.url { NSWorkspace.shared.open(url) }
        case let .sparkle(app), let .electron(app):
            // The app's own updater verifies the download, so leave it to that.
            NSWorkspace.shared.open(app)
        }
    }

    /// `agreed` are the apps that were open when the user started this, and were told would close.
    private func install(_ update: AppUpdate, closing agreed: Set<URL>) async {
        guard case let .homebrew(name, isCask) = update.source else { return }
        progress[update.id] = .updating
        var reopen: [URL] = []
        defer { reopen.forEach(RunningApp.reopen) }
        // An app can be opened while its new version downloads, so this looks only when that is done.
        if isCask {
            do { try await checker.download(name, isCask: true) } catch {
                progress[update.id] = .failed(error as? UpdateFailure ?? UpdateFailure(summary: error.localizedDescription))
                return
            }
        }
        for (url, process) in open(update) {
            let name = url == update.app ? update.name : url.deletingPathExtension().lastPathComponent
            guard agreed.contains(url) else {
                progress[update.id] = .failed(UpdateFailure(
                    summary: String(localized: "\(name) was opened meanwhile, so it was not updated. Close it and try again.")))
                return
            }
            guard await RunningApp.quit(process) else {
                progress[update.id] = .failed(UpdateFailure(
                    summary: String(localized: "\(name) did not quit, so it was not updated. Close it and try again.")))
                return
            }
            if !reopen.contains(url) { reopen.append(url) }
        }
        do {
            try await checker.upgrade(name, isCask: isCask)
            progress[update.id] = .updated
            persist()
        } catch {
            progress[update.id] = .failed(error as? UpdateFailure ?? UpdateFailure(summary: error.localizedDescription))
        }
    }
}
