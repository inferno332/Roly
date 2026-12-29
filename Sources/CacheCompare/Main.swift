// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

/// Runs Roly's searches and Mole's on this Mac and prints what only one of them found. Moves nothing.
/// With `builds` as argument, only the search for build folders.
@main
struct CacheCompare {
    static func main() async throws {
        try await compareBuilds()
        if !CommandLine.arguments.contains("builds") { try await compareCaches() }
    }

    private static func compareBuilds() async throws {
        let (roly, rolyTime) = try await timed { try await BuildFolderFinder().search() }
        print("Build folders\nRoly: \(summary(roly)) in \(rolyTime)")
        let mole = try MoleCLI.locate()
        let (found, moleTime) = try await timed { try await mole.purgePreview() }
        print("Mole: \(summary(found)) in \(moleTime)")
        let paths = (Set(roly.map(\.path)), Set(found.map(\.path)))
        list("Only Mole", found.filter { !paths.0.contains($0.path) })
        list("Only Roly", roly.filter { !paths.1.contains($0.path) })
        print("")
    }

    private static func list(_ title: String, _ entries: [PreviewEntry]) {
        print("\(title): \(summary(entries))")
        for entry in entries { print("  \(size(entry.size))\t\((entry.path as NSString).abbreviatingWithTildeInPath)") }
    }

    private static func compareCaches() async throws {
        let home = URL.homeDirectory.path
        let (roly, rolyTime) = await timed { await CacheFinder().search() }
        print("Roly: \(summary(roly.entries)) in \(rolyTime)")
        if FullDiskAccess().status() != .granted { print("  Without Full Disk Access, containers were left out.") }

        print("Mole is searching. This can take a minute.")
        let mole = try MoleCLI.locate(), version = try await mole.version()
        let (preview, moleTime) = try await timed { try await mole.cleanPreview() }
        // Roly never lists what is in the Trash.
        let found = preview.entries.filter { !$0.path.hasPrefix(home + "/.Trash/") }
        print("Mole \(version): \(summary(found)) in \(moleTime)")

        let (busy, idle) = found.reduce(into: ([PreviewEntry](), [PreviewEntry]())) { lists, entry in
            let isBusy = roly.inUse.contains { entry.path == $0 || entry.path.hasPrefix($0 + "/") }
            if isBusy { lists.0.append(entry) } else { lists.1.append(entry) }
        }
        report("Left out by Roly because a program uses it", busy, minimum: 100_000)

        let comparison = CacheComparison(roly.entries, idle)
        print("\nRoly covers \(comparison.coverage.formatted(.percent.precision(.fractionLength(1)))) of the rest of Mole's list by size.")
        report("Only Mole", comparison.onlySecond, minimum: 100_000)
        report("Only Roly", comparison.onlyFirst, minimum: 1_000_000)
        print("\nMole leaves out caches of open apps. Quit them for a closer comparison.")
    }

    private static func report(_ title: String, _ entries: [PreviewEntry], minimum: Int64) {
        let rows = CleanScanner().caches(from: entries), shown = rows.filter { $0.size >= minimum }
        print("\n\(title): \(summary(entries)), rows from \(size(minimum)):")
        for row in shown { print("  \(size(row.size))\t\(row.requests.count)\t\((row.location as NSString).abbreviatingWithTildeInPath)") }
        if shown.count < rows.count { print("  and \(rows.count - shown.count) smaller") }
    }

    private static func summary(_ entries: [PreviewEntry]) -> String {
        "\(entries.count) items, \(size(entries.reduce(0) { $0 + $1.size }))"
    }

    private static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    private static func timed<Value: Sendable>(_ work: @Sendable () async throws -> Value) async rethrows -> (Value, String) {
        let start = ContinuousClock.now
        let value = try await work()
        return (value, (ContinuousClock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))
    }
}
