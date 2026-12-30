// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

@MainActor @Observable
final class HistoryStore {
    private(set) var batches: [HistoryBatch]
    private(set) var failures: [RemovalFailure] = []
    /// What the last restore put back, so the page can say so.
    private(set) var restored: [TrashedItem] = []
    private(set) var error: String?
    /// Everything moved so far, less what was put back.
    private(set) var total: MovedTotal
    private let totalStore: JSONStore<MovedTotal>
    private let store: JSONStore<[HistoryBatch]>
    private let journal: RemovalJournal
    private let startup: StartupManager
    private let gate: OperationGate
    /// Made anew for each move, so it knows the Always Skip list of that moment.
    private let trasher: () -> Trasher
    @ObservationIgnored private var activeMoves = 0
    /// What was moved since Roly started. One operation can make several entries, such as an app and its data.
    @ObservationIgnored private var moves: [(operation: Int, entries: Set<HistoryBatch.ID>)] = []

    /// What Edit > Undo puts back.
    struct LastMove: Equatable {
        /// The last one first, so a folder is back before a file that was moved out of it.
        let items: [TrashedItem]
        /// How many of them are still in the Trash.
        let count: Int
        var name: String { String(localized: "Move of \(count) Items") }
    }
    /// The newest move of this session that still has something in the Trash.
    private(set) var lastMove: LastMove?
    /// Nil while an operation runs, which can be moving more.
    var undoable: LastMove? { gate.current == nil ? lastMove : nil }

    init(
        folder: URL = AppSupport.folder, startup: StartupManager = StartupManager(), gate: OperationGate = .shared,
        home: String = URL.homeDirectory.path, trasher: @escaping () -> Trasher = { Trasher() }
    ) {
        totalStore = JSONStore(name: "moved-total.json", folder: folder)
        store = JSONStore(name: "history.json", folder: folder)
        journal = RemovalJournal(folder: folder)
        (self.startup, self.gate, self.trasher) = (startup, gate, trasher)
        let stored = store.loadOrSetAside() ?? [], saved = stored.map { $0.followingHome(home) }
        // Picks up files moved just before a crash or a forced quit.
        let recovered = HistoryBatch.withoutReplaced(journal.recover(into: saved))
        batches = recovered
        var total = totalStore.load() ?? MovedTotal(saved)
        let known = Set(saved.flatMap(\.items).map(\.id))
        total.add(recovered.flatMap(\.items).filter { !known.contains($0.id) })
        self.total = total
        if recovered != stored { save() }
    }

    func remove(
        _ requests: [RemovalRequest], title: String, openApp: @Sendable (RemovalRequest) -> String? = { _ in nil }
    ) async -> RemovalResult {
        let operation = gate.started
        var batch = HistoryBatch(title: title, items: [])
        activeMoves += 1
        let stopped = await startup.unload(before: requests)
        let result = await trasher().move(requests, onMove: { [journal, batch] in journal.append($0, to: batch) }, openApp: openApp)
        await startup.reload(stopped, except: result.moved)
        activeMoves -= 1
        if !result.moved.isEmpty {
            batch.items = result.moved
            total.add(result.moved)
            batches = HistoryBatch.trimmed(HistoryBatch.withoutReplaced([batch] + batches))
            if moves.last?.operation != operation { moves.append((operation, [])) }
            moves[moves.count - 1].entries.insert(batch.id)
            save()
            // What it says is about an older move.
            dismissRestore()
            checkLastMove()
        }
        return result
    }

    /// Restores the whole batch, or only the given item.
    func restore(_ batch: HistoryBatch, only item: TrashedItem? = nil) async {
        await putBack(item.map { [$0] } ?? batch.items, title: String(localized: "Restore “\(batch.title)”"))
    }

    /// Restores the last move, as the button in History does.
    func undoLastMove() async {
        guard let move = undoable else { return }
        await putBack(move.items, title: UndoManager().undoMenuTitle(forUndoActionName: move.name))
    }

    private func putBack(_ items: [TrashedItem], title: String) async {
        // The history is up to date before the next operation starts.
        await gate.run(title) {
            // Asked for twice, the second one waits here while the first puts them back.
            let listed = Set(batches.flatMap(\.items).map(\.id)), left = items.filter { listed.contains($0.id) }
            guard !left.isEmpty else { return }
            let outcome = await trasher().restore(left)
            // Its job was stopped when the launch file went to the Trash.
            await startup.load(after: outcome.restored)
            finish(outcome)
        }
    }

    private func finish(_ outcome: (restored: [TrashedItem], failures: [RemovalFailure])) {
        failures = outcome.failures
        restored = outcome.restored
        total.takeBack(outcome.restored)
        let back = Set(outcome.restored.map(\.id))
        batches = batches.compactMap { batch in
            guard batch.items.contains(where: { back.contains($0.id) }) else { return batch }
            var left = batch
            left.items.removeAll { back.contains($0.id) }
            return left.items.isEmpty ? nil : left
        }
        save()
        checkTrash()
    }

    /// Runs after every move, and when the Trash may have been emptied or a drive disconnected.
    func checkLastMove() {
        let last = findLastMove()
        if lastMove != last { lastMove = last }
    }

    private func findLastMove() -> LastMove? {
        for move in moves.reversed() {
            // The newest entry comes first already.
            let items = batches.filter { move.entries.contains($0.id) }.flatMap { $0.items.reversed() }
            let count = items.count(where: \.isInTrash)
            if count > 0 { return LastMove(items: items, count: count) }
        }
        return nil
    }

    func dismissRestore() {
        failures = []
        restored = []
    }

    /// Batches with nothing left to restore, because the Trash was emptied.
    private(set) var emptied: Set<HistoryBatch.ID> = []
    /// Batches that can be restored once their drive is connected again.
    private(set) var offline: Set<HistoryBatch.ID> = []
    func checkTrash() {
        let absent = batches.filter { !$0.items.contains(where: \.isInTrash) }
        offline = Set(absent.filter { $0.items.contains(where: \.isOnDisconnectedDisk) }.map(\.id))
        emptied = Set(absent.map(\.id)).subtracting(offline)
        checkLastMove()
    }

    func forgetEmptied() {
        batches.removeAll { emptied.contains($0.id) }
        emptied = []
        save()
    }

    private func save() {
        do {
            try store.save(batches)
            try totalStore.save(total)
            error = nil
            // Another page may still be moving files that are only in the journal.
            if activeMoves == 0 { journal.clear() }
        } catch { self.error = String(localized: "Could not save the history: \(error.localizedDescription)") }
    }
}
