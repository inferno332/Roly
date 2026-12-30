// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

/// What each app may use, put together from the lists that System Settings keeps apart. Only shown: changes are made there.
struct PermissionsSection: View {
    @State private var report: PermissionReport?
    @State private var hasRead = false
    @State private var isOpen = false
    @Environment(AccessModel.self) private var access
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LedgerSectionHeader(title: String(localized: "Privacy"), detail: report.map { "\($0.apps.count)" })
            ToolCard(title: String(localized: "App Permissions"), note: note, symbol: "hand.raised", color: .softGreen) {
                if access.status == .denied {
                    Button("Allow…") { openURL(FullDiskAccess.settingsURL) }.ledgerButton()
                } else if report != nil {
                    Button(isOpen ? "Hide" : "Show") { withMotion(Motion.settle) { isOpen.toggle() } }.ledgerButton()
                } else if hasRead {
                    Button("Open System Settings") { openURL(Permission.allSettingsURL) }.ledgerButton()
                }
            } content: {
                if isOpen, let report { PermissionList(report: report).transition(.unfold) }
            }
        }
        // Runs again once Full Disk Access is on.
        .task(id: access.status) { await read() }
        // Back from System Settings, where something may have been changed.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await read() } }
    }

    private func read() async {
        report = await PermissionReport.read()
        hasRead = true
    }

    private var note: String {
        if access.status == .denied { return String(localized: "Roly needs Full Disk Access to show what each app may use.") }
        if hasRead, report == nil { return String(localized: "This version of macOS does not let Roly read what each app may use.") }
        return String(localized: "What each app may use, as set in System Settings. Roly only reads it, and only on this Mac.")
    }
}

struct PermissionList: View {
    let report: PermissionReport
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                explanation(report.isPartial
                    ? String(localized: "This version of macOS does not let Roly read which apps may use the camera, microphone, location, contacts, photos or files. Look in System Settings for those.")
                    : String(localized: "macOS does not let Roly read which apps may use your location. Look in System Settings for that."))
                Button("Open System Settings") { openURL(Permission.allSettingsURL) }.ledgerGhostButton()
            }
            .padding(.bottom, 8)
            ForEach(report.apps) { PermissionRow(entry: $0, isGone: false) }
            if !report.gone.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("App not found")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Surface.ink(scheme))
                    explanation(String(localized: "Probably left behind by apps you removed. If you install one again, it may use these without asking."))
                }
                .padding(.top, 14)
                .padding(.bottom, 8)
                ForEach(report.gone) { PermissionRow(entry: $0, isGone: true) }
            }
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Surface.muted(scheme))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PermissionRow: View {
    let entry: PermissionReport.Entry
    /// System Settings does not list an app that is gone, so there is nothing to open.
    let isGone: Bool
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            AppIcon(url: isGone ? nil : URL(filePath: entry.id), fallback: "questionmark.app.dashed", size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Surface.ink(scheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(entry.permissions.titles)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Surface.muted(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if !isGone {
                Menu { menu } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22).contentShape(.rect) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    .frame(width: 22)
                    .accessibilityLabel("Actions for \(entry.name)")
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .overlay(alignment: .top) { Rectangle().fill(Surface.hairline(scheme)).frame(height: 1) }
        .contentShape(.rect)
        .contextMenu { if !isGone { menu } }
        .help(entry.id)
    }

    private var menu: some View {
        Section("Change in System Settings") {
            ForEach(entry.permissions, id: \.self) { permission in
                Button(permission.title) { openURL(permission.settingsURL) }
            }
        }
    }
}
