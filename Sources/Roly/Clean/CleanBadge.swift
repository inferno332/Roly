// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// A short fact about a group or a row.
struct CleanBadge: View {
    let title: LocalizedStringKey
    let symbol: String
    var isWarning = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = isWarning ? Surface.warn(scheme) : Surface.muted(scheme)

        // Not a Label: list rows tint its icon with the accent colour.
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .accessibilityHidden(true)
            Text(title)
        }
        .foregroundStyle(tint)
        .font(.system(size: 10.5, weight: .semibold))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .stampGround(tint, edge: 0.28)
    }
}
