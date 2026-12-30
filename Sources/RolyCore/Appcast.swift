// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum Version {
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let (new, newStage) = parse(candidate), (old, oldStage) = parse(current)
        guard !new.isEmpty, !old.isEmpty else { return false }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0, b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        if newStage != oldStage { return oldStage.lexicographicallyPrecedes(newStage) }
        // Two of the same version differ in the build, when both name one.
        guard let newBuild = build(candidate), let oldBuild = build(current) else { return false }
        return isNewer(newBuild, than: oldBuild)
    }

    /// The build in "5.2 (1234)".
    private static func build(_ text: String) -> String? { text.firstMatch(of: /\ \(([0-9][0-9A-Za-z.]*)\)$/).map { String($0.1) } }

    /// The numbers of a version, and how far it is on the way to its release: "5.0b3" is 5.0, beta 3.
    private static func parse(_ text: String) -> (numbers: [Int], stage: [Int]) {
        // Words count after a separator too. A single letter does not: "1.2-b3" is as often a build as a beta.
        let words = /^[^0-9]*([0-9][0-9.]*?)[-._ ]?(?i:(alpha|beta|rc|preview|prerelease|pre|dev))(?![A-Za-z])[-._ ]?([0-9]*)/
        let letters = /^[^0-9]*([0-9][0-9.]*?)([ab])([0-9]+)/
        guard let found = text.prefixMatch(of: words)?.output ?? text.prefixMatch(of: letters)?.output else {
            return (numbers(text), [released])
        }
        let stage = switch found.2.lowercased() {
        case "a", "alpha": 1
        case "b", "beta": 2
        case "rc": 3
        default: 0
        }
        return (numbers(String(found.1)), [stage, Int(found.3) ?? 0])
    }

    /// Whether both have the same numbers, whatever beta or build of them each one is.
    static func hasSameNumbers(_ one: String, _ other: String) -> Bool {
        !isNewer(release(one), than: release(other)) && !isNewer(release(other), than: release(one))
    }

    private static func release(_ text: String) -> String { parse(text).numbers.map(String.init).joined(separator: ".") }

    private static let released = 4

    private static func numbers(_ text: String) -> [Int] {
        // A build or a hash after the version says nothing about its age.
        let version = text.prefix { $0 != "-" && $0 != "+" && $0 != " " }
        return version.split(separator: ".").flatMap { part -> [Int] in
            // "21A600" is 21, A and 600. As one number it would be larger than "22A5".
            let found = part.matches(of: /([A-Za-z]?)[^0-9]*([0-9]+)/).enumerated().flatMap { place, match -> [Int] in
                let letter = place > 0 ? match.1.uppercased().unicodeScalars.first : nil
                return [letter.map { Int($0.value) }, Int(match.2) ?? 0].compactMap(\.self)
            }
            return found.isEmpty ? [0] : found
        }
    }
}

/// Reads the newest stable entry of a Sparkle feed.
final class Appcast: NSObject, XMLParserDelegate {
    struct Release: Equatable { let build: String; let display: String; var notes: URL? = nil }

    static func latest(in data: Data, system: String = systemVersion, isAppleSilicon: Bool = isAppleSilicon) -> Release? {
        read(data, system: system, isAppleSilicon: isAppleSilicon).latest
    }

    /// The newest release that the app offers when it is at build `installed`. `isComplete` is false for an answer that is no
    /// feed, such as a sign-in page, that breaks off, or that does not name the version of a release.
    static func read(
        _ data: Data, installed: String? = nil, system: String = systemVersion, isAppleSilicon: Bool = isAppleSilicon
    ) -> (latest: Release?, isComplete: Bool) {
        let reader = Appcast(installed: installed, system: system, isAppleSilicon: isAppleSilicon)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        let isWhole = parser.parse()
        return (reader.best, isWhole && reader.hasChannel && !reader.hasUnknown)
    }

    static var systemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// Also true when Roly itself runs under Rosetta.
    static let isAppleSilicon: Bool = {
        var value: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }()

    /// Only secure pages, and never a link that starts a download.
    private static func page(_ text: String?) -> URL? {
        guard let url = text.flatMap({ URL(string: $0) }), url.scheme?.lowercased() == "https", url.host() != nil,
              !["dmg", "zip", "pkg", "xz", "bz2", "gz", "tar"].contains(url.pathExtension.lowercased()) else { return nil }
        return url
    }

    private let installed: String?
    private let system: String
    private let isAppleSilicon: Bool
    private var best: Release?
    private var fields: [String: String] = [:]
    private var text = ""
    private var hasChannel = false
    /// A release without a version.
    private var hasUnknown = false
    /// Inside a list of other versions: those with a smaller download, or those that only get a notice.
    private var inOtherVersions = false
    private init(installed: String?, system: String, isAppleSilicon: Bool) {
        (self.installed, self.system, self.isAppleSilicon) = (installed, system, isAppleSilicon)
    }

    /// Feeds without a version have it in the file name, as in `Demo_2.0.zip`.
    private var fileVersion: String? {
        guard let name = fields["url"]?.split(separator: "_").dropFirst().last else { return nil }
        let version = (String(name) as NSString).deletingPathExtension
        return version.first?.isNumber == true ? version : nil
    }

    /// The same limits that Sparkle checks, so the app itself will offer this release too.
    private var fitsThisMac: Bool {
        // Only after an update to the version it needs.
        if let needed = fields["sparkle:minimumUpdateVersion"], let installed, Version.isNewer(needed, than: installed) { return false }
        if let kind = fields["sparkle:os"], kind != "macos" { return false }
        if let needed = fields["sparkle:minimumSystemVersion"], Version.isNewer(needed, than: system) { return false }
        if let last = fields["sparkle:maximumSystemVersion"], Version.isNewer(system, than: last) { return false }
        let hardware = fields["sparkle:hardwareRequirements"]?.split { $0 == "," || $0.isWhitespace } ?? []
        return isAppleSilicon || !hardware.contains("arm64")
    }

    func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?,
                attributes: [String: String]) {
        text = ""
        switch name {
        case "item": fields = [:]
        case "channel": hasChannel = true
        case "sparkle:deltas", "sparkle:informationalUpdate": inOtherVersions = true
        case "enclosure" where !inOtherVersions:
            for key in ["sparkle:version", "sparkle:shortVersionString", "sparkle:os", "url"] where fields[key] == nil {
                fields[key] = attributes[key]
            }
        default: break
        }
    }

    func parser(_: XMLParser, foundCharacters string: String) { text += string }

    func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) {
        switch name {
        case "sparkle:deltas", "sparkle:informationalUpdate": inOtherVersions = false
        case "sparkle:version" where inOtherVersions: break
        case "sparkle:version", "sparkle:shortVersionString", "sparkle:channel", "sparkle:minimumSystemVersion",
             "sparkle:maximumSystemVersion", "sparkle:minimumUpdateVersion", "sparkle:hardwareRequirements", "link":
            fields[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A feed may repeat this per language; the first is the default.
        case "sparkle:releaseNotesLink" where fields[name] == nil:
            fields[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "item":
            guard let build = fields["sparkle:version"] ?? fileVersion else { return hasUnknown = true }
            guard fields["sparkle:channel"] == nil, fitsThisMac else { return }
            if let best, !Version.isNewer(build, than: best.build) { return }
            best = Release(build: build, display: fields["sparkle:shortVersionString"] ?? build,
                           notes: Self.page(fields["sparkle:releaseNotesLink"]) ?? Self.page(fields["link"]))
        default: break
        }
    }
}
