// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

@MainActor @Observable
final class StatusModel {
    private(set) var hardware: HardwareReport?
    private(set) var error: String?
    private(set) var isLoading = false

    /// Starts a program, so it runs on request and never on a timer.
    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            hardware = try await HardwareReport.read()
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
