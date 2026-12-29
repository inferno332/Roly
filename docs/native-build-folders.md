# Plan: find project build folders in Roly itself

Written 2026-12-29. Nothing here is built yet. It follows step 5 of [native-cache-scan.md](native-cache-scan.md).

## Goal

Build folders are the last slow part of a Clean Up scan. `mo purge --dry-run` takes 13 to 15 seconds, while Roly's own searches are done after about 7. With a search of its own, Roly finishes a scan in about 7 seconds, and a scan no longer needs Mole at all.

Nothing becomes less safe: every check that Mole makes before it lists a folder has a counterpart here.

## What was measured

One Mac, Mole 1.78.0, warm file cache, with a read-only prototype outside the project:

| | Mole | Prototype |
|---|---|---|
| Time | 13.1 s | 2.6 s |
| Found | 26 folders, 5.96 GB | the same 26 folders, 5.96 GB |

Where the prototype's time goes:

| Part | Time |
|---|---|
| Walk the project folders (1,710 folders, 60 candidates) | 0.1 s |
| Look inside each candidate (504,585 files) | 2.2 s |
| Ask Git which candidates hold tracked files (14 repositories) | 0.2 s |
| Read running processes, their folders and open files | 0.04 s |

Mole walks each candidate up to four times: for the user's own files, for edits after an install, for recent changes, and for the size. One walk can answer all four.

The prototype left out what Mole left out: 5 folders edited after the install (2.6 GB), 1 in a running project (1.4 GB), 9 `node_modules` without a lock file or install record (1.3 GB), 1 that holds a Git repository (0.9 GB), 1 in use, and 17 that were empty.

Not covered by this one Mac: folders changed in the last 7 days, launch agents that point into a project, Swift packages with resolved dependencies, and Lean projects. Tests have to cover these.

## Rules

A folder is a candidate when its name is on a fixed list (`node_modules`, `target`, `build`, `dist`, `.venv`, `.next`, `.build` and similar), at most 6 levels below a folder in `PurgePaths`. The walk does not enter `.git`, `Library`, `.Trash`, `Applications`, links, other volumes, or folders that exist only online.

A candidate is left out when any of these is true:

| Check | Why |
|---|---|
| It holds `.git`, `*-keypair.json`, or a manifest such as `Cargo.toml` at its top | Someone's own work, not output |
| Git tracks a file in it | The same |
| `node_modules` without a lock file and an install record | Cannot be installed again exactly |
| `node_modules` with a file newer than the install record, not counting tool caches | It was edited by hand |
| Any file changed in the last 7 days | The project is in use |
| A process has a file open in it, runs from it, or names it on its command line | It is in use |
| For `node_modules`, `target`, `.build`, `venv` and `DerivedData`: a process works in the project folder | A server or build runs |
| A launch agent points into it | It would break at the next login |
| `bin` that is not .NET output, `vendor` that is not Composer's | Often source code |
| A check fails or cannot finish | Unknown is not safe |

A Swift package that has resolved its dependencies is not listed whole. Only its build output is.

## Differences from Mole

- **Bun.** Mole knows no install record for Bun, so it never lists those `node_modules`. Keep that at first.
- **No Mole settings file at first start.** Mole looks for project folders by itself and writes them to `purge_paths`. Roly needs the same: the usual names (`Projects`, `Code`, `Developer` and similar), and folders in the home folder that hold a project.
- **Cloud folders.** Mole can put `~/Library/CloudStorage` into its list, as it did on this Mac. Roly should leave cloud folders out: files removed there are removed on every device.

## Steps

Each step is one pull request, as with the cache search.

1. **Rules and tests.** `BuildFolderFinder` in `RolyCore`, not used by the app yet. One test per row in the table above, each with a folder that must stay.
2. **Comparison.** `scripts/compare-caches.sh` also compares build folders.
3. **Use it in Clean Up.** Replace `purgePreview()`. Check a second time right before a move that nothing has started to use the folder.
4. **Without Mole.** Change the texts that tell the user to install Mole for a scan. Mole stays for the deeper search, Disk Usage and battery health until those have a plan.

Step 3 is ready when the comparison shows nothing that Mole leaves out, or each difference has a reason written down here.

## Risks

- **A folder with someone's own work is listed.** This is the main risk, and worse than with caches, since the work may exist nowhere else. The checks above decide against listing when in doubt, nothing is selected by default, and moved folders can be put back from the Trash.
- **A cold file cache.** The first scan after a restart is slower. This was not measured.
- **Git is missing.** Without the developer tools, `/usr/bin/git` asks to install them. Roly must check for a real `git` first, and leave out every candidate inside a repository when there is none.

## License

The list of names and the checks follow Mole's `lib/clean/project.sh` and `purge_shared.sh` (GPL-3.0-or-later, the same license as Roly). That is fine while Roly stays under the GPL. If Roly should ever have another license, decide that before step 1, and write the rules without Mole's source at hand. `ManagedData.swift` already takes its names and folders from Mole.
