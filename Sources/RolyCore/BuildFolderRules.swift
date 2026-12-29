// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Names of folders that build tools and package managers make again, and what tells them from someone's own work.
/// The lists follow Mole's `lib/clean/project.sh` and `purge_shared.sh` (GPL-3.0-or-later).
enum BuildFolderRules {
    /// Made by one kind of tool only.
    static let clear: Set<String> = [
        "node_modules", ".venv", ".pytest_cache", ".mypy_cache", ".tox", ".nox", ".ruff_cache", ".gradle", ".terragrunt-cache",
        "__pycache__", ".next", ".nuxt", ".output", ".turbo", ".parcel-cache", ".dart_tool", ".zig-cache", "zig-out", ".angular",
        ".svelte-kit", ".astro", "DerivedData", "Pods", ".cxx", ".expo", ".build",
    ]
    /// Names that people give their own folders as well. They count only inside a project.
    static let common: Set<String> = ["target", "build", "dist", "venv", "vendor", "bin", "obj", "coverage"]

    /// A tool or a server started in the project needs these the whole time, often without an open file in them.
    static let neededByProject: Set<String> = ["node_modules", "target", ".build", "venv", ".venv", "DerivedData"]
    /// A startup item can run the project from these.
    static let runByAgents: Set<String> = [
        "node_modules", "venv", ".venv", "dist", "build", "target", ".next", ".nuxt", ".output", "bin", ".build", "Pods", "vendor",
    ]

    /// At the top of a candidate, these say that it is a project itself.
    static let manifests: Set<String> = [
        "Cargo.toml", "go.mod", "pom.xml", "build.gradle", "build.gradle.kts", "Package.swift", "pyproject.toml",
    ]
    /// A folder with one of these is a project.
    static let projectMarks: Set<String> = manifests.union([
        "package.json", "requirements.txt", "terragrunt.hcl", "Gemfile", "composer.json", "pubspec.yaml", "Makefile", "build.zig",
        "build.zig.zon", ".git", "lerna.json", "pnpm-workspace.yaml", "nx.json", "rush.json",
    ])
    static let dotNetProjects = [".csproj", ".fsproj", ".vbproj"]

    /// With both files the same packages can be installed again: the lock file beside `node_modules`, and the record of the install in it.
    /// Bun leaves no record, so its folders are never listed.
    static let installs: [(lock: String, record: String)] = [
        ("package-lock.json", ".package-lock.json"), ("npm-shrinkwrap.json", ".package-lock.json"), ("pnpm-lock.yaml", ".modules.yaml"),
        ("yarn.lock", ".yarn-integrity"), ("yarn.lock", ".yarn-state.yml"),
    ]
    /// Tools write these at the top of `node_modules` long after the install.
    static let packageCaches: Set<String> = [".cache", ".vite", ".vite-temp", ".vitest-cache"]

    /// What a Swift package builds. The rest of `.build` holds the source of its dependencies.
    static let swiftOutput = [
        "out", "index-build", "arm64-apple-macosx", "x86_64-apple-macosx", "aarch64-unknown-linux-gnu", "x86_64-unknown-linux-gnu",
    ]

    // MARK: Where to look

    static let depth = 6
    static let neverEntered: Set<String> = [".git", "Library", ".Trash", "Applications"]
    /// Folders in the home folder where people keep projects, and where coding agents keep their copies.
    static let usualRoots = [
        "www", "dev", "Projects", "GitHub", "Code", "Workspace", "Repos", "Development", "Developer",
        ".codex/worktrees", ".claude/worktrees", ".t3/worktrees",
    ]
    static let neverRoots: Set<String> = ["library", "applications", "movies", "music", "pictures", "public"]

    /// A folder in the home folder that another app keeps the same on every device. What is removed here is removed there.
    static func isSyncFolder(_ name: String) -> Bool {
        let name = name.lowercased()
        return ["dropbox (", "onedrive", "google drive"].contains(where: name.hasPrefix) || [
            "dropbox", "my drive", "box", "box sync", "mega", "megasync", "nutstore", "nutstore files", "nextcloud", "pclouddrive",
            "坚果云", "我的坚果云",
        ].contains(name)
    }
}
