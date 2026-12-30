// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

@Suite struct FolderNoteTests {
    private static let home = "/Users/x"
    private static let places = FolderNote.table.flatMap(\.places)

    private static func path(_ place: String, home: String = home) -> String { place.hasPrefix("~") ? home + place.dropFirst() : place }

    private func note(_ place: String) -> FolderNote? { FolderNote.at(Self.path(place), home: Self.home) }

    // MARK: The table

    @Test func noFolderAndNoTextIsThereTwice() {
        func repeated(_ values: [String]) -> [String] { Dictionary(grouping: values) { $0.lowercased() }.filter { $0.value.count > 1 }.keys.sorted() }
        let texts = FolderNote.table.compactMap { $0.text?.key }
        #expect(repeated(Self.places).isEmpty)
        #expect(repeated(texts).isEmpty)
    }

    @Test func everyFolderIsAFullPath() {
        #expect(FolderNote.table.allSatisfy { !$0.places.isEmpty })
        for place in Self.places {
            #expect(place.hasPrefix("~/") || place.hasPrefix("/"), "\(place)")
            #expect(place.count > 2 && !place.hasSuffix("/") && !place.contains("//"), "\(place)")
        }
    }

    @Test func everyTextIsASentenceInBothLanguages() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardizedFileURL
        let data = try Data(contentsOf: project.appending(path: "Localization/Localizable.xcstrings"))
        let strings = try JSONDecoder().decode(Catalog.self, from: data).strings
        for note in FolderNote.table + [FolderNote.container(of: "Acme")] {
            var keys = [try #require(note.text, "\(note.places)").key]
            switch note.care {
            case let .leave(text), let .remove(text): keys.append(text.key)
            case .managed: break
            }
            for key in keys {
                #expect(key.count > 5 && key.hasSuffix("."), "\(key)")
                let translation = strings[key]?.localizations?["vi"]?.stringUnit?.value ?? ""
                #expect(translation.hasSuffix(".") && translation != key, "\(key)")
            }
            #expect(!note.purpose.isEmpty && note.advice.hasSuffix("."), "\(note.places)")
        }
    }

    private struct Catalog: Decodable {
        struct Entry: Decodable { let localizations: [String: Localization]? }
        struct Localization: Decodable { let stringUnit: Unit? }
        struct Unit: Decodable { let value: String }
        let strings: [String: Entry]
    }

    // MARK: Which folder gets a note

    @Test func aFolderOfTheSameNameElsewhereIsAnotherFolder() {
        for place in Self.places {
            #expect(note(place) != nil, "\(place)")
            let end = place.hasPrefix("~") ? String(place.dropFirst()) : place
            for folder in ["/Users/y", "/Volumes/Backup/Users/x", "/Users/x/Documents", "/Users/x2"] {
                #expect(FolderNote.at(folder + end, home: Self.home) == nil, "\(folder + end)")
            }
        }
        #expect(FolderNote.at("/Library/Biome", home: Self.home) == nil)
        #expect(FolderNote.at("/Users/x/Library/Updates", home: Self.home)?.purpose != FolderNote.at("/Library/Updates", home: Self.home)?.purpose)
        #expect(FolderNote.at("/Users/x/Library/Biome/streams", home: Self.home) == nil)
        #expect(FolderNote.at(Self.home, home: Self.home) == nil && FolderNote.at("/", home: Self.home) == nil)
    }

    @Test func theDiskIgnoresCase() { #expect(note("~/library/BIOME") != nil) }

    // MARK: The same facts as in Clean Up

    @Test func aNoteNamesARowOfCleanUp() {
        let rows = Set(ManagedData.names.values)
        for note in FolderNote.table {
            if case let .managed(name) = note.care { #expect(rows.contains(name), "\(name)") }
        }
    }

    @Test func aFolderInCleanUpHasTheAdviceFromThere() {
        for (place, name) in ManagedData.names {
            #expect(note(place)?.advice == ManagedItem(name: name, size: 0, path: "").advice, "\(place)")
        }
        #expect(note("~/.rustup/toolchains")?.purpose == ManagedItem(name: "Rust toolchains", size: 0, path: "").title)
        #expect(note("~/Library/Caches/Google/AndroidStudio2026.1") != nil && note("~/Library/Caches/Google/Chrome") == nil)
        #expect(note("/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime") != nil)
    }

    @Test func onlyWhatCleanUpOffersIsSafeToRemove() {
        let offered = Set(CacheRules.tools.map { "~/" + $0.folder })
        for note in FolderNote.table {
            for place in note.places {
                let isDeviceFiles = place.hasPrefix("~/" + CacheRules.DeviceFiles.folder) && place.hasSuffix(CacheRules.DeviceFiles.suffix)
                let isOffered = offered.contains(place) || isDeviceFiles
                if case .remove = note.care { #expect(isOffered, "\(place)") }
                if note.hasToStay { #expect(!isOffered, "\(place)") }
            }
        }
    }

    // MARK: The Trash

    @Test func aFolderThatHasToStayCannotBeMoved() throws {
        let sandbox = try Sandbox(), home = sandbox.pathGuard.home
        let kept = FolderNote.table.filter(\.hasToStay).flatMap(\.places).filter { $0.hasPrefix("~") }
        for place in kept { try sandbox.file(place.dropFirst(2) + "/inner/a") }
        for place in kept {
            let path = Self.path(place, home: home)
            #expect(TrashRefusal.reason(for: path, pathGuard: sandbox.pathGuard, protected: []) != nil, "\(place)")
        }
        let support = home + "/Library/Application Support"
        // What is inside stays a choice, and a removed app may take its folder along.
        #expect(TrashRefusal.reason(for: support + "/Google/Chrome/inner", pathGuard: sandbox.pathGuard, protected: []) == nil)
        #expect(throws: Never.self) { try sandbox.pathGuard.check(support + "/Google/Chrome", for: .leftover, protected: []) }
    }

    /// The folder around it would take it along.
    @Test func aFolderAroundOneThatHasToStayCannotBeMovedEither() throws {
        let sandbox = try Sandbox(), support = sandbox.pathGuard.home + "/Library/Application Support"
        func isMovable(_ path: String) -> Bool { TrashRefusal.reason(for: support + path, pathGuard: sandbox.pathGuard, protected: []) == nil }
        for file in ["Google/Chrome/a", "Google/Other/a", "BraveSoftware/Other/a"] { try sandbox.file("Library/Application Support/" + file) }
        #expect(!isMovable("/Google"))
        #expect(isMovable("/Google/Other"))
        #expect(isMovable("/BraveSoftware"), "nothing that has to stay is in it")
        try sandbox.file("Library/Application Support/BraveSoftware/Brave-Browser/a")
        #expect(!isMovable("/BraveSoftware"))
    }

    @Test func whatExistsNowhereElseStays() throws {
        let sandbox = try Sandbox(), home = sandbox.pathGuard.home
        func reason(_ path: String) -> PathRejection? {
            do { _ = try sandbox.pathGuard.check(home + "/" + path, for: .userFile, protected: []); return nil } catch { return error as? PathRejection }
        }
        let support = "Library/Application Support/", backup = support + "MobileSync/Backup/0000-1111"
        for file in [backup + "/3d/part", support + "ZaloData/media/a", support + "Google/DriveFS/1234/content_cache/a",
                     ".codex/worktrees/one/a", support + "Cursor/User/globalStorage/a"] { try sandbox.file(file) }
        for folder in [support + "MobileSync", support + "MobileSync/Backup", support + "ZaloData", support + "ZaloData/media",
                       support + "Google/DriveFS", support + "Google/DriveFS/1234/content_cache/a", ".codex/worktrees",
                       support + "Cursor/User", support + "Cursor/User/globalStorage"] {
            #expect(reason(folder) == .protected, "\(folder)")
        }
        // One backup can go as a whole, but not a part of it.
        #expect(reason(backup) == nil)
        #expect(reason(backup + "/3d/part") == .insidePackage("0000-1111"))
        #expect(reason(support + "ZaloData/media/a") == nil)
        for editor in ["Cursor", "Code"] {
            let chats = support + editor + "/User/globalStorage/state.vscdb"
            for file in [chats, chats + ".backup"] { try sandbox.file(file) }
            #expect(reason(chats) == .protected && reason(chats + ".backup") == nil)
            for place in ["globalStorage/state.vscdb-wal", "profiles/1a2b/globalStorage/state.vscdb", "workspaceStorage/3c4d/state.vscdb"] {
                let file = support + editor + "/User/" + place
                try sandbox.file(file)
                #expect(reason(file) == .protected, "\(file)")
            }
        }
        #expect(throws: Never.self) { try sandbox.pathGuard.check(home + "/" + support + "ZaloData", for: .leftover, protected: []) }
    }

    @Test func whatIsMadeAgainMayMove() throws {
        let sandbox = try Sandbox()
        try sandbox.file("Library/Developer/Xcode/DerivedData/App/a")
        let path = sandbox.pathGuard.home + "/Library/Developer/Xcode/DerivedData"
        #expect(TrashRefusal.reason(for: path, pathGuard: sandbox.pathGuard, protected: []) == nil)
    }

    // MARK: Containers

    @Test func aContainerIsNamedAfterItsApp() async {
        let library = Self.home + "/Library"
        let paths = ["/Containers/com.acme.notes", "/Containers/com.acme.notes.widget", "/Containers/com.gone.app", "/Group Containers/ABCDE12345.com.acme.notes"]
        let found = await ContainerOwners.names(of: paths.map { library + $0 }) { $0 == "com.acme.notes" ? "Acme Notes" : nil }
        #expect(found.keys.sorted() == [paths[0], paths[1], paths[3]].map { library + $0 }.sorted())
        #expect(Set(found.values) == ["Acme Notes"])
        #expect(FolderNote.container(of: "Acme Notes").purpose.contains("Acme Notes"))
    }

    @Test func onlyWhatLiesInTheFoldersForContainersIsOne() {
        for folder in ["Containers", "Group Containers"] {
            #expect(ContainerOwners.isContainer("/Users/x/Library/\(folder)/com.acme.a", home: Self.home))
            #expect(!ContainerOwners.isContainer("/Users/x/Library/\(folder)", home: Self.home))
            #expect(!ContainerOwners.isContainer("/Users/x/Library/\(folder)/com.acme.a/Data", home: Self.home))
            #expect(!ContainerOwners.isContainer("/Users/y/Library/\(folder)/com.acme.a", home: Self.home))
        }
    }
}
