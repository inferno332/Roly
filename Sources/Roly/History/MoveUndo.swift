// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Offers the last move as Edit > Undo (⌘Z), through the undo manager of the window it sits in.
/// A text field keeps its own, and macOS asks that one first, so typing is undone before a move.
struct MoveUndo: View {
    @Environment(HistoryStore.self) private var history

    var body: some View { Offer(history: history, move: history.undoable) }

    private struct Offer: NSViewRepresentable {
        let history: HistoryStore
        let move: HistoryStore.LastMove?

        func makeNSView(context: Context) -> MoveUndoView { MoveUndoView(history: history) }
        func updateNSView(_ view: MoveUndoView, context: Context) { view.offer(move) }
    }
}

final class MoveUndoView: NSView {
    private let history: HistoryStore
    private var offered: HistoryStore.LastMove?

    init(history: HistoryStore) {
        self.history = history
        super.init(frame: .zero)
        // The Trash can be emptied at any time. Roly looks when it comes to the front, and before a menu opens.
        for name in [NSApplication.didBecomeActiveNotification, NSMenu.didBeginTrackingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(lookAgain), name: name, object: nil)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        offer(nil)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        offer(history.undoable)
    }

    @objc private func lookAgain() {
        history.checkLastMove()
        offer(history.undoable)
    }

    func offer(_ move: HistoryStore.LastMove?) {
        guard move != offered, let undoManager = window?.undoManager else { return }
        undoManager.removeAllActions(withTarget: self)
        offered = move
        guard let move else { return }
        // A group that ends here. The one macOS opens stays, empty, when the move is withdrawn during the same event.
        undoManager.groupsByEvent = false
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { $0.undo() }
        undoManager.setActionName(move.name)
        undoManager.endUndoGrouping()
        undoManager.groupsByEvent = true
    }

    private func undo() {
        // The undo manager has let go of it.
        offered = nil
        Task {
            await history.undoLastMove()
            offer(history.undoable)
        }
    }
}
