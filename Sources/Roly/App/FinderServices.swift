// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// What Roly adds to the Services menu of Finder. Both only show what was selected, as a drop on the Dock icon does.
/// `scripts/build-app.sh` names them in the Info.plist, and `Localization/ServicesMenu.xcstrings` has their titles.
@MainActor
final class FinderServices: NSObject {
    private let open: @MainActor ([URL]) -> Void

    init(open: @escaping @MainActor ([URL]) -> Void) { self.open = open }

    @objc func uninstallWithRoly(_ pasteboard: NSPasteboard, userData _: String, error _: AutoreleasingUnsafeMutablePointer<NSString>) {
        show(Self.files(on: pasteboard).filter(Self.isApp))
    }

    @objc func showInRolyDiskUsage(_ pasteboard: NSPasteboard, userData _: String, error _: AutoreleasingUnsafeMutablePointer<NSString>) {
        show(Self.files(on: pasteboard).filter { !Self.isApp($0) && Self.isFolder($0) })
    }

    private func show(_ urls: [URL]) { if !urls.isEmpty { open(urls) } }

    private static func isApp(_ url: URL) -> Bool { url.pathExtension.lowercased() == "app" }
    private static func isFolder(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }

    /// The files on this Mac and its drives. A web address, or a file on a server that is not connected, is left out.
    static func files(on pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        // Finder can name a file by its number instead of its path.
        return urls.compactMap { ($0 as NSURL).filePathURL }.filter { ["", "localhost"].contains($0.host() ?? "") }
    }
}
