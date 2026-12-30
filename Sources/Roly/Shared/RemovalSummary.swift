// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import RolyArt
import RolyCore

/// Says what was moved, and lists everything that was not.
struct RemovalSummary: View {
    let result: RemovalResult
    let dismiss: () -> Void
    @Environment(HistoryStore.self) private var history
    @Environment(\.colorScheme) private var scheme

    /// Undo takes back the last move. By then that can be another one than this.
    private var isLastMove: Bool {
        guard let item = history.lastMove?.items.first else { return false }
        return result.moved.contains { $0.id == item.id }
    }

    var body: some View {
        let ink = Surface.ink(scheme)
        let muted = Surface.muted(scheme)

        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        let accent = result.moved.isEmpty ? Surface.warn(scheme) : Surface.ok(scheme)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: result.moved.isEmpty ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text(result.summary)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if isLastMove {
                    Button("Undo", action: undo)
                        .ledgerButton()
                        .disabled(history.undoable == nil)
                        .help("Put everything back where it was")
                }
                if !result.moved.isEmpty {
                    Button("Open Trash", action: openTrash)
                        .ledgerButton()
                }
                Button("Hide", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .ledgerGhostButton(compact: true)
                    .help("Hide this message")
            }
            if !result.moved.isEmpty {
                Text("Disk space is freed only after you empty the Trash. To get items back, open History.")
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !result.failures.isEmpty { RemovalFailures(failures: result.failures, startsOpen: result.moved.isEmpty) }
        }
        .padding(14)
        .background {
            ZStack(alignment: .top) {
                shape.fill(Surface.rim(scheme)).offset(y: 1)
                shape.fill(Surface.card(scheme))
                Rectangle().fill(accent).frame(height: 2).clipShape(shape)
            }
        }
        .overlay { shape.strokeBorder(Surface.edge(scheme), lineWidth: 1) }
    }

    /// What could not be put back is told by `RestoreNotice`, so this line is out of date either way.
    private func undo() {
        Task {
            await history.undoLastMove()
            dismiss()
        }
    }

    private func openTrash() {
        NSWorkspace.shared.open(URL.homeDirectory.appending(path: ".Trash"))
    }
}

extension RemovalResult {
    var summary: String {
        moved.isEmpty
            ? String(localized: "Nothing was moved to the Trash")
            : String(localized: "Moved \(moved.count) items (\(bytes(movedSize))) to the Trash")
    }
}
