// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public struct RemovalRequest: Sendable {
    public let path: String
    public let size: Int64
    public let purpose: PathGuard.Purpose
    /// Set when the path comes from a scan: the item must still match it.
    let stamp: FileStamp?
    let kept: [KeptCopy]

    public init(path: String, size: Int64, purpose: PathGuard.Purpose, stamp: FileStamp? = nil, kept: [KeptCopy] = []) {
        self.path = path
        self.size = size
        self.purpose = purpose
        self.stamp = stamp
        self.kept = kept
    }
}

public struct TrashedItem: Codable, Equatable, Sendable, Identifiable {
    public let original: URL
    public let trashed: URL
    public let size: Int64
    /// What was moved. Nil in a history from before this was kept.
    var identity: Identity?
    public var id: URL { trashed }

    /// Tells a file from a later one that got its name in the Trash, for example from Finder.
    struct Identity: Codable, Equatable, Sendable {
        let number: UInt64, created: Int

        init?(path: String) {
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            (number, created) = (info.st_ino, info.st_birthtimespec.tv_sec)
        }

        /// One of them is enough: a copy of the disk gives new numbers, and an edited file can get one as well.
        func isSame(as other: Identity) -> Bool { number == other.number || created == other.created }
    }

    /// False once the Trash was emptied, also when another file has the name now. A location that may not be read
    /// counts as present, because it cannot be known.
    public var isInTrash: Bool {
        var info = stat()
        guard lstat(trashed.path, &info) == 0 else { return errno != ENOENT }
        guard let identity, let now = Identity(path: trashed.path) else { return true }
        return identity.isSame(as: now)
    }
    /// Its Trash is on a drive that is not connected, so the file may still be there.
    public var isOnDisconnectedDisk: Bool { StartupManager.isOnDisconnectedDisk(trashed.path) }
    /// False only when the file is known to be gone.
    public var canComeBack: Bool { isInTrash || isOnDisconnectedDisk }
}

public struct RemovalResult: Equatable, Sendable {
    public var moved: [TrashedItem] = []
    public var failures: [RemovalFailure] = []
    public init(failures: [RemovalFailure] = []) { self.failures = failures }
    public var movedSize: Int64 { moved.reduce(0) { $0 + $1.size } }
    /// Whether some of it is back in its old place, so "moved to the Trash" is no longer true.
    public func isUndone(by restored: Set<String>) -> Bool { moved.contains { restored.contains($0.original.path) } }
}

enum RestoreError: LocalizedError {
    case diskNotConnected
    var errorDescription: String? { String(localized: "Its drive is not connected. Connect it and try again.") }
}

/// Moves files to the Trash and puts them back. Nothing here deletes a file.
public struct Trasher: Sendable {
    private let pathGuard: PathGuard
    private let protected: [String]

    public init() { self.init(pathGuard: PathGuard(), protected: ProtectedPaths().load()) }
    init(pathGuard: PathGuard, protected: [String] = []) {
        self.pathGuard = pathGuard
        self.protected = ProtectedPaths.withTargets(protected)
    }

    /// `onMove` runs right after each file, before the next one is touched.
    /// `openApp` names the open app that uses a file, asked right before it moves.
    public func move(
        _ requests: [RemovalRequest], onMove: @Sendable (TrashedItem) -> Void = { _ in },
        openApp: @Sendable (RemovalRequest) -> String? = { _ in nil }
    ) async -> RemovalResult {
        var result = RemovalResult()
        for request in requests {
            if Task.isCancelled { break }
            do {
                let url = try pathGuard.check(request.path, for: request.purpose, protected: protected)
                if let app = openApp(request) { throw PathRejection.inUse(app: app) }
                if let stamp = request.stamp, !stamp.matches(url.path) { throw PathRejection.changed }
                if !request.kept.allSatisfy(\.isUnchanged) { throw PathRejection.keptCopyChanged }
                var trashed: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                if let trashed = trashed as URL? {
                    let item = TrashedItem(original: url, trashed: trashed, size: request.size, identity: .init(path: trashed.path))
                    onMove(item)
                    result.moved.append(item)
                }
            } catch {
                result.failures.append(.init(path: request.path, error: error))
            }
        }
        return result
    }

    /// Never overwrites: an item whose old location is in use stays in the Trash.
    public func restore(_ items: [TrashedItem]) async -> (restored: [TrashedItem], failures: [RemovalFailure]) {
        var restored: [TrashedItem] = [], failures: [RemovalFailure] = []
        for item in items {
            do {
                guard !item.isOnDisconnectedDisk else { throw RestoreError.diskNotConnected }
                guard item.isInTrash else { throw PathRejection.missing }
                try FileManager.default.createDirectory(
                    at: item.original.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: item.trashed, to: item.original)
                restored.append(item)
            } catch {
                failures.append(.init(path: item.original.path, error: error))
            }
        }
        return (restored, failures)
    }
}
