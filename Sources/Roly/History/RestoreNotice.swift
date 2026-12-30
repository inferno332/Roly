// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Says on every other page what Undo put back, as the History page does for its own.
struct RestoreNotice: View {
    let page: Page
    @Environment(HistoryStore.self) private var history
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if page != .history, !history.restored.isEmpty || !history.failures.isEmpty {
            RestoreSummary(restored: history.restored, failures: history.failures, dismiss: history.dismissRestore)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Color.black.opacity(scheme == .dark ? 0.16 : 0.032))
                .overlay(alignment: .bottom) { Rectangle().fill(Surface.edge(scheme)).frame(height: 1) }
        }
    }
}
