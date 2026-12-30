// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

extension View {
    /// Shows a selected `List` row with a soft wash. The system fills it with the solid accent
    /// colour, on which ink, muted and status colours cannot be read.
    /// Pass another `color` where the row already uses the brand wash for something else.
    func selectionWash(_ isSelected: Bool, color: Color = .brand) -> some View {
        modifier(SelectionWash(isSelected: isSelected, color: color))
    }
}

private struct SelectionWash: ViewModifier {
    let isSelected: Bool
    let color: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor

    func body(content: Content) -> some View {
        content
            .background { SystemHighlightRemover() }
            .listRowBackground(
                (isSelected ? Surface.tintWash(color, scheme) : Color.clear).overlay(alignment: .leading) {
                    // The wash is faint, so whoever asks for more than a tone gets a bar as well.
                    if isSelected, withoutColor || DisplayContrast.shared.isIncreased { Rectangle().fill(color).frame(width: 3) }
                })
    }
}

/// `List` has no way to turn its own highlight off, so this asks the table behind it.
private struct SystemHighlightRemover: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeHighlight()
        }

        func removeHighlight() {
            var view = superview
            while let current = view, !(current is NSTableView) { view = current.superview }
            guard let table = view as? NSTableView, table.selectionHighlightStyle != .none else { return }
            // One turn later: SwiftUI calls this while the table lays out its rows, which is no time to change the table.
            DispatchQueue.main.async { [weak table] in
                if let table, table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
            }
        }
    }

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.removeHighlight() }
}
