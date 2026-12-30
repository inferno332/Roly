// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What Roly asks when it starts, one after the other: whether to copy it to the Applications folder, then a sheet of its
/// own, then the question of Sparkle whether it may check for updates.
@MainActor @Observable
final class StartQuestions {
    enum Sheet: Identifiable {
        case welcome, access
        var id: Self { self }
    }

    static let shared = StartQuestions { Updater.shared.start() }
    static let welcomeKey = "welcomeShown"

    /// Shown in the main window.
    var sheet: Sheet?
    @ObservationIgnored private var isOfferAnswered = false
    /// Nil until the main window is open.
    @ObservationIgnored private var needsAccess: Bool?
    @ObservationIgnored private var hasAsked = false
    private let defaults: UserDefaults
    private let patience: Duration
    private let startUpdates: () -> Void

    init(defaults: UserDefaults = .standard, patience: Duration = .seconds(5), startUpdates: @escaping () -> Void) {
        (self.defaults, self.patience, self.startUpdates) = (defaults, patience, startUpdates)
    }

    /// Asks once for each launch, not each time the window opens again.
    func windowOpened(needsAccess: Bool) {
        self.needsAccess = needsAccess
        askNext()
    }

    /// The question about the Applications folder is answered, or there was no reason for it.
    /// `opensWindow` is false at login, when only the menu bar item appears and a sheet would wait for days.
    func offerAnswered(opensWindow: Bool) {
        isOfferAnswered = true
        askNext()
        guard opensWindow else { return startUpdates() }
        guard needsAccess == nil else { return }
        Task {
            try? await Task.sleep(for: patience)
            // Updates must not depend on a window that never came.
            if needsAccess == nil { startUpdates() }
        }
    }

    func sheetClosed() { startUpdates() }

    private func askNext() {
        guard isOfferAnswered, !hasAsked, let needsAccess else { return }
        hasAsked = true
        // The welcome covers the access as well.
        let isFirstStart = !defaults.bool(forKey: Self.welcomeKey)
        defaults.set(true, forKey: Self.welcomeKey)
        sheet = isFirstStart ? .welcome : needsAccess ? .access : nil
        if sheet == nil { startUpdates() }
    }
}
