// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension CleanScanner {
    /// Whether an AI coding tool has kept anything here, of any age. Without one there is nothing to choose an age for.
    public var hasAISessions: Bool {
        [".claude/projects", ".cursor/projects", ".codex/sessions", ".codex/archived_sessions"].contains {
            (try? FileManager.default.contentsOfDirectory(atPath: home + "/" + $0))?.contains { !$0.hasPrefix(".") } ?? false
        }
    }

    /// Conversation files from AI coding tools that were not touched recently,
    /// one row per project. Only session files match, so settings and memory are left alone.
    public func aiSessions(olderThan days: Int = 60, now: Date = .now) async -> [CleanItem] {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        func oldSessions(_ folder: String) -> [URL] {
            // `<chat>.jsonl` has the files of its helpers in `<chat>`, and Cursor keeps both in one more `<chat>`.
            var inUse = Set<String>()
            let old = files(in: URL(filePath: home).appending(path: folder), depth: 8) { file in
                guard file.lastPathComponent.hasSuffix(".jsonl") || file.lastPathComponent.hasSuffix(".jsonl.zst"),
                      let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                else { return false }
                if date >= limit {
                    let chat = file.deletingPathExtension(), parent = chat.deletingLastPathComponent()
                    inUse.insert(parent.lastPathComponent == chat.lastPathComponent ? parent.path : chat.path)
                }
                return date < limit
            }
            return inUse.isEmpty ? old : old.filter { !$0.path.pathAndFolders.contains(where: inUse.contains) }
        }
        let codex = oldSessions(".codex/sessions"), archived = oldSessions(".codex/archived_sessions")
        // Only asked for when a file cannot tell its project itself.
        let known = (codex + archived).contains { $0.pathExtension == "zst" } ? await codexProjects() : [:]
        return projectRows(oldSessions(".claude/projects"), title: "Claude Code", root: "/.claude/projects/")
            // Cursor keeps other data of the project beside its transcripts.
            + projectRows(oldSessions(".cursor/projects").filter { $0.path.contains("/agent-transcripts/") }, title: "Cursor", root: "/.cursor/projects/")
            + codexRows(codex, known, tool: "Codex", folder: ".codex/sessions")
            + codexRows(archived, known, tool: String(localized: "Codex (archived)"), folder: ".codex/archived_sessions")
    }

    /// The project folder of each session, from Codex's own list. Codex compresses old sessions, and those cannot be read here.
    private func codexProjects() async -> [String: String] {
        let folder = home + "/.codex"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        // A new version of Codex starts a new file with the next number.
        let newest = names.compactMap { name in name.wholeMatch(of: /state_(\d+)\.sqlite/).flatMap { Int($0.1) } }.max()
        guard let newest else { return [:] }
        // Codex may have the file open. As "immutable" it is read without a lock or any file beside it.
        let file = URL(filePath: folder + "/state_\(newest).sqlite").absoluteString + "?immutable=1"
        guard let output = try? await SystemUpkeep.runSQL(["-readonly", file, "SELECT json_group_object(id, cwd) FROM threads WHERE cwd <> '';"])
        else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: output)) ?? [:]
    }

    /// A session file is named after its start and its ID: `rollout-2026-07-19T17-56-09-<ID>.jsonl.zst`.
    private static func codexID(of session: URL) -> String {
        String(session.lastPathComponent.prefix { $0 != "." }.suffix(36))
    }

    /// Claude Code and Cursor keep one folder for each project.
    private func projectRows(_ files: [URL], title: String, root: String) -> [CleanItem] {
        func projectFolder(_ file: URL) -> String {
            guard let end = file.path.range(of: root)?.upperBound else { return file.path }
            return String(file.path[..<end] + file.path[end...].prefix { $0 != "/" })
        }
        return Dictionary(grouping: files, by: projectFolder).map { folder, files in
            let project = files.lazy.compactMap(Self.workingFolder).first.map(Self.short)
            return sessions(files, title: title, project: project ?? (folder as NSString).lastPathComponent, location: folder)
        }
    }

    /// Codex sorts by date, so the project comes from the files themselves.
    private func codexRows(_ files: [URL], _ known: [String: String], tool: String, folder: String) -> [CleanItem] {
        Dictionary(grouping: files) { Self.workingFolder(of: $0) ?? known[Self.codexID(of: $0)] }.map { project, files in
            let files = files.sorted { $0.path < $1.path }
            // The folder is shared, so a row with a known project is placed at its first file.
            return sessions(files, title: tool, project: project.map(Self.short) ?? String(localized: "unknown project"),
                            location: project == nil ? home + "/" + folder : files[0].path)
        }
    }

    private func sessions(_ files: [URL], title: String, project: String, location: String) -> CleanItem {
        CleanItem(category: .aiSession, title: "\(title): \(project)", location: location, requests: files.map {
            .init(path: $0.path, size: FileSize.allocated(at: $0), purpose: .userFile)
        })
    }

    private static func short(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    /// The folder a session was started in, which both tools write near the
    /// start of the file. Nil for compressed files.
    static func workingFolder(of session: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: session) else { return nil }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 65_536)).flatMap(workingFolder(in:))
    }

    /// Looks at the bytes: a regular expression takes a hundred times as long, and there can be thousands of sessions.
    static func workingFolder(in start: Data) -> String? {
        let key = Data(#""cwd":"#.utf8), quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\")
        var rest = start[...]
        while let found = rest.range(of: key) {
            rest = rest[found.upperBound...]
            let value = rest.drop { [0x20, 0x09, 0x0A, 0x0D].contains($0) }
            guard value.first == quote else { continue }
            var end = value.startIndex + 1
            while end < value.endIndex, value[end] != quote { end += value[end] == backslash ? 2 : 1 }
            guard end < value.endIndex else { return nil }
            if let folder = try? JSONDecoder().decode(String.self, from: Data(value[...end])), !folder.isEmpty { return folder }
        }
        return nil
    }
}
