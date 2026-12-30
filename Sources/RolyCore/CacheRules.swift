// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Where caches are kept, and what looks like a cache but is not. `CacheFinder` lists only what a rule here names.
/// The reasons are in docs/native-cache-scan.md.
enum CacheRules {
    /// A cache in a fixed place that one tool owns.
    struct Tool {
        /// Below the home folder.
        let folder: String
        /// While one of these runs, the cache is left out.
        let programs: Set<String>
        /// Lists what is inside, so the folder itself stays.
        var keepsFolder = false
    }

    static let tools: [Tool] = [
        // Not `_npx`: servers started with npx run from there.
        .init(folder: ".npm/_cacache", programs: ["npm"]),
        .init(folder: ".npm/_logs", programs: []),
        .init(folder: ".bun/install/cache", programs: ["bun"]),
        .init(folder: "Library/Caches/pnpm", programs: ["pnpm"]),
        .init(folder: "Library/Caches/Yarn", programs: ["yarn"]),
        .init(folder: "Library/Caches/pip", programs: ["pip", "pip3"]),
        .init(folder: ".cache/uv", programs: ["uv", "uvx"]),
        // Poetry keeps its virtual environments beside these two.
        .init(folder: "Library/Caches/pypoetry/artifacts", programs: ["poetry"]),
        .init(folder: "Library/Caches/pypoetry/cache", programs: ["poetry"]),
        .init(folder: "Library/Caches/go-build", programs: ["go"]),
        .init(folder: "Library/Caches/CocoaPods", programs: ["pod", "ruby"]),
        // Shell completion reads the lists beside the downloads.
        .init(folder: "Library/Caches/Homebrew/downloads", programs: ["brew", "ruby"], keepsFolder: true),
        .init(folder: ".gradle/caches", programs: ["java"]),
        // Each project names its Gradle version, and `gradlew` downloads one that is missing.
        .init(folder: ".gradle/wrapper/dists", programs: ["java"]),
        // Cargo unpacks, checks out or downloads each of these again. An editor reads the sources through rust-analyzer.
        .init(folder: ".cargo/registry/cache", programs: ["cargo", "rustc"]),
        .init(folder: ".cargo/registry/src", programs: rust),
        .init(folder: ".cargo/git/checkouts", programs: rust),
        .init(folder: ".cargo/git/db", programs: rust),
        .init(folder: ".cache/zig", programs: ["zig", "zls"]),
        // A Git hook runs it as `python -mpre_commit hook-impl`.
        .init(folder: ".cache/pre-commit", programs: ["pre-commit", "hook-impl"]),
        // Browsers and drivers for tests. The user's own `se-config.toml` can lie beside them.
        .init(folder: ".cache/selenium/chrome", programs: selenium),
        .init(folder: ".cache/selenium/chromedriver", programs: selenium),
        .init(folder: ".cache/selenium/firefox", programs: selenium),
        .init(folder: ".cache/selenium/geckodriver", programs: selenium),
        // Copies of Expo Go for simulators and emulators. The login is in the same folder, in `state.json`.
        .init(folder: ".expo/ios-simulator-app-cache", programs: ["expo"]),
        .init(folder: ".expo/android-apk-cache", programs: ["expo"]),
        .init(folder: "Library/Caches/ccache", programs: ["ccache"]),
        // Its server keeps running between builds.
        .init(folder: "Library/Caches/Mozilla.sccache", programs: ["sccache"]),
        .init(folder: "Library/Caches/org.swift.swiftpm", programs: [
            "Xcode", "xcodebuild", "swift-package", "swift-build", "swift-test", "swift-run",
        ]),
        .init(folder: zedServers, programs: ["zed"]),
        .init(folder: ".oh-my-zsh/cache", programs: [], keepsFolder: true),
        .init(folder: "Library/Developer/Xcode/DerivedData", programs: ["Xcode", "xcodebuild", "swift-build"], keepsFolder: true),
        .init(folder: "Library/Developer/Xcode/DocumentationCache", programs: ["Xcode", "xcodebuild"]),
    ]
    private static let rust: Set<String> = ["cargo", "rustc", "rust-analyzer"]
    private static let selenium: Set<String> = ["selenium-manager", "chromedriver", "geckodriver"]
    /// Zed downloads the server of a language again when a file of that language is opened.
    static let zedServers = "Library/Application Support/Zed/languages"

    /// Xcode copies gigabytes of system files from each device it debugs on, once for every version of its system,
    /// and never removes them. It copies them again when a device with that version is connected.
    enum DeviceFiles {
        static let folder = "Library/Developer/Xcode"
        /// `iOS DeviceSupport`, `watchOS DeviceSupport` and so on.
        static let suffix = " DeviceSupport"
        static let programs: Set<String> = ["Xcode", "xcodebuild", "lldb", "Instruments"]
        /// The newest stay for each system, as in Mole, and so does everything younger than `age`.
        static let kept = 2
        static let age: TimeInterval = 90 * 86_400
    }

    /// Finder downloads the whole system of an iPhone or iPad here to update or restore it, and keeps the file.
    enum Firmware {
        static let folder = "Library/iTunes"
        /// `iPhone Software Updates`, `iPad Software Updates` and so on.
        static let suffix = " Software Updates"
        /// A newer file may belong to an update that is not finished.
        static let age: TimeInterval = 7 * 86_400
    }

    /// Edge's updater downloads the whole browser for each update, about 600 MB, and leaves old copies behind.
    /// As in Mole, only a copy older than the installed Edge counts as old.
    enum EdgeUpdates {
        static let folder = "Library/Application Support/Microsoft/EdgeUpdater/apps/msedge-stable"
        static let programs: Set<String> = ["Microsoft Edge", "EdgeUpdater"]
    }

    /// Electron apps keep the update they downloaded after it is installed, until the next one. It is as large as the app.
    enum InstalledUpdates {
        static let folders = ["Library/Application Support/Caches", "Library/Caches"]
        static let download = "pending"
        /// The copy that macOS installs from.
        static let copy = "update.zip"
        /// Written beside the download by the updater itself.
        static let record = "update-info.json"
    }

    /// Programs that write the Clang module cache in the temporary folder.
    static let compilers: Set<String> = ["clang", "swift-frontend", "Xcode", "xcodebuild", "swift-build"]

    /// Apple services in `~/Library/Caches` whose files are known to be made again. All others stay.
    static let appleCaches = ["com.apple.helpd", "com.apple.parsecd", "com.apple.AppleMediaServices", "com.apple.python", "GeoServices"]
    /// Maps, the one Apple container that is cleaned.
    static let mapsContainer = "com.apple.geod"

    /// What Chromium and Electron name the caches inside a profile.
    static let profileCaches: Set<String> = [
        "Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache", "GraphiteDawnCache",
        "GrShaderCache", "ShaderCache", "CachedData", "CachedExtensionVSIXs", "component_crx_cache", "logs",
    ]
    /// Some apps keep a cache in `Cache.noindex`, which Spotlight leaves out, with a link named `Cache` to it.
    static let unindexed = ".noindex"
    /// A folder is a profile when one of these is in it. Without that, a folder named `Cache` can hold anything.
    static let profileMarks: Set<String> = ["Local State", "Local Storage", "Preferences", "Network Persistent State", "Cookies"]
    /// Data of web apps and extensions, some of it kept for use without a connection. Never entered.
    static let profileData: Set<String> = [
        "Service Worker", "WebStorage", "IndexedDB", "Local Storage", "File System", "Extensions", "Local Extension Settings",
    ]

    static let browsers: Set<String> = [
        "Google", "Chromium", "Microsoft Edge", "BraveSoftware", "Arc", "Dia", "Vivaldi", "Firefox", "com.operasoftware.Opera",
        "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "org.mozilla.firefox", "company.thebrowser.Browser",
    ]
    /// In `~/Library/Caches` these hold whole profiles, or several apps. Only the caches inside are listed.
    static let sharedCaches: Set<String> = ["Google", "Chromium", "Microsoft Edge", "BraveSoftware", "Arc", "Dia", "Vivaldi", "Codex"]
    static let developerApps: Set<String> = [
        "Code", "Code - Insiders", "Cursor", "Windsurf", "Antigravity", "Codex", "Postman", "MongoDB Compass",
    ]

    /// In `~/Library/Caches`, but not caches: installed programs, records that sync, or data with its own upkeep.
    private static let keptNames: Set<String> = [
        "cloudkit", "familycircle", "geoservices", "ms-playwright", "ms-playwright-go", "ms-playwright-mcp", "mise", "mbx", "deno",
        "jetbrains", "typescript", "homebrew", "pypoetry", "com.spotify.client", "com.docker.docker",
    ]
    /// In `~/Library/Caches`, but `ManagedData` lists them: Cypress does not download its app again by itself,
    /// llama.cpp keeps models there, and Bazel the results of every build.
    static let managedCaches: Set<String> = ["Cypress", "llama.cpp", "bazel"]
    /// Apps that guard passwords, connections or typing, and updates that wait to be installed.
    private static let keptWords = [
        "1password", "agilebits", "bitwarden", "lastpass", "dashlane", "keepass", "authy", "yubi", "keychain",
        "vpn", "wireguard", "tailscale", "zerotier", "cloudflare", "clash", "surge", "shadowsocks", "v2ray", "sing-box", "mullvad",
        "inputmethod", "openkey", "gotiengviet", "evkey", "orbstack", "kdrag0n", "shipit", "updater", "sparkle-project",
    ]

    /// True for a file or folder of this name, wherever it is found.
    static func keeps(_ name: String) -> Bool {
        let name = name.lowercased()
        return keptNames.contains(name) || keptWords.contains { name.contains($0) } || isApple(name)
            || ownIDs.contains(where: name.hasPrefix)
    }

    /// Roly's own files, also once it has another bundle ID.
    private static let ownIDs = [SettingsMove.placeholder] + [Bundle.main.bundleIdentifier?.lowercased()].compactMap(\.self)

    static func isApple(_ name: String) -> Bool {
        let name = name.lowercased()
        // A shared container can start with a team ID, such as `74J34U3R6X.com.apple.iWork`.
        return name.hasPrefix("com.apple.") || name.contains(".com.apple.") || name.hasPrefix("systemgroup.")
    }

    /// In the cache folder of an app that updates itself: a new version that waits to be installed.
    static let updateMarks: Set<String> = ["pending", "update.zip", "update-info.json"]

    /// Compiled machine learning models. macOS takes long to make them again.
    static let compiledModels = "com.apple.e5rt.e5bundlecache"
}
