// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct AccessoriesTests {
    @Test func freshReadingsWinAndOldOnesFillIn() {
        let merged = Accessories.merge(
            devices: [.init(name: "Magic Mouse", percent: 40), .init(name: "AirPods", percent: 80), .init(name: "No reading", percent: nil)],
            registry: [Accessory(name: "magic mouse", percent: 35)])
        #expect(merged == [Accessory(name: "magic mouse", percent: 35), Accessory(name: "AirPods", percent: 80)])
    }

    @Test func listsAtMostFiveDevices() {
        let registry = (1...8).map { Accessory(name: "Device \($0)", percent: 50) }
        #expect(Accessories.merge(devices: [], registry: registry).count == 5)
    }

    @Test func readingTheRegistryDoesNotCrash() {
        _ = Accessories.read()
    }
}
