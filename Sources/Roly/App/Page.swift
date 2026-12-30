// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyArt

enum Page: String, CaseIterable, Identifiable {
    case status, clean, apps, updates, disk, processes, startup, maintenance, tools, history
    var id: Self { self }

    static let groups: [(title: String?, pages: [Page])] = [
        (nil, [.status]),
        (String(localized: "Free Up Space"), [.clean, .apps, .updates, .disk, .history]),
        (String(localized: "System"), [.processes, .startup, .maintenance, .tools]),
    ]

    /// Command-1 to Command-9, then Command-0.
    var shortcut: KeyEquivalent {
        let index = Page.allCases.firstIndex(of: self) ?? 0
        return KeyEquivalent(Character("\((index + 1) % 10)"))
    }

    var title: String {
        switch self {
        case .status: String(localized: "Overview")
        case .clean: String(localized: "Clean Up")
        case .apps: String(localized: "Uninstall Apps")
        case .disk: String(localized: "Disk Usage")
        case .history: String(localized: "History")
        case .processes: String(localized: "Processes")
        case .startup: String(localized: "Startup Items")
        case .updates: String(localized: "Updates")
        case .maintenance: String(localized: "Maintenance")
        case .tools: String(localized: "Tools")
        }
    }

    var symbol: String {
        switch self {
        case .status: "gauge.with.dots.needle.50percent"
        case .clean: "trash"
        case .apps: "xmark.app"
        case .disk: "internaldrive"
        case .history: "clock.arrow.circlepath"
        case .processes: "waveform.path.ecg"
        case .startup: "power"
        case .updates: "arrow.down.circle"
        case .maintenance: "wrench.and.screwdriver"
        case .tools: "square.grid.2x2"
        }
    }

    /// The page's tile in the sidebar, from the illustration palette: warm for the pages that
    /// free space, cool for the ones that look after the system.
    var tileColor: Color {
        let hex: UInt32 = switch self {
        case .status: 0x3152DA
        case .clean: 0xE0533A
        case .apps: 0xD6701E
        case .disk: 0xB0814A
        case .history: 0x9C6B48
        case .processes: 0x3F9A75
        case .startup: 0x253063
        case .updates: 0x223AA6
        case .maintenance: 0x7C829C
        case .tools: 0x3A4064
        }
        return Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Adaptive archival accent tone for the page's own marks. Clean, disk, updates, history and overview also write
    /// with it, so theirs reach 4.5:1 on the paper; the others reach the 3:1 of a mark.
    func accent(_ scheme: ColorScheme) -> Color { tone(scheme) }

    var tone: Tone {
        switch self {
        case .status: Self.statusTone
        case .clean: .brand
        case .apps: Self.appsTone
        case .disk: Self.diskTone
        case .history: Self.historyTone
        case .processes: Self.processesTone
        case .startup: Self.startupTone
        case .updates: Self.updatesTone
        case .maintenance: Self.maintenanceTone
        case .tools: Self.toolsTone
        }
    }

    private static let statusTone = Tone(light: (0.18, 0.31, 0.78), dark: (0.45, 0.58, 0.96))
    private static let appsTone = Tone(light: (0.77, 0.38, 0.10), dark: (0.90, 0.55, 0.25))
    private static let diskTone = Tone(light: (0.54, 0.365, 0.165), dark: (0.83, 0.63, 0.37))
    private static let historyTone = Tone(light: (0.48, 0.29, 0.43), dark: (0.74, 0.53, 0.68))
    private static let processesTone = Tone(light: (0.14, 0.48, 0.35), dark: (0.35, 0.74, 0.58))
    private static let startupTone = Tone(light: (0.24, 0.31, 0.66), dark: (0.52, 0.59, 0.92))
    private static let updatesTone = Tone(light: (0.11, 0.396, 0.506), dark: (0.36, 0.70, 0.83))
    private static let maintenanceTone = Tone(light: (0.28, 0.43, 0.36), dark: (0.52, 0.70, 0.61))
    private static let toolsTone = Tone(light: (0.66, 0.24, 0.30), dark: (0.86, 0.45, 0.50))

    var color: Color {
        switch self {
        case .status, .processes: .softBlue
        case .clean, .updates: .softViolet
        case .apps, .tools: .softRose
        case .disk, .maintenance: .softTeal
        case .history, .startup: .softGreen
        }
    }
}

/// A cream symbol on a small inked tile, drawn in the illustrations' line: an ink edge and a hard shadow.
struct PageIcon: View {
    let page: Page
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(systemName: page.symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(page.accent(scheme))
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
    }
}
