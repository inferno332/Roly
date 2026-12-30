// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Something private that macOS lets an app use only after it was allowed, as in Privacy & Security of System Settings.
/// In the order they are listed: what reaches the furthest first.
public enum Permission: CaseIterable, Sendable {
    case fullDiskAccess, accessibility, inputMonitoring, screenRecording, systemAudio, remoteDesktop
    case camera, microphone, speechRecognition
    case contacts, calendars, reminders, photos, filesAndFolders, media, home, motion, focus, passkeys, pasting
    case automation, appManagement, developerTools, bluetooth

    /// Nil for a service that System Settings has no list for, or that is not known here.
    init?(service: String) {
        switch service.replacing(/^kTCCService/, with: "") {
        case "SystemPolicyAllFiles": self = .fullDiskAccess
        // Pressing keys for the user is a service of its own, in the same list as Accessibility.
        case "Accessibility", "PostEvent": self = .accessibility
        case "ListenEvent": self = .inputMonitoring
        case "ScreenCapture": self = .screenRecording
        case "AudioCapture": self = .systemAudio
        case "RemoteDesktop": self = .remoteDesktop
        case "Camera": self = .camera
        case "Microphone": self = .microphone
        case "SpeechRecognition": self = .speechRecognition
        case "AddressBook": self = .contacts
        case "Calendar": self = .calendars
        case "Reminders": self = .reminders
        case "Photos", "PhotosAdd": self = .photos
        case "SystemPolicyDesktopFolder", "SystemPolicyDocumentsFolder", "SystemPolicyDownloadsFolder",
             "SystemPolicyNetworkVolumes", "SystemPolicyRemovableVolumes", "FileProviderDomain": self = .filesAndFolders
        case "MediaLibrary": self = .media
        case "Willow": self = .home
        case "Motion": self = .motion
        case "FocusStatus": self = .focus
        case "WebBrowserPublicKeyCredential": self = .passkeys
        case "Pasteboard": self = .pasting
        case "AppleEvents": self = .automation
        case "SystemPolicyAppBundles": self = .appManagement
        case "DeveloperTool": self = .developerTools
        case "BluetoothAlways": self = .bluetooth
        default: return nil
        }
    }

    /// The list in System Settings where it can be changed. The names are those of Apple's own Privacy & Security extension;
    /// an older macOS that does not know one opens Privacy & Security itself.
    public var settingsURL: URL {
        let list = switch self {
        case .fullDiskAccess: "AllFiles"
        case .accessibility: "Accessibility"
        case .inputMonitoring: "ListenEvent"
        case .screenRecording, .systemAudio: "ScreenCapture"
        case .remoteDesktop: "RemoteDesktop"
        case .camera: "Camera"
        case .microphone: "Microphone"
        case .speechRecognition: "SpeechRecognition"
        case .contacts: "Contacts"
        case .calendars: "Calendars"
        case .reminders: "Reminders"
        case .photos: "Photos"
        case .filesAndFolders: "FilesAndFolders"
        case .media: "Media"
        case .home: "HomeKit"
        case .motion: "Motion"
        case .focus: "Focus"
        case .passkeys: "PasskeyAccess"
        case .pasting: "Pasteboard"
        case .automation: "Automation"
        case .appManagement: "AppBundles"
        case .developerTools: "DevTools"
        case .bluetooth: "Bluetooth"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + list)!
    }

    /// Privacy & Security, with all the lists.
    public static let allSettingsURL = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")!
}
