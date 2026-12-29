// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Asks Git which folders hold files that belong to a repository. Only reads.
struct TrackedFiles: Sendable {
    /// Nil without the developer tools. `/usr/bin/git` would then ask to install them.
    private let git: URL?

    init(git: URL?) { self.git = git }
    init() { git = Self.program }

    private static var program: URL? {
        // The link exists only after a choice was made; until then macOS uses one of the other two.
        let chosen = try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")
        let tools = [chosen, "/Applications/Xcode.app/Contents/Developer", "/Library/Developer/CommandLineTools"].compactMap(\.self)
        return (["/opt/homebrew/bin/git", "/usr/local/bin/git"] + tools.map { $0 + "/usr/bin/git" })
            .first(where: FileManager.default.isExecutableFile).map { URL(filePath: $0) }
    }

    /// The folders in which Git tracks nothing. Leaves a folder out when Git cannot tell.
    func untracked(_ folders: [String]) async -> Set<String> {
        var free = Set<String>(), repositories: [String: [String]] = [:]
        for folder in folders {
            if let repository = Self.repository(around: folder) { repositories[repository, default: []].append(folder) } else { free.insert(folder) }
        }
        guard let git else { return free }
        await withTaskGroup(of: [String].self) { group in
            for (repository, folders) in repositories {
                group.addTask { await Self.untracked(folders, in: repository, git) }
            }
            for await folders in group { free.formUnion(folders) }
        }
        return free
    }

    /// The nearest folder above with `.git` in it, which is a file in a linked copy of a repository.
    private static func repository(around folder: String) -> String? {
        folder.pathAndFolders.dropFirst().first { FileStamp(path: $0 + "/.git").exists }
    }

    private static func untracked(_ folders: [String], in repository: String, _ git: URL) async -> [String] {
        // The names are taken as they are, not as patterns. The index can hold another case than the disk.
        // Cut by bytes, as in `pathAndFolders`.
        let names = folders.map { String(decoding: $0.utf8.dropFirst(repository.utf8.count + 1), as: UTF8.self) }
        // Git finds accents only in the form and case of the index, so then it lists everything and `key` compares.
        let isPlain = names.allSatisfy { $0.utf8.allSatisfy { $0 < 0x80 } }
        let arguments = [
            "-c", "core.fsmonitor=false", "--git-dir=\(repository)/.git", "--work-tree=\(repository)", "-C", repository,
            "ls-files", "-z", "--",
        ] + (isPlain ? names.map { ":(top,literal,icase)" + $0 } : [])
        guard let answer = try? await CommandRunner.run(git, arguments, environment: ["GIT_OPTIONAL_LOCKS": "0"]) else { return [] }
        let tracked = answer.split(separator: 0).map { key(String(decoding: $0, as: UTF8.self)) }
        return zip(folders, names).filter { _, name in
            let name = key(name)
            return !tracked.contains { $0 == name || $0.utf8.starts(with: (name + "/").utf8) }
        }.map(\.0)
    }

    private static func key(_ path: String) -> String { path.precomposedStringWithCanonicalMapping.lowercased() }
}
