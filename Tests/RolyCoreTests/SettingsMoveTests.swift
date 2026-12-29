// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct SettingsMoveTests {
    /// Runs with two settings files in the temporary folder, and removes both.
    private func with(_ run: (_ old: String, _ new: UserDefaults) throws -> Void) throws {
        func file() -> String { URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)").path }
        let old = file(), name = file()
        let new = try #require(UserDefaults(suiteName: name))
        defer { for domain in [old, name] { new.removePersistentDomain(forName: domain) } }
        new.setPersistentDomain(["order": "name", "count": 3], forName: old)
        try run(old, new)
    }

    @Test func copiesOnceAndKeepsWhatIsNewer() throws {
        try with { old, new in
            new.set("size", forKey: "order")
            SettingsMove.runIfNeeded(id: "com.example.roly", from: old, to: new)
            #expect(new.string(forKey: "order") == "size" && new.integer(forKey: "count") == 3)

            // Turned back to the default later.
            new.removeObject(forKey: "count")
            SettingsMove.runIfNeeded(id: "com.example.roly", from: old, to: new)
            #expect(new.object(forKey: "count") == nil)
        }
    }

    /// The language of one app, chosen in System Settings. The whole Mac has a value under the same name.
    @Test func copiesTheLanguageChosenForTheApp() throws {
        try with { old, new in
            new.setPersistentDomain(["AppleLanguages": ["tlh"]], forName: old)
            try #require(new.object(forKey: "AppleLanguages") != nil)
            SettingsMove.runIfNeeded(id: "com.example.roly", from: old, to: new)
            #expect(new.stringArray(forKey: "AppleLanguages") == ["tlh"])
        }
    }

    @Test(arguments: [nil, "dev.local.roly", "dev.local.rolycheck"])
    func doesNothingUnderAPlaceholder(id: String?) throws {
        try with { old, new in
            SettingsMove.runIfNeeded(id: id, from: old, to: new)
            #expect(new.object(forKey: "count") == nil)
        }
    }
}
