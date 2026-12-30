// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// The row that names a group and opens it.
struct CleanGroupHeader<Selector: View, Accessory: View>: View {
    let title: String
    let note: String
    let symbol: String
    let color: Color
    let size: Int64
    let count: String
    let isOpen: Bool
    let toggle: () -> Void
    @ViewBuilder let selector: Selector
    /// Follows the title: badges and small menus.
    @ViewBuilder let accessory: Accessory
    @State private var isHovered = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = Surface.ink(scheme)
        let muted = Surface.muted(scheme)

        HStack(spacing: 12) {
            // A button of its own, so the keyboard can open the group. VoiceOver reads the whole row here.
            Button { withMotion(Motion.settle) { toggle() } } label: {
                DisclosureChevron(isOpen: isOpen, weight: .semibold)
                    .foregroundStyle(muted)
                    .frame(width: 12, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(FocusablePlainButtonStyle())
            .accessibilityLabel(title)
            .accessibilityValue(Text(verbatim: spoken))
            .accessibilityHint(note)
            // VoiceOver can jump between groups by heading.
            .accessibilityAddTraits(.isHeader)
            selector
            RowSymbol(name: symbol, color: color)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(ink)
                        .accessibilityHidden(true)
                    accessory
                }
                Text(note)
                    .font(.callout)
                    .foregroundStyle(muted)
                    .lineLimit(2)
                    .accessibilityHidden(true)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(bytes(size))
                    .foregroundStyle(ink)
                Text(count)
                    .font(.callout)
                    .foregroundStyle(muted)
            }
            .monospacedDigit()
            .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(isHovered ? ink.opacity(0.035) : Color.clear, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        // The whole row opens the group; the checkbox keeps its own click.
        .onTapGesture { withMotion(Motion.settle) { toggle() } }
    }

    private var spoken: String {
        [isOpen ? String(localized: "Expanded") : String(localized: "Collapsed"), bytes(size), count].joined(separator: ", ")
    }
}
