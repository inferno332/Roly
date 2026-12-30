// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

/// What a program does, at the top of the popover about it.
struct ProgramNoteText: View {
    let note: ProgramNote

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.purpose)
            if let detail = note.detail { Text(detail).foregroundStyle(Color.mutedInk) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
