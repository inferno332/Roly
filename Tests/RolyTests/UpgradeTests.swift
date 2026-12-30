// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

/// Files and settings as Roly 0.6.0 wrote them, so that an update never loses them.
@MainActor
struct UpgradeTests {
    private func put(_ text: String, _ name: String, in home: TestHome) throws {
        try Data(text.utf8).write(to: home.support.appending(path: name))
    }

    private func item(_ name: String, in home: TestHome) -> String {
        let trashed = home.root.appending(path: "trash/" + name), original = home.home.appending(path: name)
        return #"{"original":"\#(original.absoluteString)","trashed":"\#(trashed.absoluteString)","size":5}"#
    }

    private func history(of home: TestHome) -> HistoryStore {
        HistoryStore(folder: home.support, startup: StartupManager(folders: [], launchctl: { _ in Data() }), home: home.home.path) {
            Trasher(pathGuard: PathGuard(home: home.home.path, applicationFolders: [], temporaryFolders: []), protected: [])
        }
    }

    private static let batch = "2D48D5DE-451A-4941-9DD4-5686D1C4734F"

    /// One file in the history, and one that only the journal knows because Roly ended during the move.
    private func putHistory(in home: TestHome) throws {
        let trash = home.root.appending(path: "trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        for name in ["Tệp 1.txt", "b c.log"] { try Data("first".utf8).write(to: trash.appending(path: name)) }
        try put(#"[{"date":820000000.25,"id":"\#(Self.batch)","items":[\#(item("Tệp 1.txt", in: home))],"title":"One"}]"#, "history.json", in: home)
        try put("\n" + #"{"batch":"4A23BCAF-61D1-405C-ACBF-3CF56CC7464B","title":"Two","date":820000001,"item":\#(item("b c.log", in: home))}"# + "\n",
                "moves.jsonl", in: home)
        try put(#"{"bytes":1000}"#, "moved-total.json", in: home)
    }

    @Test func historyComesBackAndCanBeRestored() async throws {
        try await TestHome.run { home in
            try putHistory(in: home)
            let history = history(of: home)
            #expect(Set(history.batches.map(\.title)) == ["One", "Two"])
            #expect(history.total.bytes == 1005)
            history.checkTrash()
            #expect(history.emptied.isEmpty)

            for batch in history.batches { await history.restore(batch) }
            #expect(history.failures.isEmpty && history.batches.isEmpty)
            for name in ["Tệp 1.txt", "b c.log"] { #expect(home.exists(home.home.appending(path: name))) }
        }
    }

    /// Who goes back to 0.6.0 must not lose the history: that version sets aside a file it cannot read.
    @Test func theOldVersionReadsWhatThisOneSaves() async throws {
        struct OldItem: Decodable { let original: URL, trashed: URL, size: Int64 }
        struct OldBatch: Decodable { let id: UUID, date: Date, title: String, items: [OldItem] }
        struct OldEntry: Decodable { let batch: UUID, title: String, date: Date, item: OldItem }
        try await TestHome.run { home in
            let path = home.root.appending(path: "a.txt")
            try Data("first".utf8).write(to: path)
            let item = TrashedItem(original: home.home.appending(path: "a.txt"), trashed: path, size: 5, identity: .init(path: path.path))
            try #require(item.identity != nil)
            let batch = HistoryBatch(title: "New", items: [item])
            try JSONStore<[HistoryBatch]>(name: "history.json", folder: home.support).save([batch])
            RemovalJournal(folder: home.support).append(item, to: batch)

            let saved = try JSONDecoder().decode([OldBatch].self, from: Data(contentsOf: home.support.appending(path: "history.json")))
            #expect(saved.first?.items.first?.trashed == path)
            let entry = try JSONDecoder().decode(OldEntry.self, from: Data(contentsOf: home.support.appending(path: "moves.jsonl")))
            #expect(entry.batch == batch.id && entry.item.original == item.original)
        }
    }

    @Test func listsAreKept() async throws {
        try await TestHome.run { home in
            try put(#"["\/Users\/a\/Keep","\/Users\/a\/Tài liệu"]"#, "protected.json", in: home)
            #expect(home.skipList.load() == ["/Users/a/Keep", "/Users/a/Tài liệu"])

            try put(#"["com.a","com.b"]"#, "startup-seen.json", in: home)
            let items = ["com.a", "com.b", "com.new"].map {
                StartupItem(label: $0, file: URL(filePath: "/tmp/\($0).plist"), program: "", scope: .user, isEnabled: true, isProgramMissing: false)
            }
            #expect(StartupMemory(store: JSONStore(name: "startup-seen.json", folder: home.support)).newLabels(in: items) == ["com.new"])

            let app = #""app":"file:\/\/\/Nowhere\/P.app""#
            try put(#"{"updates":[{"name":"Gh","current":"1","latest":"2","source":{"homebrew":{"isCask":false,"name":"roly-test"}}},"#
                + #"{"name":"S","current":"1","latest":"2",\#(app),"source":{"appStore":{"page":"https:\/\/apps.apple.com\/app\/id1"}}},"#
                + #"{"name":"P","current":"1","latest":"2",\#(app),"notes":"https:\/\/p.example\/notes","source":{"sparkle":{\#(app)}}},"#
                + #"{"name":"E","current":"1","latest":"2",\#(app),"source":{"electron":{\#(app)}}}],"date":820000000.25}"#, "updates.json", in: home)
            let record = try #require(JSONStore<UpdateRecord>(name: "updates.json", folder: home.support).load())
            #expect(record.updates.map(\.id) == ["brew:false:roly-test", "https://apps.apple.com/app/id1", "/Nowhere/P.app", "/Nowhere/P.app"])
        }
    }

    @Test func settingsAreKept() throws {
        let file = URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)").path
        let settings = try #require(UserDefaults(suiteName: file))
        defer { settings.removePersistentDomain(forName: file) }
        settings.setPersistentDomain([
            "ignoredUpdates": ["brew:false:gh"], "skippedUpdateVersions": ["/Applications/P.app": "2"],
            "menuBarMetrics": "fan,network", "menuBarShowsIcon": false, "menuBarShowsLabels": true, "menuBarShowsAwake": false,
            "shortcut.openWindow": Data(#"{"keyCode":15,"key":"r","modifiers":768}"#.utf8),
            "maintenanceLastRun": ["dns": Date(timeIntervalSinceReferenceDate: 820_000_000)],
        ], forName: file)

        let skipped = SkippedUpdates(defaults: settings)
        let app = URL(filePath: "/Applications/P.app")
        #expect(skipped.reason(for: AppUpdate(name: "Gh", current: "1", latest: "9", source: .homebrew(name: "gh", isCask: false))) == .app)
        #expect(skipped.reason(for: AppUpdate(name: "P", current: "1", latest: "2", source: .sparkle(app: app))) == .version("2"))
        #expect(MenuBarLayout.load(from: settings) == MenuBarLayout(metrics: [.fan, .network], showsIcon: false, showsLabels: true, showsAwake: false))
        #expect(ShortcutStore(defaults: settings).shortcut(for: .openWindow)?.display == "⇧⌘R")
        #expect(MaintenanceModel(defaults: settings).lastRun.count == 1)
    }
}
