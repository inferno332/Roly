# Speed next to the Mole CLI

Measured on 31 December 2026 on one Mac (Apple silicon, 10 cores, macOS 27, home folder of 148 GB), Roly's own searches in a release build against Mole 1.78.0. Two runs each, previews only, with nothing else measured at the same time. Files had been read before, so a first scan after a restart takes longer in both.

| Job | Roly | Mole |
|---|---|---|
| Caches | 2.4 to 2.6 s | 51 to 54 s (`mo clean --dry-run`) |
| Sizes of 41 apps | 0.6 s | part of the list below |
| Build folders | 1.7 to 1.9 s | 14 s (`mo purge --dry-run`) |
| Installers | 0.01 s | 0.8 s (`mo installer --dry-run`) |
| List of apps | 0.14 s | 3.5 to 10 s (`mo uninstall --list`) |
| What an app leaves behind | mostly below 0.6 s | 1 to 4.6 s (`mo uninstall --dry-run`) |
| Home folder | 5.6 to 6 s | 6 to 11 s (`mo analyze --json`) |
| Whole disk, first time | 12 s | 20 s |
| Whole disk, again | the last result at once, new sizes after 12 s | 0.06 s, from its saved result |
| A folder inside one that was scanned | up to 0.06 s | not measured |

The searches do not cover exactly the same files. By size, Roly finds 97 % of the caches that Mole lists, and some that Mole does not.

Not compared: the Mole app for macOS, which is a separate program, and Intel Macs.
