// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Hides what follows secret-looking arguments before a command line is shown or copied.
public enum CommandLineRedaction {
    public static let hidden = "••••"
    private static let secretWords = ["token", "password", "passwd", "key", "secret", "auth", "cookie", "credential"]

    private static func isSecret(_ name: String) -> Bool {
        let lowered = name.lowercased()
        // Short words only on their own: "bypass" is no secret.
        return secretWords.contains { lowered.contains($0) }
            || lowered.split { !$0.isLetter }.contains { ["pass", "passphrase", "pwd"].contains($0) }
    }

    /// Secrets inside one argument: a header such as `Authorization: Bearer …`, the password
    /// in `scheme://user:password@host`, and `token=…` anywhere in a web address.
    private static func hidingParts(_ argument: String) -> String {
        if let header = argument.firstMatch(of: /(?:^|=)([A-Za-z0-9_-]+):(?!\/\/)\s*\S/), isSecret(String(header.1)) {
            return argument[..<header.1.endIndex] + ": " + hidden
        }
        return argument
            .replacing(/(['"])([A-Za-z0-9_-]+):\s*[^'"]+/) { isSecret(String($0.2)) ? "\($0.1)\($0.2): \(hidden)" : String($0.0) }
            .replacing(/(:\/\/[^\/\s:@]*:)[^\/\s]+@/) { $0.1 + hidden + "@" }
            .replacing(/([?&])([^=&\s]+)=([^&\s]+)/) { isSecret(String($0.2)) ? "\($0.1)\($0.2)=\(hidden)" : String($0.0) }
    }

    /// The words of a script passed as one argument, as in `sh -c "tool --token …"`.
    private static func hidingWords(_ argument: String) -> String {
        // A word has neither of the two, so this ends.
        guard argument.contains(where: { $0 == " " || $0 == "\n" }) else { return argument }
        return argument.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            redact(line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)).joined(separator: " ")
        }.joined(separator: "\n")
    }

    /// Covers `--key value`, `--key=value`, `KEY=value`, `-u name:password`, scripts and what `hidingParts` finds.
    public static func redact(_ arguments: [String]) -> [String] {
        var result: [String] = []
        var hidesNext = false
        var isLogin = false
        for argument in arguments {
            defer { isLogin = ["-u", "--user", "--proxy-user"].contains(argument) }
            if isLogin, let login = argument.prefixMatch(of: /['"]?[^:\/\s]+:(?=.)/) {
                result.append(login.0 + hidden)
                continue
            }
            // Two spaces in a script leave an empty word between them.
            if hidesNext, argument.isEmpty {
                result.append(argument)
                continue
            }
            if hidesNext, !argument.hasPrefix("--") {
                result.append(hidden)
                hidesNext = false
                continue
            }
            hidesNext = false
            // A plain secret name hides the whole value, so look at the parts only without one.
            let isPlain = argument.prefixMatch(of: /-*([A-Za-z0-9_.-]+)=/).map { isSecret(String($0.1)) } ?? false
            let shown = isPlain ? argument : hidingParts(argument)
            if shown != argument {
                result.append(hidingWords(shown))
            } else if let equals = argument.firstIndex(of: "=") {
                let name = argument[..<equals].drop { $0 == "-" }
                result.append(isSecret(String(name)) && !name.isEmpty ? "\(argument[...equals])\(hidden)" : hidingWords(argument))
            } else {
                hidesNext = argument.hasPrefix("-") && isSecret(argument)
                result.append(hidingWords(argument))
            }
        }
        return result
    }
}
