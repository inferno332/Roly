// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct StartupDiskPartsTests {
    private func gigabytes(_ count: Double) -> Int64 { Int64(count * 1_000_000_000) }

    private func volume(_ id: String, _ name: String, _ roles: [String], _ size: Double) -> [String: Any] {
        ["DeviceIdentifier": id, "Name": name, "Roles": roles, "CapacityInUse": gigabytes(size), "FileVault": true]
    }

    private func list(_ containers: [[String: Any]]...) throws -> Data {
        let all = containers.enumerated().map { ["ContainerReference": "disk\($0.offset)", "Volumes": $0.element] as [String: Any] }
        return try PropertyListSerialization.data(fromPropertyList: ["Containers": all], format: .xml, options: 0)
    }

    private func usual() -> [[String: Any]] {
        [
            volume("disk3s1", "Macintosh HD", ["System"], 25), volume("disk3s2", "Preboot", ["Preboot"], 22),
            volume("disk3s3", "Recovery", ["Recovery"], 4), volume("disk3s4", "Update", ["Update"], 1.5),
            volume("disk3s5", "Data", ["Data"], 270), volume("disk3s6", "VM", ["VM"], 5),
        ]
    }

    @Test func partsAreNamedByRoleTheLargestFirst() throws {
        let disk = try #require(StartupDiskParts.parse(try list(usual()), startup: "disk3s1s1", data: "disk3s5"))
        #expect(disk.parts.map(\.kind) == [.data, .startup, .system, .swap, .update])
        // Preboot and Recovery count as one.
        #expect(disk.parts.map(\.size) == [270, 26, 25, 5, 1.5].map(gigabytes))
        #expect(disk.total == gigabytes(327.5))
    }

    /// The largest container, or one with the same names, can be on another drive.
    @Test func onlyTheContainerOfTheStartupDiskCounts() throws {
        let other = [volume("disk31s1", "Macintosh HD", ["System"], 30), volume("disk31s5", "Data", ["Data"], 900)]
        let disk = try #require(StartupDiskParts.parse(try list(other, usual()), startup: "disk3s1s1", data: "disk3s5"))
        #expect(disk.parts.first?.size == gigabytes(270))
        #expect(StartupDiskParts.parse(try list(other), startup: "disk3s1s1", data: "disk3s5") == nil)
    }

    @Test func aSecondSystemKeepsItsOwnNames() throws {
        let second = [volume("disk3s7", "Beta", ["System"], 24), volume("disk3s8", "Beta - Data", ["Data"], 300), volume("disk3s10", "Games", [], 90)]
        let disk = try #require(StartupDiskParts.parse(try list(usual() + second), startup: "disk3s1s1", data: "disk3s5"))
        #expect(disk.parts.map(\.kind) == [.other("Beta - Data"), .data, .other("Games"), .startup, .system, .other("Beta"), .swap, .update])
        // Started from the other one, the names change places.
        let fromSecond = try #require(StartupDiskParts.parse(try list(usual() + second), startup: "disk3s7s1", data: "disk3s8"))
        #expect(fromSecond.parts.first { $0.kind == .data }?.size == gigabytes(300))
        #expect(fromSecond.parts.contains { $0.kind == .other("Macintosh HD") })
        // Nobody can say which of the two is in use.
        #expect(StartupDiskParts.parse(try list(usual() + second), startup: "disk3s1s1", data: nil) == nil)
    }

    @Test func volumesWithTheSameNameStayApart() throws {
        let twins = [volume("disk3s7", "Work", [], 10), volume("disk3s8", "Work", [], 20)]
        let disk = try #require(StartupDiskParts.parse(try list(usual() + twins), startup: "disk3s1", data: "disk3s5"))
        #expect(disk.parts.filter { $0.kind == .other("Work") }.map(\.size) == [20, 10].map(gigabytes))
        #expect(Set(disk.parts.map(\.id)).count == disk.parts.count)
    }

    /// Two small volumes can make one part that is large enough.
    @Test func smallPartsAreLeftOut() throws {
        let volumes = [
            volume("disk3s1", "Macintosh HD", ["System"], 25), volume("disk3s2", "Preboot", ["Preboot"], 0.06), volume("disk3s3", "Recovery", ["Recovery"], 0.06),
            volume("disk3s4", "Update", ["Update"], 0.099), volume("disk3s5", "Data", ["Data"], 270), volume("disk3s6", "VM", ["VM"], 0.1),
        ]
        let disk = try #require(StartupDiskParts.parse(try list(volumes), startup: "disk3s1s1", data: "disk3s5"))
        #expect(disk.parts.map(\.kind) == [.data, .system, .startup, .swap])
    }

    @Test func missingFieldsDoNotHideTheRest() throws {
        let volumes = usual() + [["Name": "No device"], ["DeviceIdentifier": "disk3s9"], ["DeviceIdentifier": "disk3s11", "CapacityInUse": gigabytes(7)]]
        let disk = try #require(StartupDiskParts.parse(try list([[:]], volumes), startup: "disk3s1s1", data: nil))
        #expect(disk.parts.map(\.kind) == [.data, .startup, .system, .other("disk3s11"), .swap, .update])
    }

    @Test func withoutAnAnswerThereIsNothingToShow() throws {
        #expect(StartupDiskParts.parse(Data(), startup: "disk3s1s1", data: "disk3s5") == nil)
        #expect(StartupDiskParts.parse(Data("diskutil: not found".utf8), startup: "disk3s1s1", data: "disk3s5") == nil)
        #expect(StartupDiskParts.parse(try list(), startup: "disk3s1s1", data: "disk3s5") == nil)
        let noData = usual().filter { $0["Name"] as? String != "Data" }
        #expect(StartupDiskParts.parse(try list(noData), startup: "disk3s1s1", data: "disk3s5") == nil)
    }
}
