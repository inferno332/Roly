// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What a program with a name that says little is for. The texts are in `ProgramNote+Table.swift`.
public struct ProgramNote: Sendable {
    /// File names of the programs.
    let names: [String]
    /// Labels of the launch files, or how they begin.
    let labels: [String]
    /// What it does.
    public let purpose: LocalizedStringResource
    /// When it is normal that it works hard, or what happens when it is off.
    public let detail: LocalizedStringResource?

    init(_ names: String..., labels: [String] = [], does purpose: LocalizedStringResource, also detail: LocalizedStringResource? = nil) {
        self.names = names
        self.labels = labels
        self.purpose = purpose
        self.detail = detail
    }

    private static let macOSByName = byName(macOS)
    private static let helpersByName = byName(helpers)

    /// The first note wins; a test makes sure that no name is there twice.
    private static func byName(_ notes: [ProgramNote]) -> [String: ProgramNote] {
        Dictionary(notes.flatMap { note in note.names.map { ($0, note) } }) { first, _ in first }
    }

    /// XProtect has a scanner of its own for each kind of malware.
    static func partOfMacOS(_ name: String) -> ProgramNote? {
        macOSByName[name] ?? (name.hasPrefix("XProtectRemediator") ? macOSByName["XProtect"] : nil)
    }

    static func helper(_ name: String) -> ProgramNote? { helpersByName[name] }

    /// `com.google.keystone` also stands for `com.google.keystone.agent`, but not for `com.google.keystones`.
    /// The longest one decides, as `com.logi.ghub.updater` is not what `com.logi.ghub` is.
    static func helper(label: String) -> ProgramNote? {
        let label = label.lowercased() + "."
        func match(_ note: ProgramNote) -> Int {
            note.labels.filter { label.hasPrefix($0.lowercased() + ".") }.map(\.count).max() ?? 0
        }
        guard let best = helpers.max(by: { match($0) < match($1) }), match(best) > 0 else { return nil }
        return best
    }
}

extension RunningProcess {
    /// Nil when Roly does not know the program. Any program can call itself `launchd`,
    /// so the notes on macOS are only for programs in the folders of macOS.
    public var note: ProgramNote? { isPartOfMacOS ? .partOfMacOS(name) : .helper(name) }
}

extension StartupItem {
    public var note: ProgramNote? { .helper(label: label) }
}
