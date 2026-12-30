// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct UndoTests {
    private let gate = OperationGate()
    /// Some tests empty their part of the Trash. A name that comes free there must not go to a file of another test.
    private let place = "Documents/\(UUID().uuidString)"

    private func file(_ name: String, _ text: String = "first", in home: TestHome) throws -> URL { try home.file("\(place)-\(name)", text) }

    private func move(_ files: URL..., in home: TestHome) async {
        await gate.run("move") { await remove(files, in: home) }
    }

    private func remove(_ files: [URL], in home: TestHome) async {
        let result = await home.history.remove(files.map { .init(path: $0.path, size: 1, purpose: .userFile) }, title: "move")
        #expect(result.failures.isEmpty)
    }

    @Test func putsBackTheNewestMoveFirst() async throws {
        try await TestHome.run(gate: gate) { home in
            let old = try file("old", in: home), a = try file("a", in: home), b = try file("b", in: home)
            #expect(home.history.lastMove == nil && home.history.undoable == nil)
            await home.history.undoLastMove()

            await move(old, in: home)
            await move(a, b, in: home)
            #expect(home.history.undoable?.name == "Move of 2 Items")
            await home.history.undoLastMove()
            #expect(home.exists(a) && home.exists(b) && !home.exists(old))
            #expect(home.history.restored.count == 2 && home.history.failures.isEmpty)

            #expect(home.history.undoable?.count == 1)
            await home.history.undoLastMove()
            #expect(home.exists(old))
            #expect(home.history.undoable == nil && home.history.batches.isEmpty)
        }
    }

    /// An app and its data are two entries in History, but the user removed them with one click.
    @Test func putsBackAllOfOneOperation() async throws {
        try await TestHome.run(gate: gate) { home in
            let app = try file("app/main", in: home).deletingLastPathComponent(), inside = try file("app/data", in: home)
            await gate.run("uninstall") {
                await remove([inside], in: home)
                await remove([app], in: home)
            }
            #expect(home.history.batches.count == 2)
            #expect(home.history.undoable?.count == 2)

            await home.history.undoLastMove()

            #expect(home.exists(inside) && home.exists(app.appending(path: "main")))
            #expect(home.history.failures.isEmpty && home.history.batches.isEmpty)
        }
    }

    @Test func isOffOnceHistoryHasRestoredIt() async throws {
        try await TestHome.run(gate: gate) { home in
            let a = try file("a", in: home), b = try file("b", in: home)
            await move(a, b, in: home)
            let batch = try #require(home.history.batches.first)
            await home.history.restore(batch, only: batch.items[0])
            #expect(home.history.undoable?.items == [batch.items[1]])
            await home.history.restore(try #require(home.history.batches.first))
            #expect(home.history.lastMove == nil)
        }
    }

    @Test func isOffOnceTheTrashWasEmptied() async throws {
        try await TestHome.run(gate: gate) { home in
            let a = try file("a", in: home), b = try file("b", in: home)
            await move(a, b, in: home)
            let items = try #require(home.history.batches.first?.items)

            try FileManager.default.removeItem(at: items[0].trashed)
            home.history.checkLastMove()
            #expect(home.history.undoable?.count == 1)
            await home.history.undoLastMove()
            #expect(home.exists(b) && home.history.restored.count == 1)
            #expect(home.history.failures.map(\.kind) == [.missing], "The lost file is told, as in History")
            #expect(home.history.lastMove == nil)
        }
    }

    @Test func isOffWhileAnOperationRuns() async throws {
        try await TestHome.run(gate: gate) { home in
            let file = try file("a", in: home)
            await move(file, in: home)
            await gate.run("update") {
                #expect(home.history.undoable == nil && home.history.lastMove != nil)
                await home.history.undoLastMove()
                #expect(!home.exists(file))
            }
            #expect(home.history.undoable != nil)
        }
    }

    /// The button in History is on again once the page was left, while the restore still waits.
    @Test func aRestoreThatWasAskedForTwiceRunsOnce() async throws {
        try await TestHome.run(gate: gate) { home in
            let a = try file("a", in: home), b = try file("b", in: home)
            await move(a, b, in: home)
            let batch = try #require(home.history.batches.first)
            let (hold, release) = AsyncStream.makeStream(of: Void.self)
            let update = Task { _ = await gate.run("update") { for await _ in hold {} } }
            await wait { gate.current != nil }
            let clicks = [Task { await home.history.restore(batch, only: batch.items[0]) }, Task { await home.history.restore(batch) },
                          Task { await home.history.restore(batch) }]
            await wait { gate.waiting.count == 3 }
            release.finish()
            await update.value
            for click in clicks { await click.value }

            #expect(home.exists(a) && home.exists(b))
            #expect(home.history.failures.isEmpty, "Nothing is missing, it is back already")
            #expect(home.history.restored.count == 1 && home.history.batches.isEmpty)
        }
    }

    @Test func leavesTheMovesOfAnEarlierStartToHistory() async throws {
        try await TestHome.run(gate: gate) { home in
            await move(try file("a", in: home), in: home)
            let later = HistoryStore(folder: home.support, startup: StartupManager(folders: [], launchctl: { _ in Data() }), gate: gate)
            later.checkLastMove()
            #expect(later.batches.count == 1 && later.lastMove == nil)
        }
    }

    /// Saved paths have the old name, and the Trash is in the home folder as well.
    @Test func restoresAfterTheHomeFolderGotAnotherName() async throws {
        try await TestHome.run(gate: gate) { home in
            let files = FileManager.default, users = home.root.appending(path: "Users")
            let old = users.appending(path: "old"), new = users.appending(path: "new")
            for folder in [".Trash", "Documents"] { try files.createDirectory(at: old.appending(path: folder), withIntermediateDirectories: true) }
            let trashed = old.appending(path: ".Trash/a")
            try Data("first".utf8).write(to: trashed)
            let item = TrashedItem(original: old.appending(path: "Documents/a"), trashed: trashed, size: 5, identity: .init(path: trashed.path))
            let folder = home.root.appending(path: "saved")
            try JSONStore<[HistoryBatch]>(name: "history.json", folder: folder).save([.init(title: "move", items: [item])])
            @MainActor func open() -> HistoryStore {
                HistoryStore(folder: folder, startup: StartupManager(folders: [], launchctl: { _ in Data() }), gate: gate, home: new.path)
            }
            #expect(open().batches.first?.items == [item], "The old folder is still there")

            try files.moveItem(at: old, to: new)
            let history = open()
            history.checkTrash()
            #expect(history.emptied.isEmpty && history.total == open().total)
            await history.restore(try #require(history.batches.first))

            #expect(history.failures.isEmpty)
            #expect(try String(contentsOf: new.appending(path: "Documents/a"), encoding: .utf8) == "first")
            #expect(!home.exists(old))
        }
    }

    @Test func offersAgainWhatCouldNotBePutBack() async throws {
        try await TestHome.run(gate: gate) { home in
            let a = try file("a", in: home), b = try file("b", in: home)
            await move(a, b, in: home)
            _ = try file("a", "newer", in: home)

            await home.history.undoLastMove()
            #expect(home.exists(b) && home.history.restored.map(\.original.path) == [b.path])
            #expect(home.history.failures.map(\.path) == [a.path])
            #expect(try String(contentsOf: a, encoding: .utf8) == "newer", "Never overwrites")
            #expect(home.history.undoable?.count == 1)

            try FileManager.default.removeItem(at: a)
            await home.history.undoLastMove()
            #expect(try String(contentsOf: a, encoding: .utf8) == "first")
            #expect(home.history.failures.isEmpty && home.history.lastMove == nil)
        }
    }

    // MARK: The menu

    private func window(_ home: TestHome) -> (window: NSWindow, view: MoveUndoView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let view = MoveUndoView(history: home.history)
        window.contentView?.addSubview(view)
        return (window, view)
    }

    /// Runs Edit > Undo as the menu does, and says whether it was on.
    private func chooseUndo(in window: NSWindow) -> Bool {
        let item = NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        guard window.validateMenuItem(item) else { return false }
        return window.tryToPerform(Selector(("undo:")), with: item)
    }

    @Test func theEditMenuPutsTheMoveBack() async throws {
        try await TestHome.run(gate: gate) { home in
            let (window, view) = window(home)
            #expect(!chooseUndo(in: window))

            let a = try file("a", in: home), b = try file("b", in: home)
            await move(a, b, in: home)
            view.offer(home.history.undoable)
            #expect(window.undoManager?.undoActionName == "Move of 2 Items")

            view.offer(nil)
            #expect(!chooseUndo(in: window), "Off while an operation runs")
            view.offer(home.history.undoable)
            #expect(chooseUndo(in: window))
            await wait { home.exists(a) && home.exists(b) && gate.current == nil }
            #expect(!chooseUndo(in: window))
        }
    }

    /// The Trash is looked at again when a menu opens, and when Roly comes to the front.
    @Test(arguments: [NSMenu.didBeginTrackingNotification, NSApplication.didBecomeActiveNotification])
    func theEditMenuNoticesAnEmptiedTrash(_ name: Notification.Name) async throws {
        try await TestHome.run(gate: gate) { home in
            let (window, view) = window(home)
            await move(try file("a", in: home), in: home)
            view.offer(home.history.undoable)
            #expect(window.undoManager?.canUndo == true)
            try FileManager.default.removeItem(at: try #require(home.history.batches.first?.items.first).trashed)
            NotificationCenter.default.post(name: name, object: nil)
            #expect(!chooseUndo(in: window))
        }
    }

    @Test func typingInATextFieldIsUndoneBeforeTheMove() async throws {
        try await TestHome.run(gate: gate) { home in
            let (window, view) = window(home), field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
            window.contentView?.addSubview(field)
            window.makeFirstResponder(field)
            let editor = try #require(window.firstResponder as? NSTextView), file = try file("a", in: home)
            await move(file, in: home)
            view.offer(home.history.undoable)
            editor.insertText("typed", replacementRange: NSRange(location: 0, length: 0))

            #expect(chooseUndo(in: window))
            #expect(editor.string.isEmpty && !home.exists(file))
            #expect(chooseUndo(in: window))
            await wait { home.exists(file) }
        }
    }

    @Test func aClosedWindowOffersNothing() async throws {
        try await TestHome.run(gate: gate) { home in
            let (window, view) = window(home)
            await move(try file("a", in: home), in: home)
            view.offer(home.history.undoable)
            view.removeFromSuperview()
            #expect(window.undoManager?.canUndo == false)
            window.contentView?.addSubview(view)
            #expect(window.undoManager?.canUndo == true, "Offered again in the window that opens next")
        }
    }
}
