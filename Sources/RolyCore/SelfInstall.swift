// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Copies Roly to the Applications folder when it was opened right from a download or a disk image.
/// macOS runs a downloaded app from a read-only place until it is moved, and there it cannot update itself.
public struct SelfInstall: Sendable {
    enum Failure: LocalizedError {
        case nameTaken(String)
        var errorDescription: String? {
            switch self {
            case let .nameTaken(path): String(localized: "Another app is already at \(path).")
            }
        }
    }

    private static let name = "Roly.app"
    private let bundle: URL
    private let home: URL
    /// Where it can go, the best place first.
    private let folders: [URL]
    /// Returns the place in the Trash.
    private let trash: @Sendable (URL) throws -> URL?

    public init() {
        self.init(bundle: Bundle.main.bundleURL, home: .homeDirectory,
                  folders: [URL(filePath: "/Applications"), .homeDirectory.appending(path: "Applications")]) {
            var trashed: NSURL?
            try FileManager.default.trashItem(at: $0, resultingItemURL: &trashed)
            return trashed as URL?
        }
    }

    init(bundle: URL, home: URL, folders: [URL], trash: @escaping @Sendable (URL) throws -> URL?) {
        (self.bundle, self.home, self.folders, self.trash) = (bundle, home, folders, trash)
    }

    /// False as well when a copy that is as new is installed already.
    public var isUseful: Bool {
        guard bundle.pathExtension == "app", let place = target else { return false }
        let isReadOnly = (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
        guard isReadOnly || bundle.path.hasPrefix(home.path + "/Downloads/") else { return false }
        guard let installed = info(place) else { return true }
        return Version.isNewer(info(bundle)?.build ?? "", than: installed.build)
    }

    /// Returns the new place. An older copy there goes to the Trash. The download stays.
    public func install() throws -> URL {
        let files = FileManager.default
        guard let place = target else { throw CocoaError(.fileWriteNoPermission) }
        let folder = place.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // Whole before it gets its name, so a full disk cannot leave half an app.
        let copy = folder.appending(path: ".\(UUID().uuidString).app")
        var older: URL?
        do {
            try files.copyItem(at: bundle, to: copy)
            Self.clearDownloadMark(copy)
            if files.fileExists(atPath: place.path) {
                guard let old = info(place)?.id, let new = info(bundle)?.id, SettingsMove.ownIDs(new).contains(old) else { throw Failure.nameTaken(place.path) }
                older = try trash(place)
            }
            try files.moveItem(at: copy, to: place)
        } catch {
            // Never leaves the folder without an app. This does nothing when another one took the place.
            if let older { try? files.moveItem(at: older, to: place) }
            try? files.removeItem(at: copy)
            throw error
        }
        return place
    }

    private var target: URL? {
        folders.first { folder in
            let isThere = FileManager.default.fileExists(atPath: folder.path)
            return FileManager.default.isWritableFile(atPath: isThere ? folder.path : folder.deletingLastPathComponent().path)
        }?.appending(path: Self.name)
    }

    private func info(_ app: URL) -> (id: String, build: String)? {
        // Read from the file: Bundle would keep what it saw first.
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let id = info["CFBundleIdentifier"] as? String else { return nil }
        return (id, info["CFBundleVersion"] as? String ?? "0")
    }

    /// The user has opened this download, so macOS has checked it. With the mark on the copy it would run
    /// that one from a read-only place too.
    private static func clearDownloadMark(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in [app] + inside { removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }
}
