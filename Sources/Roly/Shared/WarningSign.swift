// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// A small triangle beside a warning that is otherwise told only by its red tone.
/// It shows when the Mac is set to tell things apart without colour.
struct WarningSign: View {
    var isShown = true
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor

    var body: some View {
        if isShown, withoutColor {
            Image(systemName: "exclamationmark.triangle.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
        }
    }
}
