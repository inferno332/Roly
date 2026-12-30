// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// A place on the artwork that takes a click, though nothing shows there. It is for the pointer only:
/// a control on the page does the same, so the keyboard and VoiceOver do not stop at something unseen.
struct ArtHitArea: View {
    let action: () -> Void

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .onTapGesture(perform: action)
            .accessibilityHidden(true)
    }
}
