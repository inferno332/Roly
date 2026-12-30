// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import RolyCore

/// What stayed where it was, grouped by the reason.
struct RemovalFailures: View {
    let failures: [RemovalFailure]
    let title: String?
    @State private var isOpen: Bool

    /// Starts open when nothing else tells what happened.
    init(failures: [RemovalFailure], title: String? = nil, startsOpen: Bool = false) {
        (self.failures, self.title) = (failures, title)
        _isOpen = State(initialValue: startsOpen)
    }

    var body: some View {
        DisclosureGroup(title ?? String(localized: "\(failures.count) items could not be moved"), isExpanded: $isOpen) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(RemovalFailure.Kind.allCases, id: \.self) { kind in
                        let group = failures.filter { $0.kind == kind }
                        if !group.isEmpty {
                            header(kind, of: group)
                            ForEach(group, content: FailureRow.init)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // As tall as the list, until it has to scroll.
            .frame(maxHeight: 180).fixedSize(horizontal: false, vertical: true)
        }
        .disclosureGroupStyle(.row)
    }

    private func header(_ kind: RemovalFailure.Kind, of group: [RemovalFailure]) -> some View {
        HStack {
            Text("\(kind.title) (\(group.count))").font(.callout.weight(.medium))
            Spacer()
            // Full Disk Access does not help with what belongs to root.
            if kind == .permission, group.contains(where: { AppBlocker.check(URL(filePath: $0.path)) != .rootOwned }) {
                Link("Allow Full Disk Access…", destination: FullDiskAccess.settingsURL)
            }
        }
        .padding(.top, 6)
    }
}

private struct FailureRow: View {
    let failure: RemovalFailure

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(failure.path).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle).help(failure.path)
                Text(failure.reason).font(.caption).foregroundStyle(Color.mutedInk)
            }
            Spacer()
            Group {
                if failure.kind != .missing {
                    Button("Show in Finder", systemImage: "folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: failure.path)])
                    }
                    .help("Show in Finder")
                    .accessibilityLabel(Text(verbatim: (failure.path as NSString).lastPathComponent), action: "Show in Finder")
                }
                Button("Copy Path", systemImage: "doc.on.doc") {
                    Clipboard.copy(failure.path)
                }
                .help("Copy Path")
                .accessibilityLabel(Text(verbatim: (failure.path as NSString).lastPathComponent), action: "Copy Path")
            }
            .labelStyle(.iconOnly).ledgerGhostButton(compact: true)
        }
    }
}

extension RemovalFailure.Kind {
    var title: String {
        switch self {
        case .permission: String(localized: "Not allowed by macOS")
        case .inUse: String(localized: "App is open")
        case .changed: String(localized: "Changed since the scan")
        case .protected: String(localized: "Protected")
        case .missing: String(localized: "Already gone")
        case .other: String(localized: "Other problems")
        }
    }
}
