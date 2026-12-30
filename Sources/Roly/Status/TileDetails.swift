// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

/// Makes a flat editorial ledger cell clickable to open detailed readings without lifting it
/// out of the 1 pt ruled grid.
struct TileButton<Label: View, Details: View>: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var onOpen: () -> Void = {}
    @ViewBuilder let label: Label
    @ViewBuilder let details: Details
    @State private var isOpen = false
    @State private var isHovered = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            isOpen.toggle()
            if isOpen { onOpen() }
        } label: {
            label
                .background(isHovered || isOpen ? Surface.ink(scheme).opacity(0.05) : Color.clear)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Surface.muted(scheme).opacity(isHovered || isOpen || DisplayContrast.shared.isIncreased ? 0.95 : 0.34))
                        .padding(.trailing, 8)
                        .padding(.bottom, 6)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(FocusablePlainButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityHint("Shows details")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title).font(.headline)
                    Spacer(minLength: 8)
                    if let actionTitle, let action {
                        Button(actionTitle) {
                            isOpen = false
                            action()
                        }
                        .ledgerGhostButton(compact: true)
                    }
                }
                details
            }
            .padding(16)
            .frame(width: 320, alignment: .leading)
            .paperPopover()
        }
    }
}

struct DetailRow: View {
    let name: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

struct MemoryDetails: View {
    let memory: DetailMetrics.Memory

    var body: some View {
        TrendChart(series: .memory, color: .softRose, full: 100) { "\(Int($0.rounded()))%" }
        SegmentBar(segments: [
            .init(name: String(localized: "Apps"), value: memory.app, color: .softRose),
            .init(name: String(localized: "System"), value: memory.wired, color: .softRose.opacity(0.7)),
            .init(name: String(localized: "Compressed"), value: memory.compressed, color: .softRose.opacity(0.45)),
            .init(name: String(localized: "Cached files"), value: memory.cached, color: .softRose.opacity(0.25)),
            .init(name: String(localized: "Free"), value: memory.free, color: .primary.opacity(0.1)),
        ], format: memoryBytes)
        Divider()
        DetailRow(name: String(localized: "Used"), value: memoryBytes(memory.used))
        DetailRow(name: String(localized: "Total"), value: memoryBytes(memory.total))
        DetailRow(name: String(localized: "Swap on disk"), value: memoryBytes(memory.swapUsed))
    }
}

struct StorageDetails: View {
    let disk: LiveMetrics.Usage
    @State private var snapshots: Int?
    @State private var hasChecked = false
    @State private var drives: [MountedDrive] = []

    var body: some View {
        FillBar(value: disk.percent / 100, color: .softTeal)
        DetailRow(name: String(localized: "Used"), value: bytes(disk.used))
        DetailRow(name: String(localized: "Free"), value: bytes(disk.free))
        DetailRow(name: String(localized: "Of that, cleared by macOS when needed"), value: bytes(disk.purgeable))
        DetailRow(name: String(localized: "Total"), value: bytes(disk.total))
        Divider()
        DetailRow(name: String(localized: "Time Machine snapshots"), value: snapshots.map { $0.formatted() } ?? (hasChecked ? "–" : "…"))
            .task {
                snapshots = await LocalSnapshots.count()
                hasChecked = true
            }
            .task { drives = await ConnectedDrives.connected() }
        ConnectedDrives(drives: $drives)
    }
}

private struct ConnectedDrives: View {
    @Binding var drives: [MountedDrive]
    @State private var error: String?

    var body: some View {
        if !drives.isEmpty {
            Divider()
            ForEach(drives) { drive in
                HStack {
                    VStack {
                        ForEach(drive.volumes) { volume in
                            DetailRow(name: volume.name, value: volume.isReadOnly
                                ? String(localized: "\(bytes(volume.total)), read-only")
                                : String(localized: "\(bytes(volume.free)) free of \(bytes(volume.total))"))
                        }
                    }
                    if drive.volumes.contains(where: \.isEjectable) {
                        Button("Eject", systemImage: "eject.fill") { eject(drive) }
                            .labelStyle(.iconOnly).ledgerGhostButton(compact: true).help("Eject \(drive.name)")
                            .accessibilityLabel("Eject \(drive.name)")
                    }
                }
            }
            if let error { ErrorBanner(message: error, showsFrame: false).fixedSize(horizontal: false, vertical: true) }
        }
    }

    /// A network drive that does not answer can hold this up for a minute, so it stays off the main thread.
    static func connected() async -> [MountedDrive] {
        await Task.detached { MountedDrive.group(MountedVolume.others().filter { $0.total > 0 }) }.value
    }

    private func eject(_ drive: MountedDrive) {
        Task {
            do {
                // Waits for pending writes, so it runs off the main thread.
                try await ToolsModel.unmount(drive)
                error = nil
            } catch { self.error = ToolsModel.ejectFailure(drive, error) }
            drives = await Self.connected()
        }
    }
}

struct BatteryDetails: View {
    let battery: LiveMetrics.Battery
    let details: DetailMetrics.Battery?
    let capacity: Int?

    var body: some View {
        TrendChart(series: .power, color: .softGreen, title: String(localized: "Used by the Mac"), format: watts)
        DetailRow(name: String(localized: "Charge"), value: "\(battery.percent)%")
        DetailRow(name: String(localized: "Status"), value: state)
        if let capacity { DetailRow(name: String(localized: "Health"), value: "\(capacity)%") }
        if let condition = details?.condition { DetailRow(name: String(localized: "Condition"), value: condition.text) }
        if let cycles = details?.cycles { DetailRow(name: String(localized: "Charge cycles"), value: cycles.formatted()) }
        if let heat = details?.temperature { DetailRow(name: String(localized: "Temperature"), value: Temperature.text(heat)) }
        if let volts = details?.voltage { DetailRow(name: String(localized: "Voltage"), value: String(localized: "\(volts.formatted(.number.precision(.fractionLength(2)))) V")) }
        DetailRow(name: String(localized: "Low Power Mode"), value: ProcessInfo.processInfo.isLowPowerModeEnabled ? String(localized: "On") : String(localized: "Off"))
        if let minutes = details?.minutesLeft, !battery.isFull {
            DetailRow(name: battery.isCharging ? String(localized: "Time until full") : String(localized: "Time left"), value: duration(minutes))
        }
        Divider()
        if let power = details?.inputWatts { DetailRow(name: String(localized: "From the charger"), value: watts(power)) }
        if let power = details?.chargerWatts { DetailRow(name: String(localized: "Charger can give"), value: watts(Double(power))) }
        if let power = details?.watts {
            DetailRow(name: power >= 0 ? String(localized: "Into the battery") : String(localized: "Out of the battery"), value: watts(abs(power)))
        }
        if let power = details?.systemWatts { DetailRow(name: String(localized: "Used by the Mac"), value: watts(power)) }
    }
    private var state: String {
        if battery.isFull || (battery.isPluggedIn && battery.percent == 100) { return String(localized: "Full") }
        if battery.isCharging { return String(localized: "Charging") }
        return battery.isPluggedIn ? String(localized: "Plugged in, not charging") : String(localized: "On battery")
    }
}

/// Keyboards, mice, headphones and phones that are connected, with their charge when they report it.
struct AccessoryDetails: View {
    /// From when the page opened. It also knows devices that the registry does not.
    let devices: [HardwareReport.Device]
    @State private var registry: [Accessory] = []

    var body: some View {
        let charged = Accessories.merge(devices: devices, registry: registry)
        let silent = devices.filter { device in !charged.contains { $0.name.lowercased() == device.name.lowercased() } }
        Text("Connected devices").font(.callout.weight(.semibold))
            // A walk over the registry takes a few milliseconds, so it runs each time this opens.
            .task { registry = await Task.detached { Accessories.read() }.value }
        ForEach(charged) { DetailRow(name: $0.name, value: "\($0.percent)%") }
        ForEach(Array(silent.enumerated()), id: \.offset) { DetailRow(name: $1.name, value: "–") }
        if charged.isEmpty, silent.isEmpty {
            Text("No connected accessory reports its charge.").font(.callout).foregroundStyle(Color.mutedInk)
        }
    }
}

func watts(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...(value < 10 ? 1 : 0)))) + " W" }

func duration(_ minutes: Int) -> String {
    minutes < 60 ? String(localized: "\(minutes) min") : String(localized: "\(minutes / 60) hr \(minutes % 60) min")
}

private extension BatteryCondition {
    var text: String {
        switch self {
        case .normal: String(localized: "Normal")
        case .serviceRecommended: String(localized: "Service recommended")
        }
    }
}
