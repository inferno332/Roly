// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct WarningTests {
    private func height(of model: ProcessesModel) -> CGFloat {
        NSHostingView(rootView: StopResultBanner(model: model, request: .constant(nil)).frame(width: 400)).fittingSize.height
    }

    /// Every list of processes shows this banner, so none can leave a failed quit out.
    @Test func aFailedQuitIsShownUntilItIsDismissed() async {
        let model = ProcessesModel(scope: .panel)
        #expect(height(of: model) == 0)
        // A number that no process has.
        await model.stop(RunningProcess(pid: 999_999, owner: getuid(), cpu: 0, memory: 0, path: "/Applications/Gone.app/Contents/MacOS/Gone"), force: false)
        #expect(height(of: model) > 0)
        model.dismissResult()
        #expect(height(of: model) == 0)
    }

    /// A tool that did not quit is told about, also when a later one did.
    @Test func quittingSeveralToolsTellsAboutTheOneThatStayed() async throws {
        let tool = Process()
        tool.executableURL = URL(filePath: "/bin/sleep")
        tool.arguments = ["30"]
        try tool.run()
        defer { if tool.isRunning { tool.terminate() } }
        let model = ProcessesModel(scope: .panel)
        await model.quit([
            RunningProcess(pid: 999_999, owner: getuid(), cpu: 0, memory: 0, path: "/usr/local/bin/gone"),
            RunningProcess(pid: tool.processIdentifier, owner: getuid(), cpu: 0, memory: 0, path: "/bin/sleep"),
        ])
        guard case let .failed(message) = model.stopResult else { return #expect(Bool(false), "nothing told") }
        #expect(message.contains("gone"))
    }

    @Test func offlineIsNoConnection() {
        #expect(LiveModel.connectionName(isOnline: false, usesWiFi: true, usesEthernet: false) == nil)
        #expect(LiveModel.connectionName(isOnline: true, usesWiFi: true, usesEthernet: false) == "Wi-Fi")
        #expect(LiveModel.connectionName(isOnline: true, usesWiFi: false, usesEthernet: false) != nil)
    }

    /// The panel must not warn about a disk or memory that the advice next to it calls healthy.
    @Test func theCardsAgreeWithTheAdvice() {
        let roomy = LiveMetrics.Usage(used: 3_600_000_000_000, total: 4_000_000_000_000)
        #expect(!HealthAdvice.isAlmostFull(roomy))
        #expect(MetricCards.warning(disk: roomy) == nil)
        #expect(MetricCards.warning(disk: .init(used: 480_000_000_000, total: 500_000_000_000)) != nil)
        #expect(MetricCards.warning(memory: .normal) == nil)
        #expect(MetricCards.warning(memory: .warning) != nil)
    }

    @Test func aFailedEjectNamesTheDrive() async {
        let volume = MountedVolume(url: URL(filePath: "/Volumes/RolyTests-\(UUID().uuidString)"), name: "Backup", free: 0, total: 1, isEjectable: true)
        let tools = ToolsModel()
        await tools.eject(MountedDrive(volumes: [volume]))
        #expect(tools.error?.contains("Backup") == true)
    }

    @Test func aPartlyTickedGroupIsNotReadAsUnticked() {
        #expect(Set([GroupSelection.none, .some, .all].map(LedgerCheckbox.spoken)).count == 3)
    }
}
