// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Where an Electron app looks for its own updates, from `Contents/Resources/app-update.yml`.
/// Roly only reads the newest version from it. The app installs the update itself.
public struct ElectronFeed: Equatable, Sendable {
    public enum Provider: Equatable, Sendable {
        case github(owner: String, repo: String)
        case generic(URL)
    }

    public let provider: Provider

    private static func values(in text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" ") else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "'\"")))
            values[String(line[..<colon])] = value
        }
        return values
    }

    /// Where in `CacheRules.InstalledUpdates.folders` the app `id` keeps its downloads. Only a name that nothing else would have.
    static func downloadFolder(in text: String, of id: String) -> String? {
        guard let name = values(in: text)["updaterCacheDirName"], isName(name),
              name.hasSuffix("-updater") || name.contains(".") && name.lowercased() == id.lowercased() else { return nil }
        return name
    }

    public static func parse(_ text: String) -> ElectronFeed? {
        let values = values(in: text)
        // Another channel has its own feed file, which is not asked for here.
        guard values["channel"] == nil || values["channel"] == "latest" else { return nil }
        switch values["provider"] {
        case "github":
            // A company's own server is not the one that is asked here.
            guard values["host"] == nil || values["host"] == "github.com" else { return nil }
            guard let owner = values["owner"], let repo = values["repo"], isName(owner), isName(repo) else { return nil }
            return ElectronFeed(provider: .github(owner: owner, repo: repo))
        case "generic":
            guard let url = values["url"].flatMap({ URL(string: $0) }), url.scheme == "https", url.host() != nil else { return nil }
            return ElectronFeed(provider: .generic(url))
        default:
            return nil
        }
    }

    private static func isName(_ text: String) -> Bool { text.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil }

    public var latestURL: URL {
        switch provider {
        case let .github(owner, repo): URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
        case let .generic(url): url.appending(path: "latest-mac.yml")
        }
    }

    /// Some apps keep one file for each kind of chip and none for both.
    var chipURL: URL? {
        guard case let .generic(url) = provider else { return nil }
        #if arch(arm64)
        return url.appending(path: "latest-arm64-mac.yml")
        #else
        return url.appending(path: "latest-x64-mac.yml")
        #endif
    }

    /// The version of the kernel, by which these apps tell whether an update runs here.
    static let kernelVersion: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.release) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    /// The newest version in the answer to `latestURL`, a page about it when there is one, and the kernel it needs.
    public func latest(in data: Data) -> (version: String, notes: URL?, kernel: String?)? {
        switch provider {
        case .github:
            struct Asset: Decodable { let name: String }
            struct Release: Decodable { let tag_name: String; let html_url: URL?; let assets: [Asset]? }
            guard let release = try? JSONDecoder().decode(Release.self, from: data) else { return nil }
            // Without this file the release is for other systems, and the app itself does not find it either.
            guard release.assets?.contains(where: { $0.name.hasPrefix("latest") && $0.name.hasSuffix("-mac.yml") }) ?? true else { return nil }
            // A name such as "desktop-v2.0" cannot be compared.
            guard release.tag_name.prefix(while: { $0 != "-" }).contains(where: \.isNumber) else { return nil }
            let page = release.html_url.flatMap { $0.scheme == "https" ? $0 : nil }
            return (Self.version(release.tag_name), page, nil)
        case .generic:
            let values = Self.values(in: String(decoding: data, as: UTF8.self))
            guard let version = values["version"], !version.isEmpty else { return nil }
            return (Self.version(version), nil, values["minimumSystemVersion"])
        }
    }

    private static func version(_ tag: String) -> String { tag.hasPrefix("v") ? String(tag.dropFirst()) : tag }
}
