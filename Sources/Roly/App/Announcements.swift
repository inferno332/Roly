// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

/// What VoiceOver says when work ends, once, whichever page is open.
struct Announcements: ViewModifier {
    let clean: CleanModel
    let apps: AppsModel
    let disk: DiskModel
    let updates: UpdatesModel
    let maintenance: MaintenanceModel
    let startup: StartupModel
    let processes: ProcessesModel
    @Environment(ToolsModel.self) private var tools
    @Environment(HistoryStore.self) private var history

    func body(content: Content) -> some View {
        content
            .background { scans }
            .background { moves }
            .background { problems }
    }

    private var scans: some View {
        Color.clear
            .announces(end: clean.isScanning) {
                clean.isStopped ? String(localized: "Stopped, found \(bytes(clean.totalSize))") : String(localized: "Found \(bytes(clean.totalSize))")
            }
            .announces(end: disk.isScanning) { disk.report.map { String(localized: "Found \(bytes($0.totalSize))") } }
            .announces(end: updates.isChecking) { updates.isEverythingCurrent ? String(localized: "Everything is up to date") : Page.updates.title + ": \(updates.pendingCount)" }
            .announces(end: updates.batch != nil) { String(localized: "The updates are done") }
            .announces(tools.speed.map(Self.spoken))
            .onChange(of: maintenance.outcomes) { before, now in
                for (task, outcome) in now where outcome != before[task] {
                    if let message = Self.spoken(outcome, of: task) { Announcer.say(message) }
                }
            }
    }

    private var moves: some View {
        Color.clear
            .announces(clean.result.map(Self.spoken))
            .announces(apps.result.map(Self.spoken))
            .announces(disk.result.map(Self.spoken))
            .announces(maintenance.finds.result.map(Self.spoken))
            .announces(processes.stopResult?.spoken)
            .announces(history.restored.isEmpty ? nil : String(localized: "Restored \(history.restored.count) items"))
            .announces(history.failures.isEmpty ? nil : String(localized: "\(history.failures.count) items could not be restored"))
    }

    private var problems: some View {
        Color.clear
            .announces(clean.warnings.last)
            .announces(apps.message)
            .announces(disk.error)
            .announces(updates.problem)
            .announces(startup.error)
            .announces(processes.error)
            .announces(tools.error)
            .announces(history.error)
    }

    static func spoken(_ result: RemovalResult) -> String {
        let moved = String(localized: "Moved \(result.moved.count) items (\(bytes(result.movedSize))) to the Trash")
        return result.failures.isEmpty ? moved : moved + ". " + String(localized: "\(result.failures.count) items could not be moved")
    }

    static func spoken(_ outcome: MaintenanceModel.Outcome, of task: MaintenanceTask) -> String? {
        switch outcome {
        case .running: nil
        case .done: "\(task.title): " + String(localized: "Done")
        case .wasNotRunning: "\(task.title): " + String(localized: "Was not running, nothing to do")
        case .failed: "\(task.title): " + String(localized: "Could not complete this task right now.")
        }
    }

    static func spoken(_ record: SpeedRecord) -> String {
        func megabits(_ value: Double) -> String { (value / 1_000_000).formatted(.number.precision(.fractionLength(0...1))) + " Mbps" }
        return String(localized: "Download \(megabits(record.result.download))") + ", " + String(localized: "Upload \(megabits(record.result.upload))")
    }
}
