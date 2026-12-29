// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What macOS's own System Information says about the battery and the connected Bluetooth devices.
/// Reading it starts a program that takes about a tenth of a second, so it runs when a page opens and never on a timer.
public struct HardwareReport: Equatable, Sendable {
    public struct Device: Equatable, Sendable {
        public let name: String
        /// Nil when the device does not report its charge.
        public let percent: Int?
    }

    /// Percent of the charge the battery held when it was new, the same number as in System Settings. Nil without a battery.
    public let batteryCapacity: Int?
    /// Connected devices only, by name.
    public let devices: [Device]

    public static func read() async throws -> HardwareReport {
        try HardwareReport(json: await CommandRunner.run(
            URL(filePath: "/usr/sbin/system_profiler"), ["-json", "SPPowerDataType", "SPBluetoothDataType"]))
    }

    init(json: Data) throws {
        let report = try JSONDecoder().decode(Report.self, from: json)
        batteryCapacity = report.power?.lazy.compactMap { $0.health?.capacity.flatMap(Self.percent) }.first
        devices = (report.bluetooth ?? []).flatMap { $0.connected ?? [] }.flatMap { $0 }
            .map { Device(name: $0.key, percent: $0.value.percent) }
            .sorted { $0.name < $1.name }
    }

    /// "99%" and "99 %" are 99.
    private static func percent(_ text: String) -> Int? {
        text.firstMatch(of: /\d+/).flatMap { Int($0.0) }.flatMap { (0...100).contains($0) ? $0 : nil }
    }

    private struct Report: Decodable {
        struct Power: Decodable {
            struct Health: Decodable {
                let capacity: String?
                enum CodingKeys: String, CodingKey { case capacity = "sppower_battery_health_maximum_capacity" }
            }
            let health: Health?
            enum CodingKeys: String, CodingKey { case health = "sppower_battery_health_info" }
        }

        struct Bluetooth: Decodable {
            struct Charge: Decodable {
                let main, left, right, `case`: String?
                enum CodingKeys: String, CodingKey {
                    case main = "device_batteryLevelMain", left = "device_batteryLevelLeft"
                    case right = "device_batteryLevelRight", `case` = "device_batteryLevelCase"
                }

                /// The emptier of two earbuds, because that one stops first.
                var percent: Int? {
                    main.flatMap(HardwareReport.percent) ?? [left, right].compactMap { $0.flatMap(HardwareReport.percent) }.min()
                        ?? `case`.flatMap(HardwareReport.percent)
                }
            }
            /// One dictionary per device, with its name as the only key.
            let connected: [[String: Charge]]?
            enum CodingKeys: String, CodingKey { case connected = "device_connected" }
        }

        let power: [Power]?
        let bluetooth: [Bluetooth]?
        enum CodingKeys: String, CodingKey { case power = "SPPowerDataType", bluetooth = "SPBluetoothDataType" }
    }
}
