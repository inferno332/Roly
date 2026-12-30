// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import RolyCore

/// The detail lines under "Why is this running?", with a way to copy them.
struct ProcessFacts: View {
    let details: ProcessDetails
    /// The path that is shown below. A command without arguments only repeats it.
    let path: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(details.warnings, id: \.self) { warning in
                Label(warning.text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Surface.warn(scheme))
            }
            ForEach(lines, id: \.self) { Text($0).foregroundStyle(Color.mutedInk) }
            if let command = details.command, command != path {
                Text(command).font(.caption.monospaced()).lineLimit(4).textSelection(.enabled)
            }
            Button("Copy Summary") {
                Clipboard.copy((lines + [details.command].compactMap { $0 }).joined(separator: "\n"))
            }
            .buttonStyle(.link)
        }
        .font(.callout)
    }

    private var lines: [String] {
        var lines: [String] = []
        if let started = details.started {
            lines.append(String(localized: "Started \(started.formatted(.dateTime.weekday().day().month().hour().minute()))"))
        }
        if !details.parents.isEmpty { lines.append(String(localized: "Started by \(details.parents.joined(separator: " › "))")) }
        if let threads = details.threads { lines.append(String(localized: "\(threads) threads")) }
        for port in details.ports {
            let number = port.number.formatted(.number.grouping(.never))
            lines.append(port.isPublic ? String(localized: "Port \(number), open to the network") : String(localized: "Port \(number), this Mac only"))
        }
        if details.keepsAwake { lines.append(String(localized: "Keeps the Mac awake")) }
        return lines
    }
}

private extension ProcessDetails.Warning {
    var text: String {
        switch self {
        case .root: String(localized: "Runs with full control of this Mac.")
        case .zombie: String(localized: "Has ended but is still listed.")
        case .stopped: String(localized: "Is paused.")
        case .publicPort: String(localized: "Accepts connections from other devices.")
        case .longRunning: String(localized: "Has been running for over 90 days.")
        }
    }
}
