# Plan: find caches in Roly itself

Updated 2026-12-29. Steps 1 to 4 are done. Clean Up finds caches with Roly's own rules, and Mole adds to them when asked.

Run `scripts/compare-caches.sh` to compare both searches on a Mac. It only reads.

## Goal

The Clean Up list is complete enough to act on within about 5 seconds. Today it takes about 47 seconds, nearly all of it in `mo clean --dry-run`.

Nothing becomes less safe: a folder is listed only when a rule names it, and every move still goes through `PathGuard`.

## What was measured

One Mac, Mole 1.78.0, with a read-only prototype outside the project. The disk cache was probably warm, so a first scan after a restart will be slower.

| | Time |
|---|---|
| Mole, whole cache search | 45 to 48 s |
| Mole, build folders (runs beside it) | 15 to 17 s |
| Prototype: list and measure 1,294 folders | 2.7 to 3.5 s |

Mole has about 560 cache rules, but most repeat the same few folder shapes. The prototype's nine groups cover, by size:

- 99% of what Mole 1.78.0 lists (7.21 of 7.25 GB)
- 96% of what Mole 1.59.1 listed (13.30 of 13.84 GB). That version also listed caches of open apps.

The prototype also found about 15 GB that neither Mole version lists. Some of it must stay, so a match on the folder name alone is not enough. See "Left out".

## Approach

1. Write rules for folder shapes, not one rule per app.
2. Show Roly's results first and keep Mole running behind them until a comparison shows that it adds nothing important.
3. Then run Mole's cache search only when asked.

Porting all of Mole is not planned. That is 27,000 lines of shell script, and it would have to be followed with every release.

### Rules

| Group | Where | Condition |
|---|---|---|
| App caches | `~/Library/Caches/<app>` | Not Apple's, not in "Left out" |
| Apple caches | `~/Library/Caches/com.apple.*` | Only a short list of known ones: Help, Media Services, Parsec, Python |
| Browser-engine caches | `~/Library/Application Support/**`, up to 5 levels | Folder is named `Cache`, `Code Cache`, `GPUCache`, `ShaderCache`, `CachedData` and similar, or one of these with `.noindex` at the end (then only what is in it), and the folder around it is a Chromium or Electron profile |
| Sandboxed apps | `~/Library/Containers/*/Data/Library/Caches`, `~/Library/Group Containers/*/Library/Caches`, and browser-engine caches in `~/Library/Containers/*/Data/Library/Application Support` | Not Apple's, except Maps (`geod`) |
| Logs | `~/Library/Logs/*`, `logs` in an app profile | |
| Developer tools | npm, pnpm, Bun, pip, uv, Gradle, Cargo, Zig, pre-commit, Selenium, Expo, ccache, sccache, SwiftPM, Zed's language servers, Homebrew, DerivedData | Fixed paths, left out while the tool runs |
| Old device files of Xcode | `~/Library/Developer/Xcode/* DeviceSupport` | Not one of the two newest for its system, copied more than 90 days ago, and Xcode is not open |
| Downloaded iPhone and iPad systems | `~/Library/iTunes/* Software Updates/*.ipsw` | Older than a week |
| Old updates of Edge | `~/Library/Application Support/Microsoft/EdgeUpdater` | Older than the installed Edge, and Edge is not open |
| Old extensions | VS Code and Cursor | Listed in the editor's own `.obsolete` file |
| Temporary files | Clang module cache in `/var/folders` | |
| Shell | `~/.zcompdump*`, Oh My Zsh | |

### Left out

- `Service Worker` and `WebStorage` in browsers and Electron apps (about 9 GB here). They can hold data that a web app keeps for offline use.
- `~/Library/Caches/ms-playwright` and `~/.cache/codex-runtimes` (2.3 GB). These are installed programs, not caches. They could become "Review first" rows later.
- `Cypress`, `llama.cpp` and `bazel` in `~/Library/Caches`: an installed app, models, and build results. `ManagedData` shows their size.
- `CloudKit`, compiled machine learning models, and every Apple container except Maps.
- App updates that wait to be installed: `*.ShipIt`, `*updater*`, and a cache folder that holds `pending` or `update.zip`.
- `~/.npm/_npx`. Servers started with `npx` run from there.
- Apps for passwords, connections and typing.
- Any folder that is a link, holds a socket, or is on another volume.
- Any folder a running program sits in. One old VS Code extension (1.24 GB) had a helper running from it, and Mole listed it.

### Safety

- Skip what is on Always Skip or on Mole's whitelist.
- Mark caches of an open app as in use. They cannot be selected until the app quits. Mole 1.78 hides them instead.
- Leave a tool's cache out while the tool runs, as the Bun search does now.
- For sandboxed apps, move what is inside `Caches` and keep the folder.
- Without Full Disk Access, do not touch `Containers`. Otherwise macOS asks about data from other apps.
- Rules are written from the folder shapes. If a list is copied from Mole, name the source in the file. Homebrew gives Mole's license as GPL-3.0-or-later, the same as Roly's; check that before copying.

## Steps

Each step is one pull request, and the app keeps working after each.

1. **Rules and tests (done).** `CacheRules.swift` and `CacheFinder.swift` in `RolyCore`, not used by the app yet. Tests build a throwaway home folder with one example per rule and one per "Left out" entry.
2. **Comparison (done).** A script runs Roly's search and Mole's on the same Mac and prints what only one of them found. It moves nothing.
3. **Use it in Clean Up (done).** Roly's rows come first. Mole still runs and adds what is missing. Selected items can be moved once Roly's own search and the build folders are done, without waiting for Mole's caches. A row that is ticked does not grow when Mole finds more in its folder; the rest shows up in the next scan. `OpenApps` finds the owner of a folder by the app's name, by a short table (`ZaloData` belongs to Zalo), and by the `SingletonLock` that Chromium and Electron apps leave in their folder.
4. **Mole on request (done).** The scan ends after Roly's search and the build folders. A "Search Deeper with Mole" button runs the long search, and items can be moved while it runs. `ManagedData` finds the large data of other apps, which came from Mole before.
5. **Build folders (separate decision).** `mo purge` still takes 15 to 17 seconds. Its checks for edited `node_modules` and running projects are worth keeping, so replacing it has a plan of its own: [native-build-folders.md](native-build-folders.md).

### Step 3 in Clean Up

One Mac, Mole 1.78.0, release builds with a warm file cache, five scans each, taking turns:

| | Before | After |
|---|---|---|
| Most caches listed | 42 to 43 s | 7.1 to 7.5 s |
| Items can be moved | 42 to 43 s | 14.7 to 15.4 s |
| Scan ends | 42 to 43 s | 42 to 44 s |

### Step 4 in Clean Up

The same Mac and Mole version, a release build, four scans in a row:

| | Before | After |
|---|---|---|
| Items can be moved | 14.7 to 15.4 s | 14.1 to 14.7 s |
| Scan ends | 42 to 44 s | 14.1 to 14.7 s |

"Search Deeper with Mole" then took 43 s and added 164 paths with 61 MB. The three items managed by other apps were the same with and without Mole.

This step was done without the week of use and the second Mac named under "When a step is good enough".

### First comparison

One Mac, Mole 1.78.0, a release build, run twice:

| | Roly | Mole |
|---|---|---|
| Time | 3.9 s, 5.7 s | 39.6 s, 39.8 s |
| Found | 366 items, 14.8 GB | 602 items, 7.3 GB |

- Roly covers 99.0% of Mole's list by size, not counting 1.35 GB that it leaves out because a program uses it.
- Only Mole: 62 MB, of which 54 MB is `WebStorage` in Cursor, left out on purpose.
- Only Roly: 8.8 GB. Everything over 1 MB was looked at. Most of it belongs to apps that were open, which Mole hides.

### When a step is good enough

Before step 3:
- At least 98% of Mole's list by size is covered.
- Everything over 1 MB that only Roly finds has been looked at, and is either right or added to "Left out".
- Nothing from "Left out" is listed.

Before step 4:
- The app has been used with step 3 for about a week, and Mole's extra rows were small.
- The comparison has been run on a second Mac if one is available. All numbers here come from one.

## Expected result

| | Now | After step 3 | After step 4 |
|---|---|---|---|
| Most caches listed | 47 s | about 5 s | about 5 s |
| Items can be moved | 47 s | about 17 s | about 17 s |
| Scan ends | 47 s | 47 s | about 17 s |

The remaining 17 seconds are the build folders. These are estimates from the prototype; "Step 3 in Clean Up" has the measured times.

## Risks

- **A rule matches something that is not a cache.** This is the main risk. The rules name what may be listed, the comparison shows what is new, and moved items can be put back from the Trash.
- **Apps change their folders.** Roly then misses a cache; it does not list a wrong one. The comparison can be run again after a Mole release.
- **Rare tools are not covered.** Mole's search stays available for those.
- **Data managed elsewhere** (simulators, OrbStack, the pnpm store) comes from Mole today. `ManagedData` covers the common folders. JetBrains leftovers, `mise` and macOS installers still need the deeper search.

## Decisions needed

1. Mole's cache search after step 4: on request (recommended), always in the background, or removed.
2. Caches of open apps: show them as in use (recommended), or hide them as Mole 1.78 does.
