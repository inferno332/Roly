// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct ShortcutRecorderTests {
    private func press(_ key: String, code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
    }

    @Test(arguments: [(" ", 49), ("\r", 36)] as [(String, UInt16)])
    func theKeyboardStartsARecording(key: String, code: UInt16) throws {
        let view = ShortcutRecorder.RecorderView()
        var recorded: [KeyShortcut] = []
        view.onRecord = { recorded.append($0) }
        view.keyDown(with: try press(key, code: code))
        #expect(recorded.isEmpty)
        view.keyDown(with: try press("k", code: 40, [.command, .option]))
        #expect(recorded.map(\.display) == ["⌥⌘K"])
    }

    /// Our own shortcuts are off exactly while a recording runs, and on again before the new one is set.
    @Test func tellsWhenARecordingStartsAndEnds() throws {
        let view = ShortcutRecorder.RecorderView()
        var events: [String] = []
        view.onRecordingChange = { events.append($0 ? "start" : "end") }
        view.onRecord = { _ in events.append("record") }
        view.keyDown(with: try press(" ", code: 49))
        view.keyDown(with: try press("k", code: 40, [.command, .option]))
        #expect(events == ["start", "end", "record"])

        events = []
        view.keyDown(with: try press(" ", code: 49))
        view.keyDown(with: try press("\u{1B}", code: 53))
        #expect(events == ["start", "end"])
    }

    @Test func aRecordingEndsWithItsWindow() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let view = ShortcutRecorder.RecorderView()
        window.contentView?.addSubview(view)
        var isRecording = false
        view.onRecordingChange = { isRecording = $0 }
        view.keyDown(with: try press(" ", code: 49))
        #expect(isRecording)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(!isRecording)
    }
}
