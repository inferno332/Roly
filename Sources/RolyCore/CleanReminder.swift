// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Decides when it is worth telling the user that there is something to clean. Only reads.
public struct CleanReminder: Sendable {
    static let interval: TimeInterval = 7 * 86_400

    private let finder: CacheFinder
    private let scanner: CleanScanner
    private let protected: ProtectedPaths
    /// Less than this is not worth an interruption.
    private let minimum: Int64

    public init() { self.init(finder: CacheFinder(), scanner: CleanScanner(), protected: ProtectedPaths()) }
    init(finder: CacheFinder, scanner: CleanScanner, protected: ProtectedPaths, minimum: Int64 = 1_000_000_000) {
        (self.finder, self.scanner, self.protected, self.minimum) = (finder, scanner, protected, minimum)
    }

    /// A week after the last look, which was a scan by the user or a reminder. A date in the future means the clock was wrong.
    public static func isDue(lastLook: Date?, now: Date = .now) -> Bool {
        guard let lastLook, lastLook <= now else { return true }
        return now.timeIntervalSince(lastLook) >= interval
    }

    /// What Clean Up would call safe to clean now. Nil when that is too little to mention.
    public func size(whileOpen apps: OpenApps) async -> Int64? {
        let rows = scanner.caches(from: await finder.search().entries).usable(listed: [], kept: [], protected: protected.load())
        let ready = rows.rebuildable(whileOpen: apps).ready
        return ready >= minimum ? ready : nil
    }
}
