// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

extension NSApplication {
    /// False while the window is closed, minimised or fully covered, when nobody sees new values.
    var isWindowVisible: Bool { windows.contains { $0.canBecomeMain && $0.occlusionState.contains(.visible) } }
}
