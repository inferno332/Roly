// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Opens and closes with a click anywhere on the title. The standard style takes clicks only on its tiny arrow.
struct RowDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withMotion(Motion.settle) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    DisclosureChevron(isOpen: configuration.isExpanded).frame(width: 12)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 24)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .expandedValue(configuration.isExpanded)
            if configuration.isExpanded { configuration.content.transition(.unfold) }
        }
    }
}

/// The arrow of something that opens. It points down while it is open, and says nothing to VoiceOver.
struct DisclosureChevron: View {
    let isOpen: Bool
    var weight = Font.Weight.bold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: weight))
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            .transaction { if reduceMotion { $0.animation = nil } }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Tells VoiceOver whether what a button opens is open.
    func expandedValue(_ isOpen: Bool) -> some View {
        accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
    }
}

extension DisclosureGroupStyle where Self == RowDisclosureStyle {
    static var row: RowDisclosureStyle { RowDisclosureStyle() }
}
