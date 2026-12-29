// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public struct OpenApp: Equatable, Sendable {
    public let bundleID: String
    public let name: String
    /// False for apps that macOS starts again at once, and for background apps.
    public let canQuit: Bool

    public init(bundleID: String, name: String, canQuit: Bool) {
        self.bundleID = bundleID
        self.name = name
        self.canQuit = canQuit
    }
}

/// Finds the open app that a cache belongs to: an exact bundle ID in the path,
/// or the app's exact name as the folder right below a Library folder.
public struct OpenApps: Sendable {
    private let byID: [String: OpenApp]
    private let byName: [String: OpenApp]
    /// Below a Library folder, for apps that name their folder after something else.
    private let byFolder: [String: OpenApp]

    /// `folders` holds the bundle ID of an open app for each folder it is known to use, such as `ZaloData`.
    public init(_ apps: [OpenApp] = [], folders: [String: String] = [:]) {
        // A bundle ID without a dot could be any folder name.
        byID = Dictionary(apps.filter { $0.bundleID.contains(".") }.map { ($0.bundleID, $0) }) { first, _ in first }
        byName = Dictionary(apps.map { ($0.name.lowercased(), $0) }) { first, _ in first }
        let ids = byID
        byFolder = Self.appFolders.merging(folders) { _, found in found }.compactMapValues { ids[$0] }
    }

    /// Folders in `Application Support` and `Caches` that do not carry the name of their app.
    static let appFolders = [
        "Google/Chrome": "com.google.Chrome", "Google/Chrome Beta": "com.google.Chrome.beta",
        "Google/Chrome Canary": "com.google.Chrome.canary", "BraveSoftware/Brave-Browser": "com.brave.Browser",
        "Codex": "com.openai.codex", "ZaloData": "com.vng.zalo", "obs-studio": "com.obsproject.obs-studio",
    ]

    /// Folders where many apps keep their data under their own name, such as `Caches/Microsoft Edge`.
    private static let namedFolders: Set<String> = ["Caches", "Application Support", "Logs", "HTTPStorages", "WebKit"]

    /// The desktop apps that write chats into these folders of the home folder.
    private static let sessionFolders = [
        ".claude/projects": "com.anthropic.claudefordesktop", ".codex/sessions": "com.openai.codex", ".codex/archived_sessions": "com.openai.codex",
    ]

    /// Editors keep a replaced extension loaded until they quit.
    private static let extensionFolders = [
        ".vscode/extensions": "com.microsoft.VSCode", ".vscode-insiders/extensions": "com.microsoft.VSCodeInsiders",
        ".cursor/extensions": "com.todesktop.230313mzl4w4u92",
    ]

    public func owner(of request: RemovalRequest) -> OpenApp? { owner(of: request.path, request.purpose) }
    public func owner(of item: CleanItem) -> OpenApp? {
        item.requests.lazy.compactMap { owner(of: $0.path, $0.purpose) }.first
    }

    private func owner(of path: String, _ purpose: PathGuard.Purpose) -> OpenApp? {
        let parts = path.split(separator: "/").map(String.init)
        if purpose == .userFile { return owner(of: parts, in: Self.sessionFolders) }
        guard purpose == .cache || purpose == .leftover else { return nil }
        if purpose == .cache, let app = owner(of: parts, in: Self.extensionFolders) { return app }
        if let app = parts.lazy.compactMap({ byID[$0] }).first { return app }
        // Settings and saved windows carry the ID with an extension.
        if purpose == .leftover, let name = parts.last as NSString?, ["plist", "savedState"].contains(name.pathExtension),
           let app = byID[name.deletingPathExtension] { return app }
        // Only right below `~/Library/<folder>`, where the name is the app's own.
        return parts.indices.dropLast().lazy.compactMap { index in
            let name = parts[index + 1]
            if parts[index] == "Group Containers" { return owner(ofGroup: name) }
            guard Self.namedFolders.contains(parts[index]) else { return nil }
            return byName[name.lowercased()] ?? byFolder[name] ?? byFolder[parts[(index + 1)...].prefix(2).joined(separator: "/")]
        }.first
    }

    /// A shared container carries the ID with more around it, such as `group.net.whatsapp.WhatsApp.shared`.
    private func owner(ofGroup name: String) -> OpenApp? {
        // The longest, as one ID can be the start of another.
        byID.filter { ".\(name).".contains(".\($0.key).") }.max { $0.key.count < $1.key.count }?.value
    }

    private func owner(of parts: [String], in folders: [String: String]) -> OpenApp? {
        zip(parts, parts.dropFirst()).lazy.compactMap { folders["\($0)/\($1)"].flatMap { byID[$0] } }.first
    }
}
