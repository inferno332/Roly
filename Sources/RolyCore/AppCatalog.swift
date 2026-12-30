// SPDX-License-Identifier: GPL-3.0-or-later
import CoreServices
import Foundation

public struct InstalledApp: Identifiable, Equatable, Sendable {
    public let url: URL
    /// The file name, which data in the Library is named after.
    public let name: String
    /// The name Finder shows, when it is a different one.
    public var localizedName: String?
    /// What the app calls itself, such as "Code" for Visual Studio Code. Many apps name their data after it.
    public var innerName: String?
    /// The folder that an editor of JetBrains, or Android Studio, says it keeps its data in.
    public var dataFolder: String?
    /// The folder in a cache folder where an Electron app keeps the updates it downloads.
    var updateFolder: String?
    public let bundleID: String
    public let version: String
    public let build: String
    public let feedURL: URL?
    public let isAppStore: Bool
    public let lastUsed: Date?
    /// The newest change to the app's own data, for when macOS has no date.
    public var lastActivity: Date?
    public var installed: Date?
    /// The Homebrew cask that installed it.
    public var cask: String?
    public var isHomebrew: Bool { cask != nil }
    /// Whether Homebrew can tell when that cask is outdated.
    var hasCaskVersion = true
    public var electronFeed: ElectronFeed?
    /// On a disk other than the startup disk.
    public var isExternal = false
    /// In the home folder, outside the Applications folders.
    public var isElsewhere = false
    public var traits: Set<Trait> = []
    public var id: String { url.path }
    public var displayName: String { localizedName ?? name }

    /// Whether an app that runs from `path` is the one at `app`. macOS starts an app that was not moved since its download from a
    /// copy with a made-up place, which keeps only the name.
    public static func isSame(running path: String, as app: String) -> Bool {
        // The app in the folder can be a link to the one that runs.
        path == app || PathGuard.canonical(app) == path || path.contains("/AppTranslocation/") && (path as NSString).lastPathComponent == (app as NSString).lastPathComponent
    }

    /// Finds an app by either of its names or its identifier.
    public func matches(_ search: String) -> Bool {
        [displayName, name, bundleID].contains { $0.localizedStandardContains(search) }
    }

    /// A new version or build is a different app to measure again.
    public var cacheKey: String { "\(url.path)|\(version)|\(build)" }

    /// An identifier names files, so it is never allowed to act as a path.
    static func isIdentifier(_ id: String) -> Bool { id.wholeMatch(of: /[A-Za-z0-9-]+(\.[A-Za-z0-9_-]+)+/) != nil }

    public enum Trait: Equatable, Sendable { case browser, systemExtension, inputMethod, developerTools }
    public enum Usage: Equatable, Sendable { case recent, unused, unknown }
    public enum LastSeen: Equatable, Sendable { case opened(Date), activity(Date), unknown }

    public var lastSeen: LastSeen {
        if let lastUsed { return .opened(lastUsed) }
        return lastActivity.map(LastSeen.activity) ?? .unknown
    }

    public var lastSeenDate: Date? { lastUsed ?? lastActivity }

    /// Whether the app was used in the last six months. macOS does not know
    /// this for every app, and says nothing about one that simply stays open.
    public func usage(isRunning: Bool, now: Date = .now) -> Usage {
        // Terminal runs the compiler and git inside Xcode without ever opening it.
        if isRunning || traits.contains(.developerTools) { return .recent }
        guard let date = lastSeenDate else { return .unknown }
        let limit = Calendar.current.date(byAdding: .month, value: -6, to: now) ?? now
        return date < limit ? .unused : .recent
    }
}

public struct AppCatalog: Sendable {
    public static let defaultFolders = [URL(filePath: "/Applications"), .homeDirectory.appending(path: "Applications")]
    private let givenFolders: [URL]
    private let library: URL
    private let homebrew: HomebrewRecord
    /// The name of an app as Finder shows it, with or without its extension.
    var finderName: @Sendable (String) -> String = { FileManager.default.displayName(atPath: $0) }

    /// Where macOS knows an app with this identifier, also outside the usual folders. Some of them can be gone.
    var knownPlaces: @Sendable (String) -> [URL] = { id in
        LSCopyApplicationURLsForBundleIdentifier(id as CFString, nil)?.takeRetainedValue() as? [URL] ?? []
    }

    public init(
        folders: [URL] = defaultFolders,
        library: URL = .libraryDirectory,
        homebrew: HomebrewRecord = HomebrewRecord()
    ) {
        givenFolders = folders
        self.library = library
        self.homebrew = homebrew
    }

    /// One of them can be a link, for example to another disk, and a link is not followed when a folder is listed.
    private var folders: [URL] {
        let folders = givenFolders.map { folder in
            guard (try? FileManager.default.destinationOfSymbolicLink(atPath: folder.path)) != nil else { return folder }
            return PathGuard.canonical(folder.path).map { URL(filePath: $0) } ?? folder
        }
        // One can be a link to the other, and each app is listed once.
        var seen: Set<String> = []
        return folders.filter { seen.insert($0.path).inserted }
    }

    public func installedApps() async -> [InstalledApp] {
        let brewed = homebrew.casks()
        return folders.flatMap(appURLs).compactMap { read($0, brewed: brewed) }.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    /// Apps kept in other folders of the home folder, such as Downloads. Spotlight finds them, so an app
    /// missing here is no proof that it is gone.
    public func appsElsewhere(home: URL = .homeDirectory) async -> [InstalledApp] {
        let paths = await Spotlight.paths("kMDItemContentType == 'com.apple.application-bundle'", in: home.path)
        let brewed = homebrew.casks()
        // One that is stored only in iCloud cannot be read in here, so it is left out.
        return FolderReader.withoutDownloads {
            paths.filter { isElsewhere($0, home: home.path) }.compactMap { path in
                var app = read(URL(filePath: path), brewed: brewed)
                app?.isElsewhere = true
                return app
            }
        }
    }

    /// Folders that hold apps a developer builds, or parts of other software.
    private static let workFolders: Set<String> = ["build", "dist", "deriveddata", "node_modules", "pods", "vendor", "target", "out"]

    /// Only apps the user put there: not hidden, not part of something else, and not build results.
    func isElsewhere(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/"), !folders.contains(where: { path.hasPrefix($0.path + "/") }) else { return false }
        let parents = path.dropFirst(home.count + 1).split(separator: "/").dropLast().map { $0.lowercased() }
        return !parents.isEmpty && parents[0] != "library" && !parents.contains { folder in
            folder.hasPrefix(".") || Self.workFolders.contains(folder)
                || [".app", ".bundle", ".framework", ".xcarchive", ".photoslibrary"].contains { folder.hasSuffix($0) }
        }
    }

    /// Where the apps are, without reading them.
    public func appURLs() -> [URL] { folders.flatMap(appURLs) }

    private func appURLs(in folder: URL) -> [URL] {
        let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants, .skipsHiddenFiles])
        var apps: [URL] = []
        while let url = walker?.nextObject() as? URL {
            if url.pathExtension == "app" {
                // Safari and other system apps only appear to be in this folder.
                let real = url.resolvingSymlinksInPath().path
                if !real.hasPrefix("/System/") { apps.append(url) }
                walker?.skipDescendants()
            } else if (walker?.level ?? 0) >= 2 {
                walker?.skipDescendants()
            }
        }
        return apps
    }

    private func read(_ url: URL, brewed: [String: String]) -> InstalledApp? {
        // Bundle caches its contents, so read the file to see updates.
        guard let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let id = info["CFBundleIdentifier"] as? String else { return nil }
        let used = MDItemCreate(nil, url.path as CFString)
            .flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
        let feed = (info["SUFeedURL"] as? String).flatMap { URL(string: $0) }
        var app = InstalledApp(
            url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id,
            version: info["CFBundleShortVersionString"] as? String ?? "",
            build: info["CFBundleVersion"] as? String ?? "",
            feedURL: feed?.scheme == "https" ? feed : nil,
            isAppStore: FileManager.default.fileExists(atPath: url.path + "/Contents/_MASReceipt/receipt"),
            lastUsed: used)
        if Self.hasTranslatedNames(url) {
            let shown = finderName(url.path).replacing(/\.app$/, with: "")
            if shown != app.name { app.localizedName = shown }
        }
        app.innerName = info["CFBundleName"] as? String
        app.dataFolder = Self.dataFolder(of: url)
        if used == nil { app.lastActivity = latestActivity(of: id) }
        if let feed = try? String(contentsOf: url.appending(path: "Contents/Resources/app-update.yml"), encoding: .utf8) {
            app.electronFeed = ElectronFeed.parse(feed)
            app.updateFolder = ElectronFeed.downloadFolder(in: feed, of: id)
        }
        let dates = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
        app.installed = dates?.addedToDirectoryDate ?? dates?.creationDate
        app.cask = brewed[url.path] ?? brewed[url.resolvingSymlinksInPath().path]
        app.hasCaskVersion = app.cask.map(homebrew.tellsUpdates) ?? true
        app.isExternal = url.resolvingSymlinksInPath().path.hasPrefix("/Volumes/")
        app.traits = Self.traits(of: url, info: info)
        if Self.providesDeveloperTools(url) { app.traits.insert(.developerTools) }
        return app
    }

    /// Without these Finder shows the file name. For an app that is new to macOS the question registers it first, which can
    /// keep the thread waiting without an end, so it is not asked for nothing.
    private static func hasTranslatedNames(_ app: URL) -> Bool {
        let resources = app.path + "/Contents/Resources", files = FileManager.default
        if files.fileExists(atPath: resources + "/InfoPlist.loctable") { return true }
        let names = (try? files.contentsOfDirectory(atPath: resources)) ?? []
        return names.contains { $0.hasSuffix(".lproj") && files.fileExists(atPath: "\(resources)/\($0)/InfoPlist.strings") }
    }

    /// Such as `IntelliJIdea2026.2`. The name changes with each version, so the app itself has to tell.
    private static func dataFolder(of app: URL) -> String? {
        struct Product: Decodable { let dataDirectoryName: String? }
        return (try? Data(contentsOf: app.appending(path: "Contents/Resources/product-info.json")))
            .flatMap { try? JSONDecoder().decode(Product.self, from: $0) }?.dataDirectoryName
    }

    /// Whether commands such as `git` and `swift` run from inside this app, as `xcode-select -p` tells.
    /// The link exists only after a choice was made; until then macOS uses Xcode in Applications.
    static func providesDeveloperTools(_ app: URL, link: String = "/var/db/xcode_select_link") -> Bool {
        let chosen = (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) ?? "/Applications/Xcode.app/Contents/Developer"
        return chosen.hasPrefix(app.path + "/")
    }

    private static func traits(of url: URL, info: [String: Any]) -> Set<InstalledApp.Trait> {
        var traits = Set<InstalledApp.Trait>()
        let schemes = (info["CFBundleURLTypes"] as? [[String: Any]] ?? []).flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        if schemes.contains(where: { $0.lowercased() == "https" }) { traits.insert(.browser) }
        if info["InputMethodConnectionName"] != nil { traits.insert(.inputMethod) }
        if FileManager.default.fileExists(atPath: url.path + "/Contents/Library/SystemExtensions") { traits.insert(.systemExtension) }
        return traits
    }

    /// The newest change to the app's own settings and state, for apps that
    /// macOS has no "last opened" date for.
    func latestActivity(of id: String) -> Date? {
        ["Containers/\(id)", "Preferences/\(id).plist", "Saved Application State/\(id).savedState", "HTTPStorages/\(id)"]
            .compactMap { try? library.appending(path: $0).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            .max()
    }

    /// Finds data that belongs to an app. Only exact identifier matches count as
    /// certain; name matches, shared containers, and data another installed copy
    /// still uses are returned for the user to decide.
    public func leftovers(of app: InstalledApp, installed: [InstalledApp]) async -> LeftoverSearch {
        guard !app.bundleID.lowercased().hasPrefix("com.apple.") else { return .init(items: [], skipped: .appleApp) }
        guard InstalledApp.isIdentifier(app.bundleID) else {
            return .init(items: [], skipped: .noIdentifier)
        }
        let items: [Leftover] = places(of: app, installed: installed).compactMap { path, reason in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            let size = FileSize.allocated(at: URL(filePath: path))
            return Leftover(path: path, size: size, reason: reason, caution: app.caution(forDataOfSize: size))
        }
        return .init(items: items, skipped: nil)
    }

    /// Settings kept for one Mac only, named after the identifier and the Mac's own number.
    private func settingsOfThisMac(_ id: String) -> [String] {
        let folder = "Preferences/ByHost/"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: library.appending(path: folder).path)) ?? []
        return names.filter { name in
            guard let match = name.wholeMatch(of: /(.+?)(\.ShipIt)?\.[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\.plist/) else { return false }
            return match.1.lowercased() == id.lowercased()
        }.sorted().map { folder + $0 }
    }

    /// Names that several apps share, or that hold the data of all apps of one maker.
    private static let sharedNames: Set<String> = [
        "electron", "nwjs", "google", "microsoft", "adobe", "apple", "jetbrains", "mozilla", "caches", "crashreporter",
    ]

    /// Whether a name can be one folder of its own.
    private static func isOwnFolder(_ name: String) -> Bool {
        name.count >= 3 && !name.contains("/") && !name.hasPrefix(".") && !sharedNames.contains(name.lowercased())
    }

    /// Whether the app can still be opened from another place once this one is gone: the listed app is only a link, or there is
    /// a copy on another disk. One in the Trash does not count, nor one on a disk image, which cannot be written to.
    private func staysElsewhere(_ app: InstalledApp) -> Bool {
        let own = PathGuard.place(of: app.url.path)
        return ([app.url] + knownPlaces(app.bundleID)).contains { url in
            guard let path = PathGuard.canonical(url.path), path != own else { return false }
            // Updaters keep downloaded versions in the library, and Homebrew keeps old ones in its own folder.
            guard Set(path.pathParts).isDisjoint(with: [".Trash", ".Trashes", "Library", "Caskroom"]) else { return false }
            return (try? URL(filePath: path).resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly != true
        }
    }

    /// Where data of the app can be, and why each place is taken to be its own. Not all of them exist.
    func places(of app: InstalledApp, installed: [InstalledApp]) -> [(path: String, reason: Leftover.Reason)] {
        let id = app.bundleID
        let others = installed.filter { $0.id != app.id }
        let hasCopy = others.contains { $0.bundleID.lowercased() == id.lowercased() } || staysElsewhere(app)

        let exact = [
            "Containers/\(id)", "Caches/\(id)", "HTTPStorages/\(id)", "HTTPStorages/\(id).binarycookies",
            "WebKit/\(id)", "Preferences/\(id).plist", "Saved Application State/\(id).savedState",
            "Application Scripts/\(id)", "Application Support/\(id)", "Logs/\(id)", "LaunchAgents/\(id).plist",
            // Electron apps update themselves with a helper that keeps the last download here.
            "Caches/\(id).ShipIt", "HTTPStorages/\(id).ShipIt",
        ] + settingsOfThisMac(id)
        // The beta of an Electron app often uses the same folder as the stable version.
        let sharesUpdates = hasCopy || others.contains { $0.updateFolder != nil && $0.updateFolder?.lowercased() == app.updateFolder?.lowercased() }
        let updates = app.updateFolder.map { name in CacheRules.InstalledUpdates.folders.map { String($0.dropFirst("Library/".count)) + "/" + name } } ?? []
        // Background jobs that start a program inside the app or belong to it alone, whatever their name.
        let jobs = ((try? FileManager.default.contentsOfDirectory(
            at: library.appending(path: "LaunchAgents"), includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "plist" }
            .compactMap { StartupManager.read($0, scope: .user, overrides: [:]) }
        // Whatever it is called, a job that starts a program inside another app is needed by that one.
        let foreign = jobs.filter { job in others.contains { job.program.hasPrefix($0.url.path + "/") } }
        let agents = jobs.filter { job in
            job.program.hasPrefix(app.url.path + "/") || !hasCopy && job.ownerIDs == [id] && !foreign.contains(job)
        }.map { "LaunchAgents/" + $0.file.lastPathComponent }
        var possible: [(String, Leftover.Reason)] = []
        let named = ["Application Support", "Caches", "Logs"]
        for (name, reason) in [(app.name, Leftover.Reason.name), (app.innerName ?? "", .innerName)] where Self.isOwnFolder(name) {
            if others.contains(where: { [$0.name.lowercased(), $0.innerName?.lowercased()].contains(name.lowercased()) }) { continue }
            possible += named.map { ("\($0)/\(name)", reason) }
        }
        var known = OpenApps.appFolders.filter { $0.value == id }.map(\.key).sorted()
        if let folder = app.dataFolder, Self.isOwnFolder(folder) { known += ["JetBrains/" + folder, "Google/" + folder] }
        possible += known.flatMap { folder in named.map { ("\($0)/\(folder)", hasCopy ? .otherCopy : .knownFolder) } }
        for folder in ["Group Containers", "Containers", "Application Scripts"] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: library.path + "/" + folder)) ?? []
            possible += names.filter { name in
                let isShared = name.hasSuffix("." + id)
                let isExtension = name.hasPrefix(id + ".")
                    && !others.contains { name == $0.bundleID || name.hasPrefix($0.bundleID + ".") }
                return isShared || isExtension
            }.map { ("\(folder)/\($0)", .relatedIdentifier) }
        }
        var seen = Set(foreign.map { "launchagents/" + $0.file.lastPathComponent.lowercased() })
        let candidates = agents.map { ($0, Leftover.Reason.backgroundJob) } + exact.map { ($0, hasCopy ? .otherCopy : .identifier) }
            + updates.map { ($0, sharesUpdates ? .otherCopy : .updates) } + possible
        return candidates.filter { seen.insert($0.0.lowercased()).inserted }.map { (library.appending(path: $0.0).path, $0.1) }
    }
}
