// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// An update of macOS itself, or of a part such as the Command Line Tools, that waits in System Settings.
/// macOS looks for these by itself and writes down what it found. Roly only reads that list, and installs nothing.
public struct SystemUpdate: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    /// Empty when macOS does not say.
    public let version: String

    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension")!

    public static func pending() -> [SystemUpdate] {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return pending(
            in: URL(filePath: "/Library/Preferences/com.apple.SoftwareUpdate.plist"),
            system: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)", build: runningBuild)
    }

    private static var runningBuild: String? {
        var text = [CChar](repeating: 0, count: 64), size = 64
        guard sysctlbyname("kern.osversion", &text, &size, nil, 0) == 0 else { return nil }
        return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    /// The list can be older than the last installation, so a macOS that runs already is left out.
    static func pending(in file: URL, system: String, build: String?) -> [SystemUpdate] {
        guard let data = try? Data(contentsOf: file),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let found = values["RecommendedUpdates"] as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        return found.compactMap { item in
            guard let id = item["Identifier"] as? String, let name = item["Display Name"] as? String, !name.isEmpty,
                  seen.insert(id).inserted else { return nil }
            let version = item["Display Version"] as? String ?? ""
            if item["MobileSoftwareUpdate"] as? Bool == true {
                // `MSU_UPDATE_26C91_full_27.3.1_minor` names the build, which tells a beta from the release with the same number.
                if let build, id.contains("_\(build)_") { return nil }
                if Version.isNewer(system, than: version) { return nil }
            }
            return SystemUpdate(id: id, name: name, version: version)
        }
    }
}
