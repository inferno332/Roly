// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

/// Edge-to-edge 2-column ruled metrics grid for the menu bar HUD (zero floating cards).
struct MetricCards: View {
    @Environment(LiveModel.self) private var live
    @Environment(\.colorScheme) private var scheme
    let open: (Page) -> Void

    private enum Cell: Identifiable {
        case cpu(Double)
        case memory(LiveMetrics.Usage)
        case disk(LiveMetrics.Usage)
        case gpu(Double)

        var id: String {
            switch self {
            case .cpu: "cpu"
            case .memory: "memory"
            case .disk: "disk"
            case .gpu: "gpu"
            }
        }
    }

    var body: some View {
        let rows = self.rows
        let rule = Surface.hairline(scheme)

        VStack(spacing: 0) {
            ForEach(rows) { row in
                rowView(row, rule: rule)
                    .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 1) }
            }

            if live.metrics?.network != nil || live.metrics?.battery != nil {
                telemetryStrip
                    .overlay(alignment: .bottom) { Rectangle().fill(rule).frame(height: 1) }
            }
        }
    }

    private struct Row: Identifiable {
        let id: Int
        let left: Cell
        let right: Cell?
    }

    private var rows: [Row] {
        let cells = availableCells
        return stride(from: 0, to: cells.count, by: 2).map { index in
            let next = index + 1
            return Row(id: index, left: cells[index], right: next < cells.count ? cells[next] : nil)
        }
    }

    private func rowView(_ row: Row, rule: Color) -> some View {
        HStack(spacing: 0) {
            cellView(row.left)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            if let right = row.right {
                Rectangle().fill(rule).frame(width: 1)
                cellView(right)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var availableCells: [Cell] {
        guard let metrics = live.metrics else { return [] }
        var result: [Cell] = []
        if let cpu = metrics.cpuPercent { result.append(.cpu(cpu)) }
        if let memory = metrics.memory { result.append(.memory(memory)) }
        if let disk = metrics.disk { result.append(.disk(disk)) }
        if let gpu = metrics.gpuPercent { result.append(.gpu(gpu)) }
        return result
    }

    @ViewBuilder private func cellView(_ cell: Cell) -> some View {
        switch cell {
        case .cpu(let cpu):
            link(.processes) {
                MetricCard(title: "CPU", symbol: "cpu", color: .softBlue, percent: cpu,
                           detail: String(localized: "\(ProcessInfo.processInfo.processorCount) cores"), warning: Self.warning(load: cpu))
            }
        case .gpu(let gpu):
            link(.status) {
                MetricCard(title: "GPU", symbol: "display", color: .softViolet, percent: gpu, detail: String(localized: "Graphics"),
                           warning: Self.warning(load: gpu))
            }
        case .memory(let memory):
            link(.processes, note: memoryNote) {
                MetricCard(title: String(localized: "Memory"), symbol: "memorychip", color: .softRose, percent: memory.percent,
                           detail: "\(memoryBytes(memory.used)) / \(memoryBytes(memory.total))", warning: Self.warning(memory: live.memoryPressure))
            }
        case .disk(let disk):
            link(.disk) {
                MetricCard(title: String(localized: "Disk"), symbol: "internaldrive", color: .softTeal, percent: disk.percent,
                           detail: String(localized: "\(capacityBytes(disk.free)) left"), warning: Self.warning(disk: disk))
            }
        }
    }

    // The limits of `HealthAdvice`, so a card never warns beside a page that says all is well.
    static func warning(load percent: Double) -> String? { percent >= 85 ? String(localized: "High load") : nil }
    static func warning(disk: LiveMetrics.Usage) -> String? { HealthAdvice.isAlmostFull(disk) ? String(localized: "Almost full") : nil }
    static func warning(memory pressure: DetailMetrics.Pressure) -> String? {
        switch pressure {
        case .normal: nil
        case .warning: String(localized: "Tight")
        case .critical: String(localized: "Overloaded")
        }
    }

    /// Compact 1-line network + battery strip replacing a 3rd metric row so the popover fits comfortably on 13"/14" screens.
    private var telemetryStrip: some View {
        let ink = Surface.ink(scheme)
        let muted = Surface.muted(scheme)
        let warn = Surface.warn(scheme)
        let net = live.metrics?.network
        let bat = live.metrics?.battery
        let isLowBattery = (bat.map { !$0.isCharging && !$0.isPluggedIn && $0.percent <= 15 }) ?? false

        return RuledMetricButton(action: { open(.status) }) {
            HStack(spacing: 10) {
                if let net {
                    HStack(spacing: 5) {
                        Text(verbatim: (live.connection ?? String(localized: "Offline")).uppercased())
                            .foregroundStyle(muted)
                        Text(verbatim: "↓ \(shortRate(net.bytesIn))")
                            .foregroundStyle(ink)
                            .accessibilityLabel("Download \(shortRate(net.bytesIn))")
                        Text(verbatim: "↑ \(shortRate(net.bytesOut))")
                            .foregroundStyle(muted)
                            .accessibilityLabel("Upload \(shortRate(net.bytesOut))")
                    }
                    .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let bat {
                    HStack(spacing: 4) {
                        Image(systemName: bat.isCharging ? "bolt.fill" : "battery.75percent")
                            .font(.system(size: 10, weight: .semibold))
                            .accessibilityLabel(bat.isCharging ? Text("Charging") : Text("Battery"))
                        Text(verbatim: "\(bat.percent)%")
                    }
                    .foregroundStyle(isLowBattery ? warn : (bat.isCharging ? Surface.ok(scheme) : muted))
                }
            }
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .help(String(localized: "Open \(Page.status.title)"))
    }

    /// A cell leads to the page with more about it.
    private func link(_ page: Page, note: String? = nil, @ViewBuilder label: () -> some View) -> some View {
        RuledMetricButton(action: { open(page) }, label: label)
            .help([note, String(localized: "Open \(page.title)")].compactMap(\.self).joined(separator: "\n"))
    }

    private var memoryNote: String? {
        guard let memory = live.details?.memory else { return nil }
        let pressure = switch memory.pressure {
        case .normal: String(localized: "Normal")
        case .warning: String(localized: "Tight")
        case .critical: String(localized: "Overloaded")
        }
        return [String(localized: "Memory pressure: \(pressure)"), String(localized: "Swap on disk: \(memoryBytes(memory.swapUsed))")].joined(separator: "\n")
    }
}

private struct RuledMetricButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Content
    @State private var isHovered = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            label
                .background(isHovered ? Surface.ink(scheme).opacity(0.045) : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
