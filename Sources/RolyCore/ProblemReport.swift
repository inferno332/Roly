// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The page to report a problem on, with what is always asked first filled in. The user reads and sends it in the browser.
/// It names the kind of Mac and the versions only: no paths, no names and nothing that tells one Mac from another.
public enum ProblemReport {
    public static func page(
        version: String, build: String, system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        model: String = MacModel.identifier, language: String? = Locale.current.language.languageCode?.identifier
    ) -> URL {
        let macOS = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
        // In English, so that whoever answers can read it.
        let text = """
        **What happened?**


        **What did you do right before?**


        ---
        Roly \(version) (\(build)), macOS \(macOS), \(model), language \(language ?? "?")
        """
        return URL(string: "https://github.com/inferno332/Roly/issues/new")!.appending(queryItems: [.init(name: "body", value: text)])
    }
}
