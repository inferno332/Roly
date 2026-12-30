// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct DiskPartsSectionTests {
    private let data = StartupDiskParts.Part(id: "disk3s5", kind: .data, size: 270_000_000_000)
    private let system = StartupDiskParts.Part(id: "disk3s1", kind: .system, size: 26_000_000_000)

    private func section(purgeable: Int64, snapshots: Int?) -> DiskPartsSection {
        DiskPartsSection(disk: StartupDiskParts(parts: [data, system]), purgeable: purgeable, snapshots: snapshots)
    }

    @Test func onlyTheDataTellsWhatMacOSClears() {
        let section = section(purgeable: 20_000_000_000, snapshots: 3)
        #expect(section.notes(on: data).count == 2)
        #expect(section.notes(on: data)[0].contains("20 GB"))
        #expect(section.notes(on: system).isEmpty)
    }

    @Test func nothingIsSaidWithoutSnapshotsOrPurgeableSpace() {
        #expect(section(purgeable: 0, snapshots: 0).notes(on: data).isEmpty)
        #expect(section(purgeable: 50_000_000, snapshots: nil).notes(on: data).isEmpty)
        // More than there is cannot be true.
        #expect(section(purgeable: 280_000_000_000, snapshots: nil).notes(on: data).isEmpty)
    }

    /// The long sentences wrap in the smallest window instead of being cut.
    @Test func theNotesGetRoom() {
        func height(_ view: some View) -> CGFloat { NSHostingView(rootView: view.frame(width: 420)).fittingSize.height }
        #expect(height(section(purgeable: 20_000_000_000, snapshots: 3)) > height(section(purgeable: 0, snapshots: nil)))
    }
}
