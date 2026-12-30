// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What a large folder with a name that says little is, and what to do about it. The texts are in `FolderNote+Table.swift`.
public struct FolderNote: Sendable {
    enum Advice: Sendable {
        /// The folder has to stay, and `PathGuard` does not move it as a whole. The text can name a safer way to free the space.
        case leave(LocalizedStringResource)
        /// What is in it is made again.
        case remove(LocalizedStringResource)
        /// Clean Up lists the folder, or the large part of it, under this name. Its advice counts here too, so the two pages agree.
        case managed(String)
    }

    /// `~/…` for a folder in the home folder, otherwise the full path. A folder of the same name elsewhere is another folder.
    let places: [String]
    /// Nil when the name in Clean Up says it.
    let text: LocalizedStringResource?
    let care: Advice

    init(_ places: String..., is text: LocalizedStringResource?, _ care: Advice) {
        (self.places, self.text, self.care) = (places, text, care)
    }

    /// What it is.
    public var purpose: String { text.map { String(localized: $0) } ?? managed?.title ?? "" }

    /// What to do about it.
    public var advice: String {
        switch care {
        case let .leave(text), let .remove(text): String(localized: text)
        case .managed: managed?.advice ?? ""
        }
    }

    /// Both, for a tooltip or a question.
    public var summary: String { purpose + "\n" + advice }

    var hasToStay: Bool {
        switch care {
        case .leave: true
        case .remove: false
        case let .managed(name): ManagedData.irreplaceable.contains(name)
        }
    }

    private var managed: ManagedItem? {
        guard case let .managed(name) = care else { return nil }
        return ManagedItem(name: name, size: 0, path: "")
    }

    /// The disk ignores case. The first note wins; a test makes sure that no folder is there twice.
    private static let known: [String: FolderNote] = {
        let all = table.flatMap { note in note.places.map { ($0.lowercased(), note) } }
        return Dictionary(all) { first, _ in first }
    }()

    /// In the home folder, without `~`.
    private static let staying = Set(table.flatMap(\.places) + ManagedData.names.keys)
        .filter { $0.hasPrefix("~") && at($0, home: "~")?.hasToStay == true }.map { String($0.dropFirst()) }

    /// Whether a folder has to stay, or holds one that does.
    static func hasToStay(_ path: String, home: String) -> Bool {
        if at(path, home: home)?.hasToStay == true { return true }
        guard path.isBelow(home) else { return false }
        let place = path.dropFirst(home.count).lowercased()
        return staying.contains { $0.lowercased().isBelow(place) && FileStamp(path: home + $0).exists }
    }

    /// Nil when Roly does not know the folder. Reads nothing, so a list can ask for each row.
    public static func at(_ path: String, home: String = URL.homeDirectory.path) -> FolderNote? {
        let place = path.isBelow(home) ? "~" + path.dropFirst(home.count) : path
        return known[place.lowercased()] ?? ManagedData.name(at: place).map { FolderNote(place, is: nil, .managed($0)) }
    }

    /// For the container of an installed app that has no note of its own. See `ContainerOwners`.
    public static func container(of app: String) -> FolderNote {
        FolderNote(is: "\(app) keeps its data here. Your documents can be in it too.",
                   .leave("Leave the folder alone. Free the space in the app itself."))
    }
}

/// Names the installed apps that containers belong to, as `com.tinyspeck.slackmacgap` says little.
public enum ContainerOwners {
    /// macOS can take long to answer, so the questions wait in a line of their own and hold up nothing else.
    private static let questions = DispatchQueue(label: "ContainerOwners", qos: .utility)

    public static func names(of paths: [String]) async -> [String: String] { await names(of: paths, appName: AppLookup.name) }

    /// By path. Asks only about the names of the folders and looks into none.
    static func names(of paths: [String], appName: @escaping @Sendable (String) -> String?) async -> [String: String] {
        await withCheckedContinuation { done in
            questions.async {
                let found = paths.map { ($0, AppLookup.owner(ofFolder: ($0 as NSString).lastPathComponent, appName: appName)) }
                done.resume(returning: Dictionary(found) { first, _ in first }.compactMapValues(\.self))
            }
        }
    }

    /// Whether a folder is the container of one app, or one that several apps share.
    public static func isContainer(_ path: String, home: String = URL.homeDirectory.path) -> Bool {
        let parent = (path as NSString).deletingLastPathComponent
        return parent == home + "/Library/Containers" || parent == home + "/Library/Group Containers"
    }
}
