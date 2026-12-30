// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What the used space of the startup disk is, by APFS volume. A scan of folders cannot see most of these volumes. Only reads.
public struct StartupDiskParts: Equatable, Sendable {
    public enum Kind: Hashable, Sendable {
        case data, system, startup, update, swap
        /// Anything else that shares the disk, such as a second macOS, under its own name.
        case other(String)
    }

    public struct Part: Identifiable, Equatable, Sendable {
        /// The device of its volume, or of the first one when several count as one part.
        public let id: String
        public let kind: Kind
        public let size: Int64
    }

    /// Smaller parts are left out.
    static let smallest: Int64 = 100_000_000

    /// The largest first.
    public let parts: [Part]
    public var total: Int64 { parts.reduce(0) { $0 + $1.size } }

    /// Nil when macOS gives no answer, or the startup disk is not laid out as expected.
    public static func read() async -> StartupDiskParts? {
        guard let startup = device(of: "/"),
              let list = try? await CommandRunner.run(URL(filePath: "/usr/sbin/diskutil"), ["apfs", "list", "-plist"]) else { return nil }
        return parse(list, startup: startup, data: device(of: "/System/Volumes/Data"))
    }

    /// `startup` and `data` are the devices that macOS runs from, such as "disk3s1s1" and "disk3s5".
    /// They tell the running macOS from a second one on the same disk.
    static func parse(_ list: Data, startup: String, data: String?) -> StartupDiskParts? {
        guard let containers = try? PropertyListDecoder().decode(List.self, from: list).containers,
              let volumes = containers.lazy.compactMap(\.volumes).first(where: { $0.contains { $0.holds(startup) } }) else { return nil }
        let candidates = volumes.filter { $0.has("Data") }
        guard let own = candidates.first(where: { $0.holds(data) }) ?? (candidates.count == 1 ? candidates[0] : nil),
              own.size != nil else { return nil }

        var parts: [Part] = []
        for volume in volumes {
            guard let id = volume.id, let size = volume.size else { continue }
            let kind: Kind = if id == own.id { .data }
                else if volume.holds(startup) { .system }
                else { volume.sharedKind ?? .other(volume.name ?? id) }
            // Two other volumes can have the same name. They stay apart.
            if case .other = kind {} else if let index = parts.firstIndex(where: { $0.kind == kind }) {
                parts[index] = Part(id: parts[index].id, kind: kind, size: parts[index].size + size)
                continue
            }
            parts.append(Part(id: id, kind: kind, size: size))
        }
        return StartupDiskParts(parts: parts.filter { $0.size >= smallest }.sorted { $0.size > $1.size })
    }

    /// "disk3s1s1" for "/", which is a snapshot of the volume "disk3s1".
    private static func device(of path: String) -> String? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let name = withUnsafeBytes(of: &info.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return name.hasPrefix("/dev/") ? String(name.dropFirst(5)) : nil
    }
}

private struct List: Decodable {
    let containers: [Container]?
    enum CodingKeys: String, CodingKey { case containers = "Containers" }
}

private struct Container: Decodable {
    let volumes: [Volume]?
    enum CodingKeys: String, CodingKey { case volumes = "Volumes" }
}

private struct Volume: Decodable {
    let id: String?
    let name: String?
    let roles: [String]?
    let size: Int64?
    enum CodingKeys: String, CodingKey { case id = "DeviceIdentifier", name = "Name", roles = "Roles", size = "CapacityInUse" }

    func has(_ role: String) -> Bool { roles?.contains(role) == true }

    /// The device can also be a snapshot of this volume.
    func holds(_ device: String?) -> Bool {
        guard let id, let device else { return false }
        return device == id || device.hasPrefix(id + "s")
    }

    /// Volumes that every macOS on the disk uses together.
    var sharedKind: StartupDiskParts.Kind? {
        if has("VM") { return .swap }
        if has("Update") { return .update }
        return ["Preboot", "Recovery", "xART", "Hardware"].contains(where: has) ? .startup : nil
    }
}
