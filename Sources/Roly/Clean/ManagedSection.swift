// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import RolyCore

/// Large data that only its own app should clean up. Nothing here can be selected.
struct ManagedSection: View {
    let items: [ManagedItem]
    let isSearching: Bool
    @State private var isExpanded = false

    var body: some View {
        let isOpen = isExpanded || isSearching
        CleanGroupHeader(title: String(localized: "Managed by other apps"),
                         note: String(localized: "Large data that is safer to clean up where it was made. Shown for information and not counted above."),
                         symbol: "externaldrive.badge.person.crop", color: .softBlue, size: items.reduce(0) { $0 + $1.size },
                         count: String(localized: "\(items.count) items"), isOpen: isOpen) {
            isExpanded.toggle()
        } selector: {} accessory: {
            CleanBadge(title: "Information only", symbol: "info.circle")
        }
        if isOpen {
            ForEach(items) { ManagedRow(item: $0).padding(.leading, 52) }
        }
    }
}

private struct ManagedRow: View {
    let item: ManagedItem
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = Surface.ink(scheme)
        let muted = Surface.muted(scheme)

        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Text((item.path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.advice)
                    .font(.caption)
                    .foregroundStyle(muted)
            }
            Spacer()
            Text(bytes(item.size))
                .monospacedDigit()
                .foregroundStyle(ink)
            Button("Show in Finder", systemImage: "folder", action: showInFinder)
                .labelStyle(.iconOnly)
                .ledgerGhostButton(compact: true)
                .help("Show in Finder")
                .accessibilityLabel(Text(verbatim: item.title), action: "Show in Finder")
        }
        .help(item.path)
        .contextMenu { Button("Show in Finder", action: showInFinder) }
    }

    private func showInFinder() {
        let url = URL(filePath: item.path)
        // The folder is hidden, so it is opened rather than shown among others.
        if item.isTrash { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}
