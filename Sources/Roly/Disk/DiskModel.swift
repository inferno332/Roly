// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RolyCore

@MainActor @Observable
final class DiskModel {
    private var nav: FolderTrail?
    private(set) var report: DiskReport?
    private(set) var entries: [DiskReport.Entry] = []
    /// How this folder changed since its baseline scan. Nil when there is none to compare with.
    private(set) var growth: ScanGrowth?
    private(set) var error: String?
    private(set) var isScanning = false
    private(set) var isMoving = false
    private(set) var result: RemovalResult?
    /// What the user picked, across folders. Nothing is picked until they do it.
    private(set) var selection = DiskSelection()
    private var task: Task<Void, Never>?
    /// Folders already scanned, so going back does not scan again. Emptied by every change.
    @ObservationIgnored private var scanned: [String: (report: DiskReport, growth: ScanGrowth?)] = [:]
    /// What was on screen before the scan that runs, for when it is cancelled or fails.
    private typealias Shown = (nav: FolderTrail, scanned: [String: (report: DiskReport, growth: ScanGrowth?)])
    @ObservationIgnored private var before: Shown?
    /// What was put back while a move ran or waited.
    @ObservationIgnored private var restoredMeanwhile: Set<String> = []
    /// What any page moved while a move of this one ran or waited.
    @ObservationIgnored private var movedMeanwhile: [String] = []
    /// Folders in which another page moved files, each with the number of that change. The one on screen keeps its list, and
    /// all are scanned again when they are opened the next time.
    @ObservationIgnored private var outdated: [String: Int] = [:]
    @ObservationIgnored private var changes = 0
    /// What this page moved, where it was.
    @ObservationIgnored private var ownMoves: Set<String> = []
    private let snapshots: JSONStore<ScanHistory>
    private let lastScans: JSONStore<LastScans>
    /// Set while the page shows what an earlier scan found, until the one that runs is done. Nothing can be picked meanwhile.
    private(set) var shownFrom: Date?
    private let analyze: @Sendable (URL) async throws -> DiskReport
    /// Opens a folder inside one that was scanned, without another scan.
    private let memory: DiskMemory
    private(set) var recent = RecentFolders(UserDefaults.standard.stringArray(forKey: "recentDiskFolders") ?? [])

    /// Those that the Trash would take.
    private let movable: ([String]) -> Set<String>
    /// The apps that containers belong to, by path. They come after the list, as macOS has to be asked.
    private var owners: [String: String] = [:]
    private let appNames: @Sendable ([String]) async -> [String: String]

    init(
        folder: URL = AppSupport.folder, memory: DiskMemory = DiskMemory(), analyze: (@Sendable (URL) async throws -> DiskReport)? = nil,
        movable: @escaping ([String]) -> Set<String> = { TrashRefusal.movable($0) },
        appNames: @escaping @Sendable ([String]) async -> [String: String] = { await ContainerOwners.names(of: $0) }
    ) {
        // `scans.json` holds sizes measured by Mole, which counts less. Comparing with them would show growth that never was.
        snapshots = JSONStore(name: "disk-sizes.json", folder: folder)
        lastScans = JSONStore(name: "disk-last.json", folder: folder)
        self.memory = memory
        self.analyze = analyze ?? { try await memory.report(of: $0) }
        (self.movable, self.appNames) = (movable, appNames)
    }

    /// True when the last move went into a folder, false when it came back out.
    private(set) var isGoingDeeper = true

    var trail: [URL] { nav?.folders ?? [] }
    var canGoBack: Bool { nav?.canGoBack ?? false }
    var canGoForward: Bool { nav?.canGoForward ?? false }
    /// What was open inside each folder when it was left, so coming back scrolls to it.
    @ObservationIgnored private var lastOpened: [String: String] = [:]
    var scrollTarget: String? { nav.flatMap { lastOpened[$0.current.path] } }

    func start(at folder: URL) {
        remember()
        nav = FolderTrail(root: folder)
        scanned = [:]
        memory.forgetAll()
        lastOpened = [:]
        recent.record(folder.path)
        UserDefaults.standard.set(recent.paths, forKey: "recentDiskFolders")
        scan()
    }

    func open(_ entry: DiskReport.Entry) { move { $0.open(URL(filePath: entry.path)) } }
    func go(to index: Int) { move { $0.go(to: index) } }
    func back() { move { $0.back() } }
    func forward() { move { $0.forward() } }
    func up() { move { $0.up() } }

    private func move(_ change: (inout FolderTrail) -> Void) {
        guard var next = nav else { return }
        for (parent, child) in zip(next.folders, next.folders.dropFirst()) { lastOpened[parent.path] = child.path }
        change(&next)
        guard let old = nav, next != old else { return }
        remember()
        isGoingDeeper = next.folders.count > old.folders.count
        nav = next
        scan()
    }

    func cancel() {
        task?.cancel()
        isScanning = false
        hideLast()
        returnToBefore()
    }

    /// A scan that follows another unfinished one keeps the last folder that was shown.
    private func remember() {
        if let nav, report != nil, shownFrom == nil { before = (nav, scanned) }
    }

    private func returnToBefore() {
        guard let last = before, let known = last.scanned[last.nav.current.path] else { return }
        before = nil
        isGoingDeeper = false
        (nav, scanned) = last
        show(known.report, growth: known.growth)
    }

    func dismissResult() { result = nil }

    func rescan() {
        remember()
        result = nil
        scanned = [:]
        memory.forgetAll()
        scan()
    }

    private func scan() {
        guard let folder = nav?.current else { return }
        task?.cancel()
        error = nil
        let mark = outdated[folder.path]
        if let known = scanned[folder.path], mark == nil {
            isScanning = false
            show(known.report, growth: known.growth)
            return
        }
        report = nil
        isScanning = true
        showLast(of: folder)
        task = Task {
            do {
                let found = try await analyze(folder)
                // A newer scan may have replaced this one while it ran.
                guard !Task.isCancelled else { return }
                let growth = compare(found)
                show(found, growth: growth)
                selection.removeMissing()
                scanned[folder.path] = (found, growth)
                // Something can have moved while this scan ran.
                if outdated[folder.path] == mark { outdated[folder.path] = nil }
                keepAsLast(found)
            } catch {
                guard !Task.isCancelled else { return }
                hideLast()
                self.error = error.localizedDescription
                returnToBefore()
            }
            isScanning = false
        }
    }

    /// Only for a folder that was chosen for a scan. Those inside it are known from that scan.
    private func showLast(of folder: URL) {
        shownFrom = nil
        guard nav?.folders.count == 1, let last = lastScans.load()?.report(of: folder.path) else { return }
        (report, entries, growth, shownFrom) = (last.report, last.report.entriesBySize, nil, last.date)
    }

    private func hideLast() {
        guard shownFrom != nil else { return }
        (report, entries, shownFrom) = (nil, [], nil)
    }

    private func keepAsLast(_ found: DiskReport) {
        guard nav?.folders.count == 1 else { return }
        var all = lastScans.load() ?? LastScans()
        all.record(found)
        try? lastScans.save(all)
    }

    private func show(_ found: DiskReport, growth: ScanGrowth?) {
        self.growth = growth
        before = nil
        shownFrom = nil
        entries = found.entriesBySize
        report = found
        selection.refresh(with: entries + found.largeFilesBySize)
        findOwners(of: [found.path] + entries.map(\.path))
    }

    /// What a folder is and what to do about it. Reads nothing, so each row can ask.
    func note(for path: String) -> FolderNote? { FolderNote.at(path) ?? owners[path].map(FolderNote.container) }

    private func findOwners(of paths: [String]) {
        let unknown = paths.filter { owners[$0] == nil && ContainerOwners.isContainer($0) }
        guard !unknown.isEmpty else { return }
        Task {
            let found = await appNames(unknown)
            owners.merge(found) { _, new in new }
        }
    }

    /// Compares with the baseline of this folder, then keeps this scan as the baseline if the old one is a day old.
    private func compare(_ found: DiskReport) -> ScanGrowth? {
        // A partial scan undercounts, so its numbers cannot be compared.
        guard found.scanStatus == .complete else { return nil }
        // An unreadable file is set aside, not overwritten, and never stops the scan from showing.
        var all = snapshots.loadOrSetAside() ?? ScanHistory()
        let sizes = Dictionary(found.entries.map { ($0.path, $0.size) }) { first, _ in first }
        let growth = all[found.path]?.growth(total: found.totalSize, sizes: sizes)
        all.record(found.path, total: found.totalSize, sizes: sizes)
        try? snapshots.save(all)
        return growth
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Scan")
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.start(at: url)
        }
    }

    // MARK: Selection

    /// Items the Trash would refuse cannot be picked. Asks only about new picks; right before the move all are asked about again.
    func select(_ paths: Set<String>, among visible: [DiskReport.Entry]) {
        let known = paths.intersection(selection.paths)
        selection.replace(visible: visible, with: known.union(movable(Array(paths.subtracting(known)))))
    }

    func toggle(_ entry: DiskReport.Entry) { selection.toggle(entry) }
    func deselect(_ paths: [String]) { selection.remove(paths) }

    func trash(_ entries: [DiskReport.Entry], using history: HistoryStore) async {
        isMoving = true
        defer {
            isMoving = false
            relist(restoredMeanwhile)
            forgetSizes(around: movedMeanwhile)
            movedMeanwhile = []
        }
        let title = entries.count == 1 ? entries[0].name : String(localized: "\(entries.count) items from the disk map")
        let outcome = await OperationGate.shared.run(title) {
            await history.remove(entries.map(\.removal), title: title)
        }
        guard let outcome else { return }
        result = outcome
        let failed = Set(outcome.failures.map(\.path))
        selection.remove(under: entries.map(\.path).filter { !failed.contains($0) })
        removeFromView(outcome.moved, picked: entries)
    }

    /// The scans already made lose what moved, so nothing is scanned again and the list keeps its place.
    private func removeFromView(_ moved: [TrashedItem], picked: [DiskReport.Entry]) {
        // A move that failed can have taken a part along.
        measureAgain(around: picked.map(\.path))
        ownMoves.formUnion(moved.map { PathGuard.place(of: $0.original.path) })
        guard !moved.isEmpty else { return }
        // An item moves from its real place. In a folder scanned through a link the list has another path for it.
        let listed = Dictionary(picked.map { (PathGuard.place(of: $0.path), $0.path) }) { first, _ in first }
        let items = moved.map { (path: listed[PathGuard.place(of: $0.original.path)] ?? $0.original.path, size: $0.size) }
        scanned = scanned.compactMapValues { known in known.report.removing(items).map { ($0, known.growth) } }
        guard let folder = nav?.current.path else { return }
        if let updated = scanned[folder] {
            show(updated.report, growth: updated.growth)
        } else {
            // The folder itself moved, or was never scanned.
            before = nil
            scan()
        }
    }

    /// Any page can move files. What is on screen stays, and folders opened from now on are scanned again.
    /// Nil when it is not known what moved.
    func forgetSizes(around moved: [String]?) {
        guard let moved else {
            leaveOut { _ in true }
            return memory.forgetAll()
        }
        measureAgain(around: moved)
        // What this page moved is taken off its lists already.
        if isMoving { return movedMeanwhile += moved }
        let places = Set(moved.map { PathGuard.place(of: $0) }), others = places.subtracting(ownMoves)
        // The same place can be filled and emptied again.
        ownMoves.subtract(places)
        guard !others.isEmpty else { return }
        // A folder that was opened while the move ran can show sizes from before it.
        let around = Set(others.flatMap(\.pathAndFolders)).union(["/"])
        leaveOut { folder in
            let place = PathGuard.canonical(folder) ?? folder
            return around.contains(place) || place.pathAndFolders.contains(where: others.contains)
        }
    }

    private func leaveOut(_ isOld: (String) -> Bool) {
        changes += 1
        let known = Set(scanned.keys).union(before?.scanned.keys.map(\.self) ?? []).union([nav?.current.path].compactMap(\.self))
        for folder in known where isOld(folder) { outdated[folder] = changes }
    }

    private func measureAgain(around moved: [String]) {
        guard !moved.isEmpty, let root = nav?.folders.first else { return }
        // In a folder scanned through a link everything has another path.
        guard PathGuard.canonical(root.path) == root.path else { return memory.forgetAll() }
        memory.forget(moved.map { PathGuard.place(of: $0) })
    }

    /// Scans again when something in the scanned folder was put back.
    func relist(_ restored: Set<String>) {
        if isMoving { return restoredMeanwhile.formUnion(restored) }
        restoredMeanwhile = []
        ownMoves.subtract(restored.map { PathGuard.place(of: $0) })
        guard let root = nav?.folders.first else { return }
        let folder = PathGuard.canonical(root.path) ?? root.path, start = folder == "/" ? folder : folder + "/"
        // By bytes: a name can start with a mark, which Swift joins with the slash to one character.
        guard restored.contains(where: { (PathGuard.place(of: $0) + "/").utf8.starts(with: start.utf8) }) else { return }
        let last = result
        rescan()
        // What a later move says is still true.
        if last?.isUndone(by: restored) == false { result = last }
    }
}
