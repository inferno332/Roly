// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public struct StartupManager: Sendable {
    typealias Launchctl = @Sendable ([String]) async throws -> Data
    private let folders: [(URL, StartupItem.Scope)]
    private let launchctl: Launchctl
    private let appURL: @Sendable (String) -> URL?
    private var userDomain: String { "gui/\(getuid())" }

    public init() {
        self.init(folders: [
            (.libraryDirectory.appending(path: "LaunchAgents"), .user),
            (URL(filePath: "/Library/LaunchAgents"), .shared),
            (URL(filePath: "/Library/LaunchDaemons"), .system),
        ])
    }

    init(
        folders: [(URL, StartupItem.Scope)],
        launchctl: @escaping Launchctl = { try await CommandRunner.run(URL(filePath: "/bin/launchctl"), $0) },
        appURL: @escaping @Sendable (String) -> URL? = AppLookup.url
    ) {
        self.appURL = appURL
        self.folders = folders
        self.launchctl = launchctl
    }

    private func domain(of scope: StartupItem.Scope) -> String { scope == .system ? "system" : userDomain }

    public func items() async -> [StartupItem] {
        async let user = overrides(in: userDomain)
        async let system = overrides(in: "system")
        let (userOverrides, systemOverrides) = await (user, system)
        return folders.flatMap { folder, scope -> [StartupItem] in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension == "plist" }.compactMap { file in
                Self.read(file, scope: scope, overrides: scope == .system ? systemOverrides : userOverrides)
            }
        }
        .map { item in
            var item = item
            if item.appURL == nil { item.owner = item.possibleOwnerIDs.lazy.compactMap(appURL).first }
            return item
        }
        .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    /// Asks launchd about each item at once. Run it after `items()`, because
    /// every job costs a process.
    public func runtimes(of items: [StartupItem]) async -> [StartupItem.ID: StartupRuntime] {
        await withTaskGroup(of: (StartupItem.ID, StartupRuntime).self) { group in
            for item in items {
                group.addTask { (item.id, await runtime(of: item.label, in: domain(of: item.scope))) }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    /// launchd lists a job inside an app only while the user lets it run.
    public func runtimes(of items: [EmbeddedItem]) async -> [EmbeddedItem.ID: StartupRuntime] {
        await withTaskGroup(of: (EmbeddedItem.ID, StartupRuntime).self) { group in
            for item in items {
                group.addTask { (item.id, await runtime(of: item.label, in: item.kind == .daemon ? "system" : userDomain)) }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    private func runtime(of label: String, in domain: String) async -> StartupRuntime {
        let output = try? await launchctl(["print", "\(domain)/\(label)"])
        return output.map { StartupRuntime.parse("\n" + String(decoding: $0, as: UTF8.self)) } ?? .notLoaded
    }

    private func overrides(in domain: String) async -> [String: Bool] {
        let output = try? await launchctl(["print-disabled", domain])
        return Self.parseDisabled(String(decoding: output ?? Data(), as: UTF8.self))
    }

    public func setEnabled(_ enabled: Bool, for item: StartupItem) async throws {
        guard item.canToggle else { return }
        let service = "\(userDomain)/\(item.label)"
        _ = try await launchctl([enabled ? "enable" : "disable", service])
        // Loading fails harmlessly when the job is already in the wanted state.
        if enabled {
            _ = try? await launchctl(["bootstrap", userDomain, item.file.path])
        } else {
            _ = try? await launchctl(["bootout", service])
        }
    }

    /// Reads the launch file again, because an update or a new install may have brought the program back.
    public func isStillBroken(_ item: StartupItem) -> Bool {
        Self.read(item.file, scope: item.scope, overrides: [:])?.isRemovable == true
    }

    /// Stops a job whose file is about to be removed. Unlike turning it off,
    /// this leaves no record that would block the app after a new install.
    /// False when the job was not running.
    private func unload(_ item: StartupItem) async -> Bool {
        guard item.canToggle else { return false }
        return (try? await launchctl(["bootout", "\(userDomain)/\(item.label)"])) != nil
    }

    /// The launch files among the items. Files picked by hand are never launch files that may move.
    static func launchFiles(in requests: [RemovalRequest]) -> Set<String> {
        Set(requests.filter { $0.purpose != .userFile && LibraryKind(path: $0.path) == .startupItem }.map(\.path))
    }

    /// Stops the jobs of the launch files among the items. launchd keeps a job running when only its file goes.
    /// Returns the jobs it stopped.
    public func unload(before requests: [RemovalRequest]) async -> [StartupItem] {
        let files = Self.launchFiles(in: requests)
        guard !files.isEmpty else { return [] }
        var stopped: [StartupItem] = []
        for item in await items() where files.contains(item.file.path) {
            if await unload(item) { stopped.append(item) }
        }
        return stopped
    }

    /// Starts the stopped jobs whose launch file did not move after all. launchd knows a job by its label only, so one that
    /// another file describes under the same label was stopped too, and starts again.
    public func reload(_ stopped: [StartupItem], except moved: [TrashedItem]) async {
        let gone = Set(moved.map(\.original.path))
        for item in stopped where !gone.contains(item.file.path) {
            _ = try? await launchctl(["bootstrap", userDomain, item.file.path])
        }
        let labels = Set(stopped.filter { gone.contains($0.file.path) }.map(\.label))
        guard !labels.isEmpty else { return }
        for item in await items() where labels.contains(item.label) && item.scope != .system && !gone.contains(item.file.path)
            && item.isEnabled && !item.isProgramMissing {
            _ = try? await launchctl(["bootstrap", userDomain, item.file.path])
        }
    }

    /// Starts the jobs of launch files that came back from the Trash, as the next login would.
    /// Jobs that are turned off or whose program is missing stay as they are.
    public func load(after restored: [TrashedItem]) async {
        let files = Set(restored.map(\.original.path).filter { LibraryKind(path: $0) == .startupItem })
        guard !files.isEmpty else { return }
        for item in await items() where files.contains(item.file.path) && item.canToggle && item.isEnabled && !item.isProgramMissing {
            _ = try? await launchctl(["bootstrap", userDomain, item.file.path])
        }
    }

    /// Label to whether launchctl has it disabled. An `enable` record also
    /// shows up here, and it wins over a `Disabled` key in the file.
    static func parseDisabled(_ text: String) -> [String: Bool] {
        var states: [String: Bool] = [:]
        for line in text.split(separator: "\n") {
            guard let match = line.firstMatch(of: /"([^"]+)" => (disabled|true|enabled|false)/) else { continue }
            states[String(match.1)] = match.2 == "disabled" || match.2 == "true"
        }
        return states
    }

    static func read(_ file: URL, scope: StartupItem.Scope, overrides: [String: Bool]) -> StartupItem? {
        guard let data = try? Data(contentsOf: file),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let label = plist["Label"] as? String else { return nil }
        let program = plist["Program"] as? String
            ?? (plist["ProgramArguments"] as? [String])?.first ?? plist["BundleProgram"] as? String ?? ""
        let isProgramAbsent = program.hasPrefix("/") && isAbsent(program)
        let script = isProgramAbsent ? nil : absentScript(program: program, arguments: plist["ProgramArguments"] as? [String] ?? [])
        let isAbsent = isProgramAbsent || script != nil
        let isOffline = isAbsent && isOnDisconnectedDisk(script ?? program)
        return StartupItem(
            label: label, file: file, program: program, scope: scope,
            isEnabled: overrides[label].map { !$0 } ?? (plist["Disabled"] as? Bool != true),
            isProgramMissing: isAbsent && !isOffline, isOnDisconnectedDisk: isOffline, missingScript: script,
            behavior: LaunchBehavior(plist),
            ownerIDs: plist["AssociatedBundleIdentifiers"] as? [String] ?? (plist["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? [])
    }

    /// The script of a job such as `/bin/bash /path/backup.sh`, when that file is gone. The shell itself is always
    /// there, so launchd starts it and it fails each time. Only a full path right after the program counts:
    /// anything else may be an option, a command, or relative to a folder.
    static func absentScript(program: String, arguments: [String]) -> String? {
        let name = (program as NSString).lastPathComponent.lowercased()
        guard arguments.count > 1, arguments[1].hasPrefix("/") else { return nil }
        let script = arguments[1]
        if name.wholeMatch(of: /(node|bun|deno)[0-9.]*/) != nil {
            // These also find `server.js` when asked for `server`.
            guard ["js", "mjs", "cjs", "ts"].contains((script as NSString).pathExtension.lowercased()) else { return nil }
        } else if name.wholeMatch(of: /(python|ruby|perl|bash|zsh|sh|osascript)[0-9.]*/) == nil {
            return nil
        }
        return isAbsent(script) ? script : nil
    }

    /// A file that macOS does not let Roly see is not missing.
    private static func isAbsent(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }

    /// A path under /Volumes whose drive is not mounted.
    static func isOnDisconnectedDisk(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard parts.count > 1, parts[0] == "Volumes" else { return false }
        return !FileManager.default.fileExists(atPath: "/Volumes/\(parts[1])")
    }
}
