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
        return oldStage.lexicographicallyPrecedes(newStage)
    }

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
        text.prefix { $0 != "-" && $0 != "+" && $0 != " " }.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
    }
}

/// Reads the newest stable entry of a Sparkle feed.
final class Appcast: NSObject, XMLParserDelegate {
    struct Release: Equatable { let build: String; let display: String; var notes: URL? = nil }

    static func latest(in data: Data, system: String = systemVersion, isAppleSilicon: Bool = isAppleSilicon) -> Release? {
        read(data, system: system, isAppleSilicon: isAppleSilicon).latest
    }

    /// `isComplete` is false for an answer that is no feed, such as a sign-in page, or that breaks off.
    static func read(
        _ data: Data, system: String = systemVersion, isAppleSilicon: Bool = isAppleSilicon
    ) -> (latest: Release?, isComplete: Bool) {
        let reader = Appcast(system: system, isAppleSilicon: isAppleSilicon)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        let isWhole = parser.parse()
        return (reader.best, isWhole && reader.hasChannel)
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

    private let system: String
    private let isAppleSilicon: Bool
    private var best: Release?
    private var fields: [String: String] = [:]
    private var text = ""
    private var hasChannel = false
    /// Inside a list of other versions: those with a smaller download, or those that only get a notice.
    private var inOtherVersions = false
    private init(system: String, isAppleSilicon: Bool) { (self.system, self.isAppleSilicon) = (system, isAppleSilicon) }

    /// The same limits that Sparkle checks, so the app itself will offer this release too.
    private var fitsThisMac: Bool {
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
            for key in ["sparkle:version", "sparkle:shortVersionString", "sparkle:os"] where fields[key] == nil {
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
             "sparkle:maximumSystemVersion", "sparkle:hardwareRequirements", "link":
            fields[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A feed may repeat this per language; the first is the default.
        case "sparkle:releaseNotesLink" where fields[name] == nil:
            fields[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "item":
            guard let build = fields["sparkle:version"], fields["sparkle:channel"] == nil, fitsThisMac else { return }
            if let best, !Version.isNewer(build, than: best.build) { return }
            best = Release(build: build, display: fields["sparkle:shortVersionString"] ?? build,
                           notes: Self.page(fields["sparkle:releaseNotesLink"]) ?? Self.page(fields["link"]))
        default: break
        }
    }
}
