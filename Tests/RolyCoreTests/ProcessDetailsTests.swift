// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

@Suite struct ProcessDetailsTests {
    private let hidden = CommandLineRedaction.hidden

    @Test func hidesTheValueAfterASecretFlag() {
        let result = CommandLineRedaction.redact(["curl", "--token", "abc123", "--url", "x"])
        #expect(result == ["curl", "--token", hidden, "--url", "x"])
    }

    @Test func hidesTheValueInEqualsForms() {
        let result = CommandLineRedaction.redact(["--api-key=abc", "DB_PASSWORD=hunter2", "AUTH=z", "--client-secret=q", "PATH=/bin"])
        #expect(result == ["--api-key=\(hidden)", "DB_PASSWORD=\(hidden)", "AUTH=\(hidden)", "--client-secret=\(hidden)", "PATH=/bin"])
    }

    @Test func ignoresCaseAndKeepsOtherFlags() {
        let result = CommandLineRedaction.redact(["-Password", "p", "--verbose", "--name", "tool"])
        #expect(result == ["-Password", hidden, "--verbose", "--name", "tool"])
    }

    @Test func aSecretFlagBeforeAnotherFlagHidesNothingElse() {
        #expect(CommandLineRedaction.redact(["--token", "--help"]) == ["--token", "--help"])
    }

    @Test(arguments: [
        ("Authorization: Bearer abc==", "Authorization: ••••"),
        ("--header=X-Api-Key: abc", "--header=X-Api-Key: ••••"),
        ("Cookie: id=1", "Cookie: ••••"),
        ("postgres://me:hunter2@db.example.org/app", "postgres://me:••••@db.example.org/app"),
        ("--url=redis://:hunter2@localhost:6379", "--url=redis://:••••@localhost:6379"),
        ("https://example.org/?a=1&access_token=abc&b=2", "https://example.org/?a=1&access_token=••••&b=2"),
        ("DB_PASSWORD=http://a:b@c", "DB_PASSWORD=••••"),
    ])
    func hidesSecretsInsideAnArgument(argument: String, shown: String) {
        #expect(CommandLineRedaction.redact(["tool", argument]) == ["tool", shown])
    }

    @Test(arguments: ["Accept: text/html", "https://example.org:8080/a?b=c", "git@example.org:me/app.git", "/Users/me/keys:/data", "--port=80"])
    func leavesOtherArgumentsAlone(argument: String) {
        #expect(CommandLineRedaction.redact(["tool", argument]) == ["tool", argument])
    }

    @Test(arguments: [
        (["openssl", "-pass", "pass:hunter2"], "openssl -pass ••••"),
        (["gpg", "--passphrase", "hunter2"], "gpg --passphrase ••••"),
        (["DB_PASS=hunter2", "REDIS_PWD=hunter2"], "DB_PASS=•••• REDIS_PWD=••••"),
        (["curl", "-u", "me:hunter2", "--proxy-user", "me:hunter2", "x"], "curl -u me:•••• --proxy-user me:•••• x"),
        (["sh", "-c", "mysql --password hunter2 app"], "sh -c mysql --password •••• app"),
        (["sh", "-c", "A=1 TOKEN=hunter2 tool"], "sh -c A=1 TOKEN=•••• tool"),
        (["sh", "-c", "export TOKEN='hunter 2'; tool"], "sh -c export TOKEN=••••"),
        (["sh", "-c", "curl https://me:hunter2@x.org --token  hunter2"], "sh -c curl https://me:••••@x.org --token  ••••"),
        (["sh", "-c", "curl -H 'Authorization: Bearer hunter2' https://x"], "sh -c curl -H 'Authorization: ••••' https://x"),
    ])
    func hidesSecretsInOtherForms(arguments: [String], shown: String) {
        #expect(CommandLineRedaction.redact(arguments).joined(separator: " ") == shown)
    }

    @Test(arguments: [["docker", "-u", "me", "--bypass", "x"], ["sh", "-c", "echo  a\n\tls -l"], ["sudo", "-u", "me", "http://a.b/c"]])
    func leavesOtherCommandsAlone(arguments: [String]) {
        #expect(CommandLineRedaction.redact(arguments) == arguments)
    }

    /// Counting on past the last argument would show the environment, which can hold secrets.
    @Test func anEmptyProgramNameDoesNotPullInTheEnvironment() throws {
        var pid: pid_t = 0
        let arguments = [strdup(""), strdup("30"), nil], environment = [strdup("SOME_VALUE=hunter2"), nil]
        defer { (arguments + environment).forEach { free($0) } }
        try #require(posix_spawn(&pid, "/bin/sleep", nil, nil, arguments, environment) == 0)
        defer { kill(pid, SIGKILL); waitpid(pid, nil, 0) }
        #expect(ProcessDetails.arguments(of: pid) == ["", "30"])
    }

    @Test func readsThisProcess() {
        let details = ProcessDetails.read(pid: getpid())
        #expect(details.started != nil)
        #expect(details.threads ?? 0 > 0)
        #expect(!(details.command ?? "").isEmpty)
        #expect(!details.parents.isEmpty)
    }
}
