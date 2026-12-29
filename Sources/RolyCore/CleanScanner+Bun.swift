// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension CleanScanner {
    /// Bun's package cache as one folder. Mole would list and measure each package in it,
    /// which takes 20 seconds for 660 packages, unless it finds the `bun` program.
    /// Like Mole, leaves the cache out while Bun runs, or when that cannot be told.
    public func bunCache(isBunRunning: @Sendable () async throws -> Bool = Self.isBunRunning) async -> CleanItem? {
        let cache = URL(filePath: home).appending(path: ".bun/install/cache")
        // A link could lead to a folder that others use as well.
        guard (try? cache.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
              !isBunOnMoleWhitelist, (try? await isBunRunning()) == false else { return nil }
        let size = FileSize.allocated(at: cache)
        guard size > 0 else { return nil }
        let location = cache.deletingLastPathComponent().path
        return CleanItem(
            category: .developer, title: title(location), location: location,
            requests: [.init(path: cache.path, size: size, purpose: .cache)])
    }

    public static func isBunRunning() async throws -> Bool {
        try await ProcessList.current().contains { ($0.path as NSString).lastPathComponent == "bun" }
    }

    /// The user's own list of what Mole must leave alone. Any line about Bun counts, whatever its pattern covers.
    private var isBunOnMoleWhitelist: Bool {
        let list = try? String(contentsOf: URL(filePath: home).appending(path: ".config/mole/whitelist"), encoding: .utf8)
        return list?.split(whereSeparator: \.isNewline).contains { !$0.hasPrefix("#") && $0.contains("/.bun") } ?? false
    }
}
