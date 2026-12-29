// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation
import Testing
@testable import RolyCore

@Suite struct ProcessRulesTests {
    private func process(
        _ pid: Int32, _ path: String, parent: Int32 = 1, cpu: Double = 0, owner: UInt32 = getuid(), started: UInt64? = 0
    ) -> RunningProcess {
        var process = RunningProcess(pid: pid, owner: owner, cpu: cpu, memory: 100, path: path)
        process.parent = parent
        process.started = started
        return process
    }

    // MARK: Browsers that run from a copy of themselves

    private static let clone = "/private/var/folders/dd/x/X/com.google.Chrome.code_sign_clone/code_sign_clone.tiPsSv"

    @Test func namesTheAppOfABrowserThatRunsFromACopy() {
        let app = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        let copy = Self.clone + "/Google Chrome.app.bundle/Contents/MacOS/Google Chrome"
        #expect(ProcessList.original(of: copy, listed: app) == app)
        // The list can hold any text, so it only counts when it names the same app and program.
        for listed in ["Google Chrome", "/Applications/Other.app/Contents/MacOS/Other", "x" + app, ""] {
            #expect(ProcessList.original(of: copy, listed: listed) == copy)
        }
        let elsewhere = "/tmp/Google Chrome.app.bundle/Contents/MacOS/Google Chrome"
        #expect(ProcessList.original(of: elsewhere, listed: app) == elsewhere)
        #expect(ProcessList.original(of: "/opt/tool", listed: app) == "/opt/tool")
    }

    @Test func quittingABrowserQuitsTheBrowserAndNotAHelper() throws {
        let app = "/Applications/Google Chrome.app/Contents/"
        let program = ProcessList.original(of: Self.clone + "/Google Chrome.app.bundle/Contents/MacOS/Google Chrome", listed: app + "MacOS/Google Chrome")
        let groups = ProcessGroup.build([process(50, app + "Frameworks/Helper.app/Contents/MacOS/Helper", parent: 70), process(70, program)])
        #expect(groups.count == 1)
        #expect(try #require(groups.first).main.pid == 70)
    }

    // MARK: Why a process cannot be stopped

    @Test func namesTheReasonAProcessCannotBeStopped() {
        #expect(process(999_999, "/System/Library/x").stopRefusal == .partOfMacOS)
        #expect(process(999_999, "/opt/x", owner: getuid() + 1).stopRefusal == .otherUser)
        #expect(process(getpid(), "/opt/x").stopRefusal == .thisApp)
        #expect(process(999_999, "x").stopRefusal == .unknownProgram)
        #expect(process(999_999, "/opt/x").stopRefusal == nil)
    }

    @Test(arguments: [
        ("/System/Library/x", true), ("/usr/bin/x", true), ("/Library/Apple/x", true),
        ("/System/Applications/Calculator.app/Contents/Resources/helper", true),
        ("/System/Applications/Calculator.app/Contents/MacOS/Calculator", false),
        ("/usr/local/bin/node", false), ("/opt/x", false), ("/Applications/A.app/Contents/MacOS/A", false),
    ]) func tellsMacOSFromWhatTheUserRuns(path: String, isPart: Bool) {
        #expect(process(999_999, path).isPartOfMacOS == isPart)
        #expect((process(999_999, path).stopRefusal == .partOfMacOS) == isPart)
    }

    @Test func aReasonMeansItCannotBeStopped() {
        let paths = ["/System/Applications/Calculator.app/Contents/MacOS/Calculator", "/usr/bin/x", "/opt/x", "x",
                     "/System/Applications/Calculator.app/Contents/Resources/helper"]
        for path in paths {
            for owner in [getuid(), getuid() + 1] {
                let item = process(999_999, path, owner: owner)
                #expect(item.canStop == (item.stopRefusal == nil))
            }
        }
    }

    // MARK: Ports

    @Test func readsListeningPortsFromLsof() {
        let text = "p10\ncnode\nLme\nn*:3000\nn127.0.0.1:5173\np11\ncx\nLme\nn[::1]:8080\nn127.0.0.1:8080\np12\nn[::]:9000\nn192.168.1.5:9000\n"
        let ports = ListeningPorts.parse(text)
        #expect(ports[10] == [.init(number: 3000, isPublic: true), .init(number: 5173, isPublic: false)])
        #expect(ports[11] == [.init(number: 8080, isPublic: false)])
        #expect(ports[12] == [.init(number: 9000, isPublic: true)])
    }

    @Test func ignoresLsofLinesItCannotRead() {
        #expect(ListeningPorts.parse("").isEmpty)
        #expect(ListeningPorts.parse("nstray:1\npx\nn*:80\n").isEmpty)
    }

    @Test func publicPortAddsTheWarningOnce() {
        var details = ProcessDetails()
        details.setPorts([.init(number: 1, isPublic: true)])
        details.setPorts([.init(number: 1, isPublic: true)])
        #expect(details.warnings == [.publicPort])
        details.setPorts([.init(number: 1, isPublic: false)])
        #expect(details.warnings.isEmpty)
    }

    // MARK: Search

    private var groups: [ProcessGroup] {
        ProcessGroup.build([
            process(100, "/Applications/Editor.app/Contents/MacOS/Editor", parent: 1),
            process(101, "/usr/local/bin/node", parent: 100),
            process(200, "/Applications/Other.app/Contents/MacOS/Other", parent: 1),
        ])
    }

    @Test func searchFindsHelpersByNamePathAndPIDStart() {
        let editor = groups.first { $0.name == "Editor" }!
        #expect(ProcessSearch("node").matches(editor))
        #expect(ProcessSearch("local/bin").matches(editor))
        #expect(ProcessSearch("101").matches(editor))
        #expect(ProcessSearch("10").matches(editor))
        #expect(!ProcessSearch("node").matches(groups.first { $0.name == "Other" }!))
    }

    @Test func aHelperThatMatchesOpensItsGroup() {
        let editor = groups.first { $0.name == "Editor" }!
        #expect(ProcessSearch("node").opens(editor))
        #expect(!ProcessSearch("editor").opens(editor))
        #expect(!ProcessSearch("").opens(editor))
    }

    @Test func portSearchMatchesTheProcessThatListens() {
        let editor = groups.first { $0.name == "Editor" }!
        let search = ProcessSearch(":3000", ports: [101: [.init(number: 3000, isPublic: false)]])
        #expect(search.isPortSearch)
        #expect(search.matches(editor))
        #expect(search.opens(editor))
        #expect(!ProcessSearch(":3001", ports: [101: [.init(number: 3000, isPublic: false)]]).matches(editor))
        #expect(!ProcessSearch(":", ports: [:]).matches(editor))
    }

    // MARK: Idle helpers

    private let hour: UInt64 = 3_600
    private func ticks(_ seconds: UInt64) -> UInt64 {
        var base = mach_timebase_info()
        mach_timebase_info(&base)
        return seconds * 1_000_000_000 * UInt64(base.denom) / UInt64(base.numer)
    }

    private func find(_ list: [RunningProcess], pressure: DetailMetrics.Pressure = .warning, args: [String]? = nil) -> [IdleHelper] {
        IdleHelpers.find(in: list, pressure: pressure, now: ticks(3 * hour)) { _ in args }
    }

    @Test func listsNothingWhileMemoryIsFine() {
        #expect(find([process(5, "/opt/bin/esbuild")], pressure: .normal, args: ["esbuild"]).isEmpty)
        #expect(find([process(5, "/opt/bin/esbuild")], args: ["esbuild"]).map(\.kind) == [.esbuild])
    }

    @Test func recognisesEachKindFromItsCommandLine() {
        func kind(_ program: String, _ args: [String]) -> IdleHelper.Kind? { IdleHelpers.kind(program: program, arguments: args) }
        #expect(kind("java", ["java", "-cp", "x", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.5"]) == .gradleDaemon)
        #expect(kind("java", ["java", "-jar", "app.jar"]) == nil)
        #expect(kind("node", ["node", "/p/node_modules/.bin/vite"]) == .viteServer)
        #expect(kind("node", ["node", "/p/node_modules/typescript/bin/tsc", "--watch"]) == .typeScriptWatch)
        #expect(kind("node", ["node", "/p/node_modules/typescript/bin/tsc"]) == nil)
        #expect(kind("node", ["node", "server.js"]) == nil)
        #expect(kind("Google Chrome for Testing", ["x", "--headless=new"]) == .headlessChrome)
        #expect(kind("Google Chrome", ["x"]) == nil)
    }

    @Test func leavesOutAnythingThatMightStillBeInUse() {
        let args = ["esbuild"]
        #expect(find([process(5, "/opt/bin/esbuild", parent: 300)], args: args).isEmpty)   // launcher still there
        #expect(find([process(5, "/opt/bin/esbuild", parent: 0)], args: args).isEmpty)     // launcher unknown
        #expect(find([process(5, "/opt/bin/esbuild", cpu: 12)], args: args).isEmpty)       // busy
        #expect(find([process(5, "/opt/bin/esbuild", started: nil)], args: args).isEmpty)  // age unknown
        #expect(find([process(5, "/opt/bin/esbuild", started: ticks(2 * hour + 1))], args: args).isEmpty) // under an hour
        #expect(find([process(5, "/opt/bin/esbuild", owner: getuid() + 1)], args: args).isEmpty)
        #expect(find([process(5, "/opt/bin/esbuild")], args: nil).isEmpty)                 // command line unreadable
        #expect(find([process(5, "/usr/bin/python3")], args: ["python3"]).isEmpty)
    }

    // MARK: Network use by app

    @Test func addsUpTrafficOfAnAppsHelpersAndDropsEndedProcesses() {
        let list = ProcessGroup.build([
            process(100, "/Applications/Editor.app/Contents/MacOS/Editor"),
            process(101, "/Applications/Editor.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper", parent: 100),
            process(200, "/opt/tool"),
        ])
        let apps = AppTraffic.byApp([.init(pid: 101, received: 5, sent: 1), .init(pid: 100, received: 3, sent: 0),
                                     .init(pid: 200, received: 1, sent: 1), .init(pid: 999, received: 50, sent: 50)], groups: list)
        #expect(apps.map(\.group.name) == ["Editor", "tool"])
        #expect(apps.map(\.received) == [8, 1])
    }
}
