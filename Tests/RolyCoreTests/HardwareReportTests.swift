// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct HardwareReportTests {
    private func report(_ json: String) throws -> HardwareReport { try HardwareReport(json: Data(json.utf8)) }

    @Test func readsTheBatteryAndConnectedDevices() throws {
        let report = try report("""
        {"SPPowerDataType": [
            {"_name": "spbattery_information", "sppower_battery_charge_info": {"sppower_battery_state_of_charge": 100},
             "sppower_battery_health_info": {"sppower_battery_cycle_count": 91, "sppower_battery_health": "Good",
                                             "sppower_battery_health_maximum_capacity": "99%"}},
            {"_name": "sppower_information", "AC Power": {"System Sleep Timer": 1}}],
         "SPBluetoothDataType": [
            {"controller_properties": {"controller_state": "attrib_on"},
             "device_connected": [
                {"Magic Mouse": {"device_address": "00:00", "device_batteryLevelMain": "40 %"}},
                {"AirPods": {"device_batteryLevelCase": "10%", "device_batteryLevelLeft": "80%", "device_batteryLevelRight": "70%"}},
                {"Speaker": {"device_minorType": "Speaker"}}],
             "device_not_connected": [{"Off": {"device_batteryLevelMain": "90%"}}]}]}
        """)
        #expect(report.batteryCapacity == 99)
        #expect(report.devices == [
            .init(name: "AirPods", percent: 70), .init(name: "Magic Mouse", percent: 40), .init(name: "Speaker", percent: nil),
        ])
    }

    /// A Mac without a battery, or with Bluetooth off, leaves whole parts out.
    @Test(arguments: ["{}", #"{"SPPowerDataType": [{"_name": "sppower_information"}], "SPBluetoothDataType": [{}]}"#,
                      #"{"SPPowerDataType": [{"sppower_battery_health_info": {"sppower_battery_health_maximum_capacity": "Unknown"}}]}"#])
    func missingPartsAreNotAnError(json: String) throws {
        let report = try report(json)
        #expect(report.batteryCapacity == nil)
        #expect(report.devices.isEmpty)
    }

    @Test func readsThisMac() async throws {
        let report = try await HardwareReport.read()
        #expect(report.batteryCapacity.map { (1...100).contains($0) } ?? true)
    }
}
