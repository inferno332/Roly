// SPDX-License-Identifier: GPL-3.0-or-later
import Testing
@testable import Roly

struct CottonSheetModeTests {
    /// The button that slides the table back follows this. It must not go away together with the stage.
    @Test func anExpandedTableCanAlwaysSlideBack() {
        #expect(!CottonSheetMode.expandedTable.layout(for: 1000).showsStage)
        #expect(CottonSheetMode.hasRoomForStage(in: 1000))
        for width in stride(from: 860.0, through: 1800, by: 10) where CottonSheetMode.expandedTable.layout(for: width).showsStage {
            #expect(CottonSheetMode.hasRoomForStage(in: width))
        }
    }

    @Test func theSmallestWindowHasNoRoomForAStage() {
        #expect(!CottonSheetMode.hasRoomForStage(in: 860))
    }
}
