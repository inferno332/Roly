// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension RunningProcess {
    /// The program, and the script it runs: Yarn is `node` to the kernel, and pip is `python3.12`.
    var programs: [String] {
        guard Self.isInterpreter(name), let arguments = ProcessDetails.arguments(of: pid) else { return [path] }
        return [path] + Self.script(in: arguments)
    }

    private static func isInterpreter(_ name: String) -> Bool {
        name.lowercased().wholeMatch(of: /(node|bun|deno|python|ruby|bash|zsh|sh)[0-9.]*/) != nil
    }

    /// The script's path, and its name without version and extension: `yarn` for `releases/yarn-4.5.0.cjs`.
    static func script(in arguments: [String]) -> [String] {
        // npm writes its command over its arguments, as one text. A script or server that it started does not need the cache.
        let title = arguments.first?.split(separator: " ") ?? []
        if title.first == "npm" { return title.count > 1 && ["run", "run-script", "start", "test", "exec"].contains(title[1]) ? [] : ["npm"] }
        let rest = arguments.dropFirst()
        // `python -m pip` names a module.
        let module = rest.firstIndex(of: "-m").flatMap { $0 + 1 < arguments.endIndex ? arguments[$0 + 1] : nil }
        guard let script = module ?? rest.first(where: { !$0.hasPrefix("-") }) else { return [] }
        let name = (script as NSString).lastPathComponent
        return [script, String(name.prefixMatch(of: /[A-Za-z]+/)?.0 ?? name[...])]
    }
}
