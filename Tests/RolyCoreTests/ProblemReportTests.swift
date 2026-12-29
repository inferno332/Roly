// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct ProblemReportTests {
    @Test func namesTheVersionsAndNothingPersonal() throws {
        let page = ProblemReport.page(
            version: "1.2", build: "30", system: .init(majorVersion: 15, minorVersion: 1, patchVersion: 0), model: "Mac17,2", language: "vi")
        #expect(page.absoluteString.hasPrefix("https://github.com/inferno332/Roly/issues/new?body="))
        let items = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems)
        let text = try #require(items.first?.value)
        #expect(items.count == 1 && text.hasSuffix("Roly 1.2 (30), macOS 15.1.0, Mac17,2, language vi"))

        let own = try #require(ProblemReport.page(version: "1", build: "1").query(percentEncoded: false))
        #expect(!own.contains(NSUserName()) && !own.contains(NSHomeDirectory()))
    }
}
