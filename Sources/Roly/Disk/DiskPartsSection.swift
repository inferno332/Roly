// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

/// Explains the used space of the startup disk, also what no scan can list. Nothing here can be moved.
struct DiskPartsSection: View {
    let disk: StartupDiskParts
    /// Counted as available in the figure at the top of the page, but still in use by the parts.
    let purgeable: Int64
    /// Nil while it is not known.
    let snapshots: Int?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DiskStartHeader(title: String(localized: "What is in the used space"), detail: capacityBytes(disk.total))
            ForEach(disk.parts) { part in row(part) }
        }
    }

    private func row(_ part: StartupDiskParts.Part) -> some View {
        let notes = notes(on: part)
        return DiskStartRow(title: part.kind.title) {
            VStack(alignment: .leading, spacing: 2) {
                Text(part.kind.sentence)
                ForEach(notes, id: \.self) { Text($0) }
            }
            .font(.system(size: 12))
            .foregroundStyle(Surface.muted(scheme))
            .fixedSize(horizontal: false, vertical: true)
        } trailing: {
            Text(size(part.size))
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Surface.ink(scheme))
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(part.kind.title), \(size(part.size)). \(([part.kind.sentence] + notes).joined(separator: " "))"))
        .accessibilityAddTraits(.isStaticText)
    }

    /// Whole gigabytes are enough here, and the column lines up.
    private func size(_ count: Int64) -> String {
        let parts = shortBytes(Double(count))
        return "\(parts.number) \(parts.unit)"
    }

    /// Both are inside the size of the data, not on top of it.
    func notes(on part: StartupDiskParts.Part) -> [String] {
        guard part.kind == .data else { return [] }
        var notes: [String] = []
        if purgeable >= 100_000_000, purgeable < part.size {
            notes.append(String(localized: "macOS can clear about \(size(purgeable)) of this by itself, so the figure at the top counts it as available."))
        }
        if let snapshots, snapshots > 0 { notes.append(String(localized: "Includes \(snapshots) Time Machine snapshots.")) }
        return notes
    }
}

extension StartupDiskParts.Kind {
    var title: String {
        switch self {
        case .data: String(localized: "Data")
        case .system: "macOS"
        case .startup: String(localized: "Startup and recovery")
        case .update: String(localized: "macOS updates")
        case .swap: String(localized: "Swap and sleep image")
        case let .other(name): name
        }
    }

    var sentence: String {
        switch self {
        case .data: String(localized: "Your files, your apps and their data. Scan it to see more.")
        case .system: String(localized: "The system itself, sealed by Apple. It is the same on every Mac with this version.")
        case .startup: String(localized: "Parts of macOS that the Mac needs to start, to update and to repair itself.")
        case .update: String(localized: "Updates that macOS has downloaded or prepared.")
        case .swap: String(localized: "Memory that macOS keeps on the disk. A restart clears the swap.")
        case .other: String(localized: "Another volume on the same disk.")
        }
    }
}
