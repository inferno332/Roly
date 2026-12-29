# Credits

Some of Roly's rules follow [Mole](https://github.com/tw93/Mole) by tw93 and contributors,
released under GPL-3.0-or-later. Roly is also licensed under GPL-3.0-or-later; see `LICENSE`.

If the Mole command line tool is installed, Roly can run it as a separate program. These parts of Roly's own source follow Mole's:
`ManagedData.swift` (names and folders), `SystemUpkeep.swift` (download history and
database compaction), `CacheRules.swift` (keeping Xcode's two newest sets of device files,
and where Finder keeps downloaded device systems, and which updates of Edge are old), `StartupItem.swift` (some names of security
software that is not turned off), and `BuildFolderRules.swift`, `BuildFolderFinder.swift`, `FolderUse.swift`
and `TrackedFiles.swift` (names of build folders and the checks before one is listed).

"Mole" and the Mole logo are trademarks of the Mole project. Roly is an independent
project, not affiliated with or endorsed by Mole.

Roly updates itself with [Sparkle](https://sparkle-project.org), released under the MIT License.
Its license is in the app bundle as `Contents/Resources/Sparkle-LICENSE`.
