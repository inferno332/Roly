// SPDX-License-Identifier: GPL-3.0-or-later

/// What one search found and another did not, by size. Used to check Roly's cache rules against Mole.
public struct CacheComparison: Sendable {
    /// With the size the other search does not account for.
    public let onlyFirst: [PreviewEntry]
    public let onlySecond: [PreviewEntry]
    /// The share of the second search's size that the first one covers, from 0 to 1.
    public let coverage: Double

    public init(_ first: [PreviewEntry], _ second: [PreviewEntry]) {
        onlyFirst = Self.missing(first, in: second)
        onlySecond = Self.missing(second, in: first)
        let total = second.reduce(0) { $0 + $1.size }
        coverage = total > 0 ? 1 - Double(onlySecond.reduce(0) { $0 + $1.size }) / Double(total) : 1
    }

    /// One search may list a folder and the other what is in it, so a part counts as found.
    private static func missing(_ entries: [PreviewEntry], in others: [PreviewEntry]) -> [PreviewEntry] {
        let listed = Set(others.map(\.path))
        var inside: [String: Int64] = [:]
        for other in others { for folder in other.path.pathAndFolders.dropFirst() { inside[folder, default: 0] += other.size } }
        return entries.compactMap { entry in
            guard !entry.path.pathAndFolders.contains(where: listed.contains) else { return nil }
            let rest = entry.size - inside[entry.path, default: 0]
            return rest > 0 ? PreviewEntry(section: entry.section, path: entry.path, size: rest) : nil
        }
        .sorted { $0.size > $1.size }
    }
}
