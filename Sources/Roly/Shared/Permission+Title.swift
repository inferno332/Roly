// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

extension Permission {
    /// The name of its list in System Settings.
    var title: String {
        switch self {
        case .fullDiskAccess: String(localized: "Full Disk Access")
        case .accessibility: String(localized: "Accessibility")
        case .inputMonitoring: String(localized: "Input Monitoring")
        case .screenRecording: String(localized: "Screen Recording")
        case .systemAudio: String(localized: "System Audio Recording")
        case .remoteDesktop: String(localized: "Remote Desktop")
        case .camera: String(localized: "Camera")
        case .microphone: String(localized: "Microphone")
        case .speechRecognition: String(localized: "Speech Recognition")
        case .contacts: String(localized: "Contacts")
        case .calendars: String(localized: "Calendars")
        case .reminders: String(localized: "Reminders")
        case .photos: String(localized: "Photos")
        case .filesAndFolders: String(localized: "Files & Folders")
        case .media: String(localized: "Media & Apple Music")
        case .home: String(localized: "Home")
        case .motion: String(localized: "Motion & Fitness")
        case .focus: String(localized: "Focus")
        case .passkeys: String(localized: "Passkeys")
        case .pasting: String(localized: "Paste from Other Apps")
        case .automation: String(localized: "Automation")
        case .appManagement: String(localized: "App Management")
        case .developerTools: String(localized: "Developer Tools")
        case .bluetooth: String(localized: "Bluetooth")
        }
    }
}

extension [Permission] {
    var titles: String { map(\.title).joined(separator: ", ") }
}
