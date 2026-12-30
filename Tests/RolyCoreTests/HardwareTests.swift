// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Foundation
import Testing
@testable import RolyCore

@Suite struct HardwareTests {
    @Test func readsEveryNumberFormat() {
        #expect(SensorKey.value([0, 0, 0x2A, 0x42], type: "flt ") == 42.5)
        #expect(SensorKey.value([0x2A, 0x80], type: "sp78") == 42.5)
        #expect(SensorKey.value([0xFF, 0x00], type: "sp78") == -1)
        #expect(SensorKey.value([0x1F, 0x40], type: "fpe2") == 2000)
        #expect(SensorKey.value([0, 0, 0x80, 0x7F], type: "flt ") == nil)
        #expect(SensorKey.value([1], type: "sp78") == nil)
        #expect(SensorKey.value([143, 51], type: "ui16", isIntel: false) == 13_199)
        #expect(SensorKey.value([51, 143], type: "ui16", isIntel: true) == 13_199)
        #expect(SensorKey.value([0x18, 0xFC], type: "si16", isIntel: false) == -1000)
        #expect(SensorKey.value([1, 2], type: "ch8*") == nil)
    }

    @Test func averagesPowerOverTheLastSeconds() {
        var power = RecentAverage(window: 10)
        #expect(power.add(10, at: 0) == 10)
        #expect(power.add(20, at: 2) == 15)
        #expect(power.add(40, at: 11) == 30)
        #expect(power.add(nil, at: 12) == nil)
        #expect(power.add(8, at: 13) == 8)
    }

    @Test func batteryPowerFollowsTheCable() {
        #expect(BatteryPower.signed(30, reported: 28, isPluggedIn: true) == 30)
        // The report still says "charging" for up to a minute after unplugging.
        #expect(BatteryPower.signed(12, reported: 28, isPluggedIn: false) == -12)
        // A weak charger can leave the battery draining.
        #expect(BatteryPower.signed(5, reported: -4, isPluggedIn: true) == -5)
        #expect(BatteryPower.signed(nil, reported: -4, isPluggedIn: false) == -4)
    }

    @Test func forgetsTheReportFromBeforeTheCableChanged() {
        var report = BatteryReport()
        func changed(_ isPluggedIn: Bool, _ reported: Double, at time: TimeInterval) -> Bool {
            report.cableChanged(isPluggedIn: isPluggedIn, reported: reported, at: time)
        }
        #expect(!changed(false, -8, at: 0) && report.current(-8, at: 0) == -8)
        #expect(changed(true, -8, at: 2) && report.current(-8, at: 2) == nil)
        #expect(!changed(true, 30, at: 20) && report.current(30, at: 20) == 30)
        // The same value may come again later.
        #expect(report.current(-8, at: 22) == -8)
        #expect(changed(false, 30, at: 30) && report.current(30, at: 89) == nil && report.current(30, at: 90) == 30)
    }

    @Test func sensorNamesDependOnTheProcessor() {
        #expect(SensorKey.kind(of: "Tp01", isIntel: false) == .cpu)
        #expect(SensorKey.kind(of: "Tg05", isIntel: false) == .gpu)
        #expect(SensorKey.kind(of: "TC0D", isIntel: false) == nil)
        #expect(SensorKey.kind(of: "Tp0P", isIntel: true) == nil)
        #expect(SensorKey.kind(of: "TC0D", isIntel: true) == .cpu)
        #expect(SensorKey.kind(of: "TC0P", isIntel: true) == nil)
        #expect(SensorKey.kind(of: "TG0D", isIntel: true) == .gpu)
    }

    @Test func shortensChipNames() {
        #expect(ChipName.short("Apple M2 Pro") == "M2 Pro")
        #expect(ChipName.short("Intel(R) Core(TM) i7-8750H CPU @ 2.20GHz") == "Intel Core i7-8750H")
    }

    @Test func makesNoRateAcrossSleep() {
        #expect(SampleGap.seconds(.seconds(2)) == 2)
        #expect(SampleGap.seconds(.seconds(3600)) == nil)
        #expect(SampleGap.seconds(.milliseconds(5)) == nil)
        #expect(SampleGap.seconds(.seconds(-1)) == nil)
    }

    /// The byte counter has 32 bits. It also goes back when an adapter is plugged in again, and that is no traffic.
    @Test func anAdapterThatStartsAgainMakesNoPeak() {
        let last = TrafficCounter(bytes: 3_000_000_000, packets: 2_500_000)
        #expect(TrafficCounter(bytes: 3_000_001_000, packets: 2_500_001).bytes(since: last) == 1000)
        #expect(TrafficCounter(bytes: 4_000, packets: 12).bytes(since: last) == 0)
        #expect(TrafficCounter(bytes: 0, packets: 0).bytes(since: last) == 0)
        // A true overflow: the packets went on.
        let full = TrafficCounter(bytes: .max - 999, packets: 3_000_000)
        #expect(TrafficCounter(bytes: 5_000, packets: 3_000_004).bytes(since: full) == 6_000)
        #expect(full.bytes(since: full) == 0)
    }
}

@Suite struct DeviceSymbolTests {
    @Test func picksTheSymbolOfEachKind() {
        let expected = [
            "Khoa’s AirPods Pro": "airpodspro", "AirPods Max": "airpodsmax", "AirPods": "airpods", "Beats Studio": "headphones",
            "Magic Mouse": "magicmouse", "MX Master Mouse": "computermouse", "Magic Trackpad": "rectangle.and.hand.point.up.left",
            "Magic Keyboard with Touch ID": "keyboard", "iPhone": "iphone", "Apple Watch": "applewatch",
            "DualSense Wireless Controller": "gamecontroller", "Siri Remote": "av.remote", "Speaker X": "dot.radiowaves.left.and.right",
        ]
        for (device, symbol) in expected { #expect(DeviceSymbol.name(for: device) == symbol, "\(device)") }
    }

    @Test func everySymbolExists() {
        for name in ["airpodsmax", "airpodspro", "airpods", "headphones", "magicmouse", "computermouse", "keyboard",
                     "rectangle.and.hand.point.up.left", "iphone", "ipad", "applewatch", "gamecontroller", "av.remote",
                     "dot.radiowaves.left.and.right"] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }
}

@Suite struct SensorHistoryTests {
    @Test func peakForgetsOldReadings() {
        var peak = RecentPeak(window: 300)
        #expect(peak.add(80, at: 0) == 80)
        #expect(peak.add(60, at: 200) == 80)
        #expect(peak.add(55, at: 301) == 60)
    }

    /// What the Mac has differs, so this only checks that nothing else is read.
    @Test func theMenuBarReadsOnlyWhatItShows() {
        var sampler = DetailSampler()
        let fan = sampler.sampleSensors(for: [.fan]), heat = sampler.sampleSensors(for: [.temperature])
        #expect(fan.cpuTemperature == nil && fan.battery == nil)
        #expect(heat.fans.isEmpty && heat.battery == nil)
    }

    /// The second time a key is read, its size and type are known already.
    @Test func aSensorReadsTheSameAgain() {
        guard let sensors = SensorReader(), let first = sensors.cpuTemperature else { return }
        for _ in 0..<3 {
            let next = sensors.cpuTemperature
            #expect(next.map { abs($0 - first) < 40 } == true)
        }
    }

    @Test func aLoadIsNotAnAverageOverAPause() async throws {
        var sampler = LiveSampler()
        _ = sampler.sample(for: [.network])
        try await Task.sleep(for: .milliseconds(300))
        sampler.forgetLastSample()
        let first = sampler.sample(for: [.network])
        #expect(first.cpuPercent == nil && first.network == nil)
    }

    @Test func wifiSignalIsJudgedByStrength() {
        #expect(WiFiSignal(dBm: -45) == .strong)
        #expect(WiFiSignal(dBm: -65) == .fair)
        #expect(WiFiSignal(dBm: -85) == .weak)
    }
}
