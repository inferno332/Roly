// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

private let day = 86_400.0

struct ScreenshotTests {
    private let sandbox: Sandbox
    private let scanner: CleanScanner
    init() throws {
        sandbox = try Sandbox()
        scanner = CleanScanner(home: sandbox.home.path)
    }

    @discardableResult
    private func capture(_ path: String, mark: String = "IsScreenCapture") throws -> URL {
        let file = try sandbox.file(path)
        let isTrue = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        _ = isTrue.withUnsafeBytes { setxattr(file.path, "com.apple.metadata:kMDItem" + mark, $0.baseAddress, $0.count, 0, 0) }
        return file
    }

    @Test func offersOnlyWhatMacOSMadeAndNobodyUsedForThreeMonths() async throws {
        try capture("Desktop/Ảnh màn hình 1.png")
        try capture("Desktop/Recording.mov", mark: "IsScreenRecording")
        try capture("Downloads/a.png")
        try capture("Pictures/Screenshots/b.png")
        try capture("Pictures/Shots/c.png")
        // Without the mark, sorted into a folder, somewhere else, or changed since.
        try sandbox.file("Desktop/Screenshot 2026-01-01 at 10.00.00.png")
        try capture("Desktop/Manual/d.png")
        try capture("Documents/e.png")
        let edited = try capture("Desktop/f.png")
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(50 * day)], ofItemAtPath: edited.path)

        let shots = sandbox.home.path + "/Pictures/Shots"
        #expect(await scanner.screenshots(savedIn: shots, now: .now.addingTimeInterval(80 * day)).isEmpty)
        let found = await scanner.screenshots(savedIn: shots, now: .now.addingTimeInterval(100 * day))
        #expect(Set(found.map(\.title)) == ["Ảnh màn hình 1.png", "Recording.mov", "a.png", "b.png", "c.png"])
        #expect(found.allSatisfy { $0.category == .screenshot && $0.requests[0].purpose == .userFile && $0.previewURL != nil })
        #expect(found.rebuildableSize == 0, "Never counted as safe")
    }

    @Test func looksOnceIntoAFolderAndOnlyWhereFilesMayMove() async throws {
        try capture("Desktop/a.png")
        try capture("Library/Mobile Documents/com~apple~CloudDocs/b.png")
        let outside = sandbox.root.appending(path: "disk"), later = Date.now.addingTimeInterval(100 * day)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: capture("c.png"), to: outside.appending(path: "c.png"))
        let link = sandbox.home.appending(path: "Shots"), chosen = sandbox.home.appending(path: "Chosen")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.home.appending(path: "Desktop"))
        try FileManager.default.createSymbolicLink(at: chosen, withDestinationURL: sandbox.home.appending(path: "Pictures/Shots"))
        try capture("Pictures/Shots/d.png")
        for folder in [link.path, sandbox.home.path + "/Library/Mobile Documents/com~apple~CloudDocs", outside.path, "/missing", nil] {
            #expect(await scanner.screenshots(savedIn: folder, now: later).map(\.title) == ["a.png"])
        }
        #expect(await scanner.screenshots(savedIn: chosen.path, now: later).map(\.title).sorted() == ["a.png", "d.png"])
    }
}

struct UnfinishedDownloadTests {
    private let sandbox: Sandbox
    private let scanner: CleanScanner
    init() throws {
        sandbox = try Sandbox()
        scanner = CleanScanner(home: sandbox.home.path)
    }

    @Test func saysWhichProgramLeftIt() async throws {
        let files = [
            "a.zip.crdownload": "Chrome, Edge or similar", "b.mkv.part": "Firefox or another app", "c.iso.opdownload": "Opera", "d.pdf.duckload": "DuckDuckGo",
            "e.dmg.fdmdownload": "Free Download Manager", "Film/f.mkv.!qB": "qBittorrent", "g.avi.!ut": "µTorrent",
        ]
        for name in files.keys { try sandbox.file("Downloads/" + name) }
        try sandbox.file("Downloads/Xcode.xip.download/Info.plist")
        try sandbox.file("Downloads/Xcode.xip.download/Xcode.xip", bytes: 200_000)
        // A folder with such a name, and ordinary files.
        for path in ["my.download/a.txt", "movie.part1.rar", "part", "done.zip"] { try sandbox.file("Downloads/" + path) }

        #expect(await scanner.unfinishedDownloads(now: .now.addingTimeInterval(6 * day)).isEmpty)
        let found = await scanner.unfinishedDownloads(now: .now.addingTimeInterval(8 * day))
        let expected = files.map { "Unfinished download (\($0.value)): \(($0.key as NSString).lastPathComponent)" }
        #expect(Set(found.map(\.title)) == Set(expected + ["Unfinished download (Safari): Xcode.xip.download"]))
        #expect(found.first?.title.contains("Safari") == true && found.first!.size >= 200_000, "Counts what is in the folder")
        #expect(found.allSatisfy { $0.category == .downloadRemains } && found.rebuildableSize == 0)
        // They do not appear among the old downloads as well.
        #expect(await scanner.oldDownloads(minimum: 1, now: .now.addingTimeInterval(100 * day)).map(\.title).sorted() == ["done.zip", "movie.part1.rar", "part"])
    }

    @Test func leavesOutWhatIsStillWritten() async throws {
        try sandbox.file("Downloads/a.zip.download/Info.plist")
        let part = try sandbox.file("Downloads/a.zip.download/a.zip")
        // Only the file inside changed, not the folder.
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(5 * day)], ofItemAtPath: part.path)
        #expect(await scanner.unfinishedDownloads(now: .now.addingTimeInterval(10 * day)).isEmpty)
        #expect(await scanner.unfinishedDownloads(now: .now.addingTimeInterval(13 * day)).count == 1)
    }

    @Test func leavesOutWhatAProgramHasOpen() async throws {
        let paused = try sandbox.file("Downloads/a.mkv.part"), later = Date.now.addingTimeInterval(10 * day)
        try sandbox.file("Downloads/b.zip.download/Info.plist")
        let inside = try sandbox.file("Downloads/b.zip.download/b.zip")
        // Programs that have the files open and do not name them.
        let programs = try [paused, inside].map { file in
            let program = Process()
            (program.executableURL, program.arguments) = (URL(filePath: "/bin/sleep"), ["60"])
            program.standardInput = try FileHandle(forReadingFrom: file)
            try program.run()
            return program
        }
        #expect(await scanner.unfinishedDownloads(now: later).isEmpty)
        for program in programs { kill(program.processIdentifier, SIGKILL) }
        for _ in 0..<600 where programs.contains(where: \.isRunning) { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await scanner.unfinishedDownloads(now: later).count == 2)
    }
}

/// Numbers of a given length, the lowest byte first.
private struct Bytes {
    var all: [UInt8] = []

    mutating func put(_ numbers: (value: UInt64, length: Int)...) {
        for number in numbers {
            for place in 0..<number.length {
                // Swift shifts by more than the width to zero.
                all.append(UInt8(truncatingIfNeeded: number.value >> UInt64(8 * place)))
            }
        }
    }
}

struct ZipListTests {
    private let sandbox: Sandbox
    init() throws { sandbox = try Sandbox() }

    /// Only the list at the end of an archive, which is all that is read.
    private func list(_ files: [(name: [UInt8], size: UInt64)], isLong: Bool = false, count: Int? = nil, comment: String = "", before: Int = 100) throws -> ZipList? {
        var list = Bytes()
        for file in files {
            var extra = Bytes()
            if isLong { extra.put((0x5455, 2), (1, 2), (0, 1), (1, 2), (16, 2), (file.size, 8), (5, 8)) }
            list.put((0x0201_4B50, 4), (0, 20), (isLong ? 0xFFFF_FFFF : file.size, 4))
            list.put((UInt64(file.name.count), 2), (UInt64(extra.all.count), 2), (0, 14))
            list.all += file.name
            list.all += extra.all
        }
        let size = UInt64(list.all.count)
        var archive = Bytes(all: [UInt8](repeating: 7, count: before))
        archive.all += list.all
        if isLong {
            let place = UInt64(archive.all.count)
            archive.put((0x0606_4B50, 4), (44, 8), (0, 28), (size, 8), (UInt64(before), 8))
            archive.put((0x0706_4B50, 4), (0, 4), (place, 8), (1, 4))
        }
        // The place of the list is wrong here, as in Finder's archives over 4 GB.
        archive.put((0x0605_4B50, 4), (0, 8), (isLong ? 0xFFFF_FFFF : count.map(UInt64.init) ?? size, 4), (9, 4))
        archive.put((UInt64(comment.utf8.count), 2))
        archive.all += Array(comment.utf8)
        let file = sandbox.home.appending(path: "\(UUID().uuidString).zip")
        try Data(archive.all).write(to: file)
        return ZipList(file)
    }

    @Test func readsNamesAndSizes() throws {
        let names = ["Fotos/", "Fotos/é.jpg", "Fotos/.DS_Store", "Fotos/._é.jpg", "__MACOSX/Fotos/._é.jpg", "b.txt"].map { (name: Array($0.utf8), size: UInt64(12)) }
        for comment in ["", "made by a tool"] {
            let files = try #require(try list(names, comment: comment)).files
            #expect(files.map(\.path) == ["Fotos/é.jpg", "b.txt"] && files.allSatisfy { $0.hasSize(12) && !$0.hasSize(13) })
        }
    }

    @Test func readsSizesFrom4GB() throws {
        let size: UInt64 = 5_000_000_000, name = Array("film.mov".utf8)
        let long = try #require(try list([(name, size)], isLong: true)).files[0]
        #expect(long.size == size && long.hasSize(5_000_000_000) && !long.hasSize(5_000_000_000 - 1 << 32))
        // Finder keeps only the lower half of it.
        let cut = try #require(try list([(name, size & 0xFFFF_FFFF)])).files[0]
        #expect(cut.hasSize(5_000_000_000) && !cut.hasSize(5_000_000_001))
    }

    @Test func refusesWhatItCannotTrust() throws {
        for name in ["../a", "a/../../b", "/etc/hosts", "a\0b"] { #expect(try list([(Array(name.utf8), 1)]) == nil) }
        #expect(try list([([0x82, 0x2E, 0x74], 1)]) == nil, "Not Unicode")
        #expect(try list([]) == nil && list([(Array("a/".utf8), 0)]) == nil, "No files")
        #expect(try list([(Array("a".utf8), 1)], count: 40) == nil && list([(Array("a".utf8), 1)], count: 4_000) == nil, "Not where the record says")
        for bytes in [0, 10, 22, 70_000] { #expect(ZipList(try sandbox.file("x\(bytes).zip", bytes: bytes)) == nil) }
        #expect(ZipList(sandbox.home.appending(path: "missing.zip")) == nil)
    }
}

struct UnpackedArchiveTests {
    private let sandbox: Sandbox
    private let scanner: CleanScanner
    private let downloads: URL
    init() throws {
        sandbox = try Sandbox()
        scanner = CleanScanner(home: sandbox.home.path)
        // Files are listed with their full path: `/var` is a link to `/private/var`.
        downloads = URL(filePath: try #require(PathGuard.canonical(sandbox.home.path))).appending(path: "Downloads")
    }

    /// Packs an item as Finder does. With `withFolder` false, what is in the folder has no folder around it in the archive.
    private func pack(_ item: String, to archive: String, withFolder: Bool = true) async throws {
        // For a single file it would add the folder around it.
        let keepsFolder = withFolder && !item.contains(".")
        _ = try await CommandRunner.run(URL(filePath: "/usr/bin/ditto"), ["-c", "-k", "--sequesterRsrc"] + (keepsFolder ? ["--keepParent"] : [])
            + [downloads.appending(path: item).path, downloads.appending(path: archive).path])
    }

    private func found() async -> [String] { await scanner.unpackedArchives(minimum: 1).map(\.title).sorted() }
    private func set(_ dates: [FileAttributeKey: Date], _ path: String) throws {
        try FileManager.default.setAttributes(dates, ofItemAtPath: downloads.appending(path: path).path)
    }

    @Test func offersArchivesWithAllFilesBesideThem() async throws {
        try sandbox.file("Downloads/Fotos/é.jpg", bytes: 300)
        try sandbox.file("Downloads/Fotos/sub/b.txt", bytes: 20)
        let link = downloads.appending(path: "Fotos/link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "é.jpg")
        setxattr(downloads.appending(path: "Fotos/é.jpg").path, "com.example.x", "1", 1, 0, 0)
        try sandbox.file("Downloads/film.mov", bytes: 5_000)
        try await pack("Fotos", to: "one folder (1).zip")
        try await pack("Fotos", to: "Fotos.zip", withFolder: false)
        try await pack("film.mov", to: "film.ZIP")
        // Its files are beside it only by name of the archive.
        try sandbox.file("Downloads/notes.txt")
        try await pack("notes.txt", to: "gone.zip")
        try FileManager.default.removeItem(at: downloads.appending(path: "notes.txt"))
        try sandbox.file("Downloads/gone/other.txt")
        try sandbox.file("Downloads/no archive.zip")

        #expect(await found() == ["Already unpacked: Fotos.zip", "Already unpacked: film.ZIP", "Already unpacked: one folder (1).zip"].sorted())
        #expect(await scanner.unpackedArchives().isEmpty, "Small ones are left out")
        let film = try #require(await scanner.unpackedArchives(minimum: 1).first { $0.title.contains("film") })
        #expect(film.category == .downloadRemains && film.requests[0].keptPaths == [downloads.path + "/film.mov"])
    }

    @Test func aPartOfTheFilesIsNotEnough() async throws {
        for name in ["a.txt", "b.txt"] { try sandbox.file("Downloads/Papers/" + name, bytes: 100) }
        try await pack("Papers", to: "Papers.zip")
        #expect(await found().count == 1)
        try sandbox.file("Downloads/Papers/b.txt", bytes: 101)
        #expect(await found().isEmpty, "Another size")
        try FileManager.default.removeItem(at: downloads.appending(path: "Papers/b.txt"))
        #expect(await found().isEmpty, "Missing")
        try FileManager.default.createDirectory(at: downloads.appending(path: "Papers/b.txt"), withIntermediateDirectories: true)
        #expect(await found().isEmpty, "A folder with the name")
    }

    @Test func anEditThatKeepsTheSizeCounts() async throws {
        try sandbox.file("Downloads/disk.img", bytes: 100)
        try await pack("disk.img", to: "disk.zip")
        try set([.modificationDate: .now.addingTimeInterval(-5 * day)], "disk.zip")
        try set([.creationDate: .now.addingTimeInterval(-20 * day), .modificationDate: .now], "disk.img")
        #expect(await found().count == 1, "Only the date is new")
        try Data(repeating: 1, count: 100).write(to: downloads.appending(path: "disk.img"))
        #expect(await found().isEmpty)
    }

    @Test func anArchiveInAnArchiveIsNotOfferedWithIt() async throws {
        try sandbox.file("Downloads/film.mov", bytes: 5_000)
        try await pack("film.mov", to: "inner.zip")
        try await pack("inner.zip", to: "outer.zip")
        #expect(await found() == ["Already unpacked: outer.zip"])
    }

    @Test func staysWhenAnUnpackedFileIsGoneOrChangedSince() async throws {
        for name in ["a.txt", "b.txt"] { try sandbox.file("Downloads/Papers/" + name, bytes: 100) }
        try await pack("Papers", to: "Papers.zip")
        let requests = await scanner.unpackedArchives(minimum: 1).flatMap(\.requests).map(\.removal), trasher = Trasher(pathGuard: sandbox.pathGuard)
        try set([.modificationDate: .now.addingTimeInterval(60)], "Papers/b.txt")
        let refused = await trasher.move(requests)
        #expect(requests.count == 1 && refused.moved.isEmpty && refused.failures.map(\.kind) == [.changed])

        let moved = await trasher.move(await scanner.unpackedArchives(minimum: 1).flatMap(\.requests).map(\.removal)).moved
        #expect(moved.map(\.original.lastPathComponent) == ["Papers.zip"])
        for item in moved { try? FileManager.default.removeItem(at: item.trashed) }
    }

    /// Another version of a disk image or a firmware file often has the very same size.
    @Test func filesWithOtherContentAreNotEnough() async throws {
        let file = try sandbox.file("Downloads/firmware.bin", bytes: 5_000)
        try await pack("firmware.bin", to: "firmware 2.zip")
        #expect(await found().count == 1)
        // The first version, from long before the archive came.
        try Data(repeating: 1, count: 5_000).write(to: file)
        try set([.creationDate: .now.addingTimeInterval(-20 * day), .modificationDate: .now.addingTimeInterval(-20 * day)], "firmware.bin")
        #expect(await found().isEmpty)
        // Changed on the day it was unpacked.
        try set([.creationDate: .now, .modificationDate: .now.addingTimeInterval(3_600)], "firmware.bin")
        #expect(await found().isEmpty)
    }

    /// The file that stays must have the name that every other search gives it, or both would be offered.
    @Test func theFilesThatStayGoByTheirNameOnTheDisk() async throws {
        try sandbox.file("Downloads/Film.mov", bytes: 5_000)
        try await pack("Film.mov", to: "film.zip")
        let files = FileManager.default
        try files.moveItem(at: downloads.appending(path: "Film.mov"), to: downloads.appending(path: "x"))
        try files.moveItem(at: downloads.appending(path: "x"), to: downloads.appending(path: "film.mov"))
        // The folder with the unpacked files now lies in Pictures.
        try sandbox.file("Downloads/Fotos/a.mov", bytes: 6_000)
        try await pack("Fotos", to: "Fotos.zip")
        let pictures = downloads.deletingLastPathComponent().appending(path: "Pictures")
        try files.moveItem(at: downloads.appending(path: "Fotos"), to: pictures)
        try files.createSymbolicLink(at: downloads.appending(path: "Fotos"), withDestinationURL: pictures)

        let rows = await scanner.unpackedArchives(minimum: 1)
        #expect(rows.count == 2)
        #expect(rows.originals == [downloads.path + "/film.mov", pictures.path + "/a.mov"])
        let listed = await PersonalFiles(home: downloads.deletingLastPathComponent().path).paths(over: 1).filter { $0.hasSuffix(".mov") }
        #expect(Set(listed) == rows.originals)
    }

    @Test func aRowGoesWhenTheCopyItReliesOnIsListed() async throws {
        try sandbox.file("Downloads/film.mov", bytes: 5_000)
        try await pack("film.mov", to: "film.zip")
        let rows = await scanner.unpackedArchives(minimum: 1)
        #expect(rows.usable(listed: [], kept: [], protected: []).count == 1)
        #expect(rows.usable(listed: [downloads.path + "/film.mov"], kept: [], protected: []).isEmpty)
        #expect(rows.usable(listed: [], kept: [], protected: [downloads.path + "/film.zip"]).isEmpty, "Always Skip")
    }
}

/// The home folder can be reached through a link. A file that two searches name differently would be listed twice.
struct LinkedHomeTests {
    @Test func everySearchNamesAFileTheSame() async throws {
        let sandbox = try Sandbox(), link = sandbox.root.appending(path: "link"), later = Date.now.addingTimeInterval(100 * day)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.home)
        for name in ["a.zip", "b.zip"] { try sandbox.file("Downloads/" + name, bytes: 9_000) }
        let place = try #require(PathGuard.canonical(sandbox.home.path)) + "/Downloads/"

        let scanner = CleanScanner(home: link.path), personal = await PersonalFiles(home: link.path).paths(over: 1)
        let duplicates = await DuplicateFinder(home: link.path).scan(personal)
        #expect(Set(await scanner.oldDownloads(minimum: 1, now: later).map(\.location)) == [place + "a.zip", place + "b.zip"])
        #expect(Set(await scanner.largeFiles(personal, minimum: 1, now: later).map(\.location)) == [place + "a.zip", place + "b.zip"])
        #expect(duplicates.kept.union(duplicates.items.map(\.location)) == [place + "a.zip", place + "b.zip"])
        #expect(duplicates.items.allSatisfy { $0.title.contains("~/Downloads/") })
    }
}

/// Downloads or Desktop itself can be a link, for example to a folder with another name or on another disk.
struct LinkedFolderTests {
    private let sandbox: Sandbox
    private let scanner: CleanScanner
    private let home: String
    private let later = Date.now.addingTimeInterval(100 * day)
    init() throws {
        sandbox = try Sandbox()
        scanner = CleanScanner(home: sandbox.home.path)
        home = try #require(PathGuard.canonical(sandbox.home.path))
    }

    private func link(_ name: String, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: sandbox.home.appending(path: name), withDestinationURL: folder)
    }

    /// Every search of the two folders, as the paths they offer.
    private func found() async throws -> [String] {
        let rows = await scanner.installers(now: later) + scanner.oldDownloads(minimum: 1, now: later) + scanner.unfinishedDownloads(now: later)
            + scanner.unpackedArchives(minimum: 1)
        for row in rows { _ = try sandbox.pathGuard.check(row.location, for: .userFile, protected: []) }
        return rows.map(\.location)
    }

    @Test(arguments: ["Downloads", "Desktop"]) func searchesTheFolderThatALinkLeadsTo(name: String) async throws {
        try link(name, to: sandbox.home.appending(path: "Files/Inbox"))
        for file in ["Tool.dmg", "film.mov", "a.zip.crdownload"] { try sandbox.file("Files/Inbox/" + file, bytes: 5_000) }
        let film = home + "/Files/Inbox/film.mov"
        _ = try await CommandRunner.run(URL(filePath: "/usr/bin/ditto"), ["-c", "-k", film, home + "/Files/Inbox/film.zip"])
        let shared = ["Tool.dmg", "a.zip.crdownload", "film.zip"]
        // Only Downloads is searched for old files of any kind.
        let expected = name == "Downloads" ? shared + ["film.mov", "film.zip"] : shared
        #expect(try await found().sorted() == expected.map { home + "/Files/Inbox/" + $0 }.sorted())
    }

    @Test func listsAFileOnceWhenBothLeadToOneFolder() async throws {
        try sandbox.file("Downloads/Later/Tool.dmg")
        try link("Desktop", to: sandbox.home.appending(path: "Downloads/Later"))
        #expect(try await found() == [home + "/Downloads/Later/Tool.dmg"])
    }

    /// Nothing outside the home folder can be moved, so it is not offered either.
    @Test func leavesOutAFolderOutsideTheHomeFolder() async throws {
        let disk = sandbox.root.appending(path: "disk")
        try link("Downloads", to: disk)
        for file in ["Tool.dmg", "film.mov", "a.zip.crdownload"] { try Data(count: 10).write(to: disk.appending(path: file)) }
        #expect(await scanner.installers(now: later).isEmpty)
        #expect(await scanner.oldDownloads(minimum: 1, now: later).isEmpty)
        #expect(await scanner.unfinishedDownloads(now: later).isEmpty)
    }

    /// The other searches start at the home folder and meet the files where they are.
    @Test func documentsBehindALinkAreFoundInTheirPlace() async throws {
        try link("Documents", to: sandbox.home.appending(path: "Files/Papers"))
        try sandbox.file("Files/Papers/a.pdf", bytes: 5_000)
        #expect(await PersonalFiles(home: sandbox.home.path).paths(over: 1) == [home + "/Files/Papers/a.pdf"])
    }
}
