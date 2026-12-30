// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What macOS lets each app use. This is private: it is only shown, and must never be logged, saved or put into a report to send.
public struct PermissionReport: Equatable, Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        /// The path of the app or program. For one that is gone, what macOS knows it by.
        public let id: String
        public let name: String
        public let permissions: [Permission]
        /// What macOS knows it by. An app can have helpers with permissions of their own.
        let clients: Set<String>
    }

    public let apps: [Entry]
    /// Still in the lists of macOS, but not found on this Mac any more.
    public let gone: [Entry]
    /// Since macOS 27 the user's own list, with the camera, the microphone and personal data, is where no app can read it.
    public let isPartial: Bool

    /// Nil without Full Disk Access, or when macOS keeps the lists in a way that is not known here.
    public static func read() async -> PermissionReport? { PermissionReport(files: FullDiskAccess.databases) }

    init?(files: [URL], locate: (String) -> URL? = AppLookup.url) {
        let lists = files.map(PrivacyDatabase.grants)
        let grants = Set(lists.compactMap(\.self).joined())
        guard lists.contains(where: { $0 != nil }) else { return nil }
        isPartial = lists.contains { $0 == nil }

        var owned: [Owner: Set<PrivacyDatabase.Grant>] = [:]
        for (client, grants) in Dictionary(grouping: grants, by: \.client) {
            guard let owner = Owner(client, locate: locate) else { continue }
            owned[owner, default: []].formUnion(grants)
        }
        func entries(where isListed: (Owner) -> Bool) -> [Entry] {
            owned.filter { isListed($0.key) }.map { owner, grants in
                let allowed = Set(grants.map(\.permission))
                return Entry(id: owner.id, name: owner.name, permissions: Permission.allCases.filter(allowed.contains), clients: Set(grants.map(\.client)))
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        apps = entries { !$0.isGone }
        gone = entries { $0.isGone }
    }

    /// Another copy of the app shares its bundle ID, and with it what it may use.
    public func permissions(of app: InstalledApp) -> [Permission] {
        apps.first { $0.id == app.url.path || $0.clients.contains(app.bundleID) }?.permissions ?? []
    }
}

/// The app that a client in the lists of macOS belongs to.
private struct Owner: Hashable {
    let id: String
    let isGone: Bool

    /// Where the programs of macOS itself are. Its apps, such as Terminal, are elsewhere and are listed like any other.
    private static let systemFolders = ["/System/Library/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/bin/", "/sbin/", "/Library/Apple/"]

    /// Nil for a part of macOS, and for what is on a disk that is not connected now.
    init?(_ client: String, locate: (String) -> URL?) {
        let isPath = client.hasPrefix("/")
        let place = isPath ? client : AppLookup.possibleIDs(in: client).lazy.compactMap(locate).first?.path
        guard let place else {
            guard !client.hasPrefix("com.apple.") else { return nil }
            (id, isGone) = (client, true)
            return
        }
        guard !Self.systemFolders.contains(where: place.hasPrefix) else { return nil }
        let files = FileManager.default, parts = place.split(separator: "/")
        if parts.count > 1, parts[0] == "Volumes", !files.fileExists(atPath: "/Volumes/" + parts[1]) { return nil }
        // A helper inside an app counts as that app.
        let end = parts.firstIndex { $0.hasSuffix(".app") } ?? parts.endIndex - 1
        guard end >= 0 else { return nil }
        id = "/" + parts[...end].joined(separator: "/")
        isGone = !files.fileExists(atPath: id)
    }

    var name: String {
        guard id.hasPrefix("/") else { return id }
        let name = FileManager.default.displayName(atPath: id).replacing(/\.app$/, with: "")
        // Some tools are named after their version only.
        return name.contains(where: \.isLetter) ? name : (id as NSString).abbreviatingWithTildeInPath
    }
}
