// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Says that the sizes below are from an earlier scan, while a new one runs.
struct LastScanStrip: View {
    let date: Date
    let cancel: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Sizes from \(date.formatted(.dateTime.weekday().day().month().hour().minute())). Measuring again…")
                .font(.system(size: 12.5))
                .foregroundStyle(Surface.ink(scheme))
            Spacer(minLength: 8)
            Button("Stop", action: cancel).ledgerButton().keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Surface.hairline(scheme)).frame(height: 1)
        }
    }
}
