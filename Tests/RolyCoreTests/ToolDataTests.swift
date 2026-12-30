// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct ToolDataTests {
    @Test(arguments: [
        ("/Users/me/.ollama/models/blobs", "Ollama"), ("/Users/me/Library/Containers/com.docker.docker", "Docker"),
        ("/Users/me/Library/Developer/CoreSimulator/Devices/A", "Simulator"),
        ("/Users/me/Library/Developer/Xcode/UserData/Previews/Simulator Devices/A", "Simulator"),
        ("/Users/me/Library/Application Support/com.apple.container/content", "Apple container"), ("/Users/me/.minikube/machines", "minikube"),
        ("/Users/me/Library/Developer/Xcode/UserData/CodeSnippets", nil),
        ("/Users/me/.ollama-notes", nil), ("/Users/me/Library/Developer", nil), ("/Users/you/.ollama", nil),
    ]) func findsTheToolThatOwnsAPath(path: String, tool: String?) {
        #expect(ToolData.at(path, home: "/Users/me")?.tool == tool)
    }

    @Test func theInnermostFolderNamesTheCommand() {
        #expect(ToolData.at("/Users/me/.docker/models/blobs/a", home: "/Users/me")?.command == "docker model rm <model>")
        #expect(ToolData.at("/Users/me/.docker/desktop/a", home: "/Users/me")?.command == "docker system prune")
    }

    @Test func dataOfAToolIsNotOfferedForTheTrash() throws {
        let sandbox = try Sandbox()
        let file = try sandbox.file(".ollama/models/blob")
        #expect(TrashRefusal.reason(for: file.path, pathGuard: sandbox.pathGuard, protected: []) == .ownedByTool("Ollama"))
    }
}
