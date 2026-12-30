// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation
import os

/// Which folders the user's running programs and startup items need. Only reads.
struct FolderUse: Sendable {
    enum Failure: LocalizedError {
        case unreadable(String)
        var errorDescription: String? {
            switch self {
            case let .unreadable(what):
                String(localized: "Build folders are left out, because Roly cannot tell which ones are in use. It could not read \(what).")
            }
        }
    }

    /// All in the form of `key`.
    private var opened: [String] = []
    private var workFolders: [String] = []
    private var commands: [String] = []
    private var agents: [String] = []

    /// A program is one line of arguments, as is a startup item.
    init(opened: [String] = [], workFolders: [String] = [], commands: [String] = [], agents: [String] = []) {
        self.opened = opened.map(Self.key)
        self.workFolders = workFolders.map(Self.key)
        self.commands = commands.map(Self.key)
        self.agents = agents.map(Self.key)
    }

    /// A program has a file open in the folder, runs from it, works in it, or was started with its path.
    func isUsed(_ folder: String) -> Bool {
        let folder = Self.key(folder)
        return opened.contains { Self.isAt($0, folder) } || works(in: folder)
    }

    /// A program was started in the folder or with its path, such as a server or a build.
    func isWorkedOn(_ folder: String) -> Bool { works(in: Self.key(folder)) }

    /// A startup item names the folder or something in it.
    func isStartedAtLogin(_ folder: String) -> Bool {
        let folder = Self.key(folder)
        return agents.contains { Self.names($0, folder) }
    }

    private func works(in folder: String) -> Bool {
        workFolders.contains { Self.isAt($0, folder) } || commands.contains { Self.names($0, folder) }
    }

    /// The disk ignores case, and a program can write the same letter in another form.
    private static func key(_ text: String) -> String { text.precomposedStringWithCanonicalMapping.lowercased() }

    /// By bytes, as in `pathAndFolders`.
    private static func isAt(_ path: String, _ folder: String) -> Bool { path == folder || path.utf8.starts(with: (folder + "/").utf8) }

    /// True when `text` holds the path as a whole: `/a/web` is not in `/a/website`.
    private static func names(_ text: String, _ folder: String) -> Bool {
        var rest = text[...]
        while let found = rest.range(of: folder, options: .literal) {
            guard let next = text[found.upperBound...].first, next.isLetter || next.isNumber || "._-".contains(next) else { return true }
            rest = text[found.upperBound...]
        }
        return false
    }
}

extension FolderUse {
    /// What runs now and what starts at login, as far as it is about `folders`. Fails when a program or an item cannot be read,
    /// because nothing is known to be unused then.
    static func current(in folders: [String], home: String) throws -> FolderUse {
        let folders = folders.map(key)
        let waiting = OSAllocatedUnfairLock(initialState: ownProcesses()[...])
        let found = OSAllocatedUnfairLock(initialState: Result<FolderUse, any Error>.success(FolderUse()))
        // The kernel is asked about every piece of memory of every program. Two at once take little more than half the time.
        // With more they mostly wait for each other.
        DispatchQueue.concurrentPerform(iterations: 2) { _ in
            while let process = waiting.withLock({ $0.popFirst() }) {
                let part = Result { try current(of: process, in: folders) }
                found.withLock { found in found = found.flatMap { use in part.map(use.adding) } }
                if case .failure = part { waiting.withLock { $0 = [] } }
            }
        }
        var use = try found.withLock { $0 }.get()
        use.agents = try startupItems(in: home + "/Library/LaunchAgents", home: home).map(key)
        return use
    }

    /// `folders` in the form of `key`.
    private static func current(of process: pid_t, in folders: [String]) throws -> FolderUse {
        func isAsked(_ path: String) -> Bool { folders.contains { isAt(path, $0) } }
        var use = FolderUse()
        if let folder = try workFolder(of: process).map(key), isAsked(folder) { use.workFolders = [folder] }
        use.opened = openPaths(of: process).map(key).filter(isAsked)
        let command = key((ProcessDetails.arguments(of: process) ?? []).joined(separator: " "))
        if folders.contains(where: { names(command, $0) }) { use.commands = [command] }
        return use
    }

    private func adding(_ other: FolderUse) -> FolderUse {
        var all = self
        all.workFolders += other.workFolders
        all.opened += other.opened
        all.commands += other.commands
        return all
    }

    private static func ownProcesses() -> [pid_t] {
        var all = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size))
        return all.prefix(Int(max(count, 0))).filter { $0 > 0 && $0 != getpid() && isOwnAndRuns($0) }
    }

    private static func isOwnAndRuns(_ process: pid_t) -> Bool {
        var info = proc_bsdinfo()
        guard proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return false }
        return info.pbi_uid == getuid() && info.pbi_status != UInt32(SZOMB)
    }

    /// Nil when the program has ended.
    private static func workFolder(of process: pid_t) throws -> String? {
        var isGone = false
        // One that is about to end or has just started gives no answer for a moment.
        for _ in 0..<10 {
            var info = proc_vnodepathinfo()
            if proc_pidinfo(process, PROC_PIDVNODEPATHINFO, 0, &info, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 {
                return path(&info.pvi_cdir)
            }
            isGone = errno == ENOENT
            guard isOwnAndRuns(process) else { return nil }
            usleep(20_000)
        }
        // Its folder was on a disk that is no longer connected, so it is none that is asked about.
        if isGone { return nil }
        throw Failure.unreadable(String(localized: "process \(String(process))"))
    }

    /// Open files, the program itself, and the libraries it has loaded.
    private static func openPaths(of process: pid_t) -> [String] {
        var paths: [String] = []
        let size = MemoryLayout<proc_fdinfo>.stride
        let space = Int(proc_pidinfo(process, PROC_PIDLISTFDS, 0, nil, 0)) / size + 16
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: space)
        let count = Int(proc_pidinfo(process, PROC_PIDLISTFDS, 0, &files, Int32(space * size))) / size
        for file in files.prefix(max(count, 0)) where file.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfowithpath()
            if proc_pidfdinfo(process, file.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 {
                paths.append(path(&info.pvip))
            }
        }
        var address: UInt64 = 0
        var region = proc_regionwithpathinfo()
        while proc_pidinfo(process, PROC_PIDREGIONPATHINFO, address, &region, Int32(MemoryLayout<proc_regionwithpathinfo>.size)) > 0 {
            let path = path(&region.prp_vip)
            if !path.isEmpty, path != paths.last { paths.append(path) }
            let next = region.prp_prinfo.pri_address + region.prp_prinfo.pri_size
            guard next > address else { break }
            address = next
        }
        return paths
    }

    private static func path(_ info: inout vnode_info_path) -> String {
        withUnsafeBytes(of: &info.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// The program, its arguments, and the folders it is given, one line for each item. macOS cannot start an item that is not a
    /// property list, so that one is left out.
    static func startupItems(in folder: String, home: String) throws -> [String] {
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: folder) } catch CocoaError.fileReadNoSuchFile { return [] }
        return try names.filter { $0.hasSuffix(".plist") }.compactMap { name in
            let file = URL(filePath: folder + "/" + name)
            // A link to a file that is gone starts nothing.
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            guard let data = try? Data(contentsOf: file) else { throw Failure.unreadable(name) }
            guard let item = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
            let variables = (item["EnvironmentVariables"] as? [String: Any] ?? [:]).values.compactMap { $0 as? String }
            let words = [item["Program"], item["WorkingDirectory"]].compactMap { $0 as? String }
                + (item["ProgramArguments"] as? [Any] ?? []).compactMap { $0 as? String }
                + variables.flatMap { $0.split(separator: ":").map(String.init) }
            return words.flatMap { word -> [String] in
                let word = word.hasPrefix("~/") ? home + word.dropFirst() : word
                // The item may reach the folder through a link.
                let real = word.hasPrefix("/") ? PathGuard.canonical(word) : nil
                return [word] + (real == nil || real == word ? [] : [real!])
            }.joined(separator: "\n")
        }
    }
}
