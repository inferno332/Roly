// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Folders and files the user never wants moved.
public struct ProtectedPaths: Sendable {
    private let store: JSONStore<[String]>
    private let home: String
    public init() { self.init(store: .init(name: "protected.json")) }
    init(store: JSONStore<[String]>, home: String = URL.homeDirectory.path) { (self.store, self.home) = (store, home) }

    public func load() -> [String] { (store.load() ?? []).map { $0.followingHome(home) } }
    public func save(_ paths: [String]) throws { try store.save(Array(Set(paths)).sorted()) }

    public static func byName(_ paths: [String]) -> [String] {
        paths.sorted { a, b in
            let order = (a as NSString).lastPathComponent.localizedStandardCompare((b as NSString).lastPathComponent)
            return order == .orderedSame ? a < b : order == .orderedAscending
        }
    }

    /// A folder may be reached through a link, so this keeps both spellings.
    static func withTargets(_ paths: [String]) -> [String] { paths + paths.compactMap(PathGuard.canonical) }

    /// True when moving `path` would touch a protected item: the item itself,
    /// something inside it, or a folder that contains it.
    public static func blocks(_ path: String, _ protected: [String]) -> Bool {
        func key(_ text: String) -> String { text.precomposedStringWithCanonicalMapping.lowercased() }
        // By bytes, as in `pathAndFolders`.
        func isInside(_ path: String, _ folder: String) -> Bool { path.utf8.starts(with: (folder + "/").utf8) }
        let path = key(path)
        return protected.map(key).contains { $0 == path || isInside(path, $0) || isInside($0, path) }
    }
}
