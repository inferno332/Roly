# Plan: earn money with Roly

Written 2026-12-29. Prices and rules were read on that day. Nothing here is decided: the choices at the end belong to the owner.

## Short version

- **Roly cannot be sold yet.** The app is not signed with an Apple Developer ID, so macOS blocks the first launch. It needs nothing else: whoever has the Mole tool gets one more button in Clean Up, and nobody is asked to install it.
- **Mole is now a competitor.** Its author sells Mole for Mac, a closed-source app with nearly the same pages, for $19. A paid Roly that sends buyers to install Mole sends them to the other shop.
- **The license does not stop a sale.** GPL software can be sold. It does mean that a buyer may pass copies on, and that nobody can be stopped from building it for free.
- **Suggested path:** sign and notarize Roly, and sell a signed download once for about $15. The owner chose on 2026-12-29 to keep the GPL, so rules may follow Mole's source, with credit in `NOTICE.md`.

## Where Roly stands

| | |
|---|---|
| Released | 0.6.0 on 2026-12-23, eight releases since 2026-12-18 |
| Known use | 51 downloads in total, 0 stars, 0 issues. There is no sign of demand yet |
| Strong | Everything goes to the Trash and can be put back from History, also item by item. Nothing is selected for the user. Cleaning, uninstalling, updates, startup items and live monitoring in one native app. English and Vietnamese |
| Weak | No Developer ID, Apple silicon downloads only until the next release, tested on one Mac, no website |

## Market

Prices in US dollars, read on 2026-12-29 unless noted.

| App | Price | Macs | Sold through | Free part |
|---|---|---|---|---|
| [Mole for Mac](https://github.com/tw93/Mole-App) | 19 once, with all updates | 2 | Own site | Scans free, each tool works twice |
| [CleanMyMac](https://apps.apple.com/us/app/cleanmymac/id1339170533) | 39.99 a year, or 9.99 a month | not stated | App Store, own site, Setapp | 7 days |
| [Sensei](https://cindori.com/store/sensei) | 29 a year, or 59 once | 3 | Own site | Free download, limits not stated |
| [BuhoCleaner](https://www.drbuho.com/christmas-sale) | 17.99 a year, or 25.99 once (Christmas sale) | 1 or 3, unclear which | Own site | Free download |
| [DaisyDisk](https://daisydiskapp.com) | 9.99 once | 5 | Own site and App Store | Trial on its site |
| [DevCleanup](https://devcleanup.com/blog/best-mac-cleaner-for-developers/) | 29 once, one year of updates | 3 | Own site | Scans free |
| [MacOptimize](https://macoptimize.app) | 20 once | 2 | Own site | None, 30-day refund |
| [PixelDisk](https://pixeldisk.app) | 19 once | not stated | Own site and App Store | Scans free |
| [CoreSweep](https://coresweep.app) | 49 once | 1 | Own site | Cleaning free, more is paid |
| [Dusty](https://dustystorage.com) | 9.99 once | 1 | Own site | Scans free |
| [DevCleaner for Xcode](https://apps.apple.com/us/app/devcleaner-for-xcode/id1388020431) | Free, with tips | | App Store | All of it |
| [Mole CLI](https://github.com/tw93/Mole) | Free, GPL-3.0, 79,000 stars | | Homebrew | All of it |

What this shows:

- Small apps charge once, between $10 and $29. Subscriptions belong to the large names.
- "Scanning is free, cleaning is paid" is the usual free part.
- Most sell on their own site. The App Store is a second channel for a few.
- [Pearcleaner](https://github.com/alienator88/Pearcleaner), a well-known free uninstaller, has been on hold since the end of 2025. Its users need something else.

### What people complain about

- **Renewals and cancelling.** [Trustpilot reviews of MacPaw](https://ca.trustpilot.com/review/www.macpaw.com) and [an Apple forum thread](https://discussions.apple.com/thread/255891708) report charges after cancelling. MacPaw disputes some of them.
- **Paying again.** Owners of a "lifetime" CleanMyMac X license have to pay for its successor.
- **Large folders that cleaners miss.** One developer had 220 GB of "System Data" that [CleanMyMac hardly changed](https://news.ycombinator.com/item?id=46989335); caches of AI tools were behind it.
- **"Why not the known one?"** The first question under [a new cleaner](https://news.ycombinator.com/item?id=50552165) is what it does better than CleanMyMac. Many new cleaners were posted there in 2026, and almost none got attention.

These are single reports, not a survey. No useful Reddit threads were found.

## Who would pay

1. **Developers with a full disk**: Xcode, Node, Docker and AI tools. They see the value of 20 GB quickly, and dislike subscriptions. This is also the most crowded group: most of the small apps above aim at it.
2. **Careful Mac owners** who do not trust cleaners. "You see every file, and you can put it back" is written for them.
3. **Vietnamese speakers.** None of the pages read mention Vietnamese (PixelDisk has 11 languages and does not name them). It is a small group with lower prices, but one where Roly can be first.

Roly should not compete on the number of gigabytes. What sets it apart is one sentence: *a cleaner that shows every file first, and can put everything back.* PixelDisk and CoreSweep also have an undo, so it has to be better, not only present.

## License

This is not legal advice. Points for a lawyer are marked.

### What comes from Mole's source

Roly's own commits all come from one owner under two names, so the owner can license that part freely. These parts follow Mole's source, which is GPL-3.0-or-later. Mole takes contributions [without a contributor agreement](https://github.com/tw93/Mole/blob/main/CONTRIBUTING.md), so nobody, its author included, can sell another license for all of it.

| Part | What follows Mole | How sure |
|---|---|---|
| `ManagedData.swift` | Names and folders of 23 items | Certain, the file says so |
| `SystemUpkeep.swift` | The list of databases, the 100 MB and 5% limits, the order of the checks, the SQL for the download history | Certain for the limits, the file says so. The rest matches `lib/optimize/tasks.sh` closely |
| `BuildFolderRules.swift`, `BuildFolderFinder.swift`, `FolderUse.swift`, `TrackedFiles.swift` | The names of build folders, and the checks before one is listed | Certain, the files and `NOTICE.md` say so |
| `MolePreview.swift`, `ScanProgress.swift` | Section names that Mole prints | Needed to read Mole's output. Goes away with Mole |
| `CacheRules.swift` | Fixed folders of tools, and some names of apps to leave alone, are also in Mole. The approach (folder shapes, profile marks) is Roly's own | Unclear. Most are plain facts about where a tool keeps its cache |
| `StartupItem.swift` | Prefixes of security software, many of them also in Mole | Unclear, as above |

Found by comparing the text in Roly's source with Mole 1.59.1 and 1.78.0, and by reading comments and commit messages. This finds equal text, not a reworded idea.

`MoleCLI.swift` starts Mole as a separate program and reads what it prints. The [GPL FAQ](https://www.gnu.org/licenses/gpl-faq.html#MereAggregation) treats that as two programs in most cases. *Lawyer: whether this also holds for an app that is not GPL and is built around Mole's output.*

### Options

| | Sell a signed GPL build | Donations | Another license, after a rewrite | Separate paid part |
|---|---|---|---|---|
| What buyers pay for | A download that opens, updates itself and has support | Goodwill | The app | Extra features |
| Work first | None for the license | None | Replace the parts in the table above, 1 to 2 weeks | The same rewrite, plus splitting the app in two |
| Main cost | Anyone may build it, share it, or remove a license check | Little income: nobody knows the app yet | The source closes, or gets terms that forbid selling. Released versions stay GPL for good | Two products to keep up. A plug-in loaded into the app counts as one program, so it only works once Mole's parts are gone |
| Mac App Store | Doubtful. The [FSF says](https://www.fsf.org/blogs/licensing/more-about-the-app-store-gpl-enforcement) store terms conflict with the GPL. That was in 2010 | The same | Possible | Possible |
| Lawyer | Short check | No | Yes: are short lists of folder names protected at all, and is a rewrite by someone who has read the original safe? | Yes |

**Suggestion:** sell the signed GPL build first. It needs no rewrite, and shows whether anyone pays before time goes into the license. The owner has chosen to keep the GPL. Code that follows Mole's source says so, and `NOTICE.md` lists it.

For any option, Roly may not use [Mole's name](https://github.com/tw93/Mole/blob/main/TRADEMARK.md) to advertise a paid or competing product. Saying in the credits that it can work with the Mole CLI is a different matter; keep it to that.

## What is sold

One app, paid once.

- **Free:** scanning, the list of every file, live monitoring, and putting things back from History. Putting back must never cost money.
- **Paid:** moving files after a small free amount, or only the signed download itself. Under the GPL a limit in the app is an honest reminder, not a lock.
- **Updates:** all updates of the current major version. Say so before the purchase, because this is what people complain about most.

**Price: $12 to $19, suggested $15 once for 3 Macs.** Mole for Mac is the closest match, better known, and costs $19 for 2 Macs, so a new name cannot ask more. Below $10 Roly looks like the many small cleaners, and the fixed part of the payment fee eats 4 to 5% on its own. At $15 about $13.70 is left after Dodo's fees, so eight sales pay for a year of the Apple Developer Program.

This is reasoned from other prices. Nobody has been asked what they would pay.

## Where it is sold

**Own site first, Mac App Store later or never.**

The App Store takes 15% from small developers ([Small Business Program](https://developer.apple.com/app-store/small-business-program/)) and brings visitors, but its rules do not fit this app ([Review Guidelines 2.4.5](https://developer.apple.com/app-store/review/guidelines/)):

- The app must run in the sandbox. Full Disk Access [does not lift the sandbox](https://developer.apple.com/forums/thread/807142), so the user has to pick each folder in an open panel.
- Not possible there: quitting other apps, startup items, Homebrew updates, most of Maintenance, starting Mole, and updates through Sparkle.
- DaisyDisk sells in both places, and its [App Store version does less](https://daisydiskapp.com/guide/4/en/Editions).

A small App Store edition with only the disk map and caches would be a second product. It makes sense only after the first one sells.

### Payment service

A "merchant of record" is the seller on paper and pays sales tax in each country. For one person that is worth the higher fee.

| Service | Fee per sale | License keys built in |
|---|---|---|
| [Dodo Payments](https://dodopayments.com/pricing) | 4% + 40¢, 1.5% more outside the US | Yes |
| [Creem](https://www.creem.io/pricing) | 3.9% + 40¢, payouts cost at least $7 | [Yes](https://docs.creem.io/features/addons/licenses) |
| [Paddle](https://www.paddle.com/pricing) | 5% + 50¢ | Not found |
| [Polar](https://polar.sh/docs/merchant-of-record/fees) | 5% + 50¢, 1.5% more for cards from outside the US | [Yes](https://polar.sh/docs/features/benefits/license-keys) |
| Gumroad | 10% + 50¢ | Not checked |
| Lemon Squeezy | Not an option: [closes on 2027-03-31](https://www.lemonsqueezy.com/blog/saying-goodbye-to-lemon-squeezy), no new shops since 2026-11-16 | |

**Suggestion:** Dodo Payments. MacOptimize and Mole for Mac use it too. Check first which countries it pays out to.

## What blocks a first sale

| Blocker | Now | Needed | Who |
|---|---|---|---|
| macOS blocks the app | Signed with a local certificate, not notarized | Apple Developer Program ($99 a year), Developer ID, hardened runtime, notarization | Owner for the account. The scripts are ready |
| Needs Mole | Only the optional deeper cache search. Scans, build folders, Disk Usage and battery health no longer need it | Nothing for a first sale | Done |
| Bundle ID `dev.local.roly` | A placeholder | A final ID on an own domain, before the first paid copy. A change loses permissions, so it is done once | Owner picks. The move of settings is ready |
| No shop | No site, payment or license keys | One page, one payment service | Owner |
| Tested on one Mac | Apple silicon, one macOS version | A second Mac, macOS 14, a Mac without developer tools | Partly: a clean system, macOS 15 and Intel can be tested on GitHub's Macs. They no longer have macOS 14 |
| Name | "Roly" in the app, "MacTidy" in the brand notes | One name. TidyMac and Tidy My Mac already exist, so MacTidy is easy to confuse. No trademark register was searched | Owner |
| Artwork | Nothing in the repo says how the pictures were made | A note on their origin, and that they may be sold | Owner |

## Work, by value for effort

"Now" needs no decision. "Owner" needs money, an account, identity, legal advice, a price or something posted in public.

| # | Work | Why | Effort | |
|---|---|---|---|---|
| 1 | Disk Usage without Mole | A whole page was empty without Mole. Needs no rules from Mole | 1 to 2 days | Done |
| 2 | Battery health and accessories without Mole | The last use of `mo status`. Overview showed an error without Mole | Half a day | Done |
| 3 | Build and package scripts ready for Developer ID, hardened runtime and notarization | The first paid build then takes an hour, not a week | Half a day | Done, but not yet run with a real certificate |
| 4 | Join the Apple Developer Program | Nothing can be sold before this | $99 a year, a few days | Owner |
| 5 | License, model, price and name | See below | | Owner |
| 6 | Build folders without Mole | Ends the need for Mole in a scan, and makes it 7 instead of 14 seconds | 2 to 3 days | Done, after the owner chose to keep the GPL. Finds the same folders as Mole on one Mac, in 2.5 instead of 11.8 seconds |
| 7 | Tests on a clean system, macOS 15 and Intel in CI | Buyers have other Macs than ours | Half a day | Done for macOS 15 and 26 and for Intel, on every change. The virtual Intel Mac cannot draw, so there the app is built and tested but not started. macOS 14 needs a Mac or a virtual one |
| 8 | Universal build for Intel Macs | More buyers, though fewer each year. No Intel Mac to test on | Half a day | Done. It starts as Intel code on an Apple chip and passes the tests on an Intel Mac; its window was not seen on one |
| 9 | Rewrite `ManagedData` and `SystemUpkeep` | Only for another license | 1 day | Owner |
| 10 | Bundle ID, with settings carried over | Once, before the first sale | An hour | Prepared: with another ID in `scripts/build-app.sh`, Roly copies the old settings at its first start. History is kept anyway. Full Disk Access and the login item have to be turned on again. Owner picks the ID |
| 11 | Site with one page, one video, a refund rule and a privacy page | Buyers need it, and the payment service will ask for it | 2 days | [Text](site-text.md), page in [English](site/index.html) and [Vietnamese](site/vi.html), each with a video, drafted, not online. Price, address and posting: owner |
| 12 | License keys in the app | Only if there is a limit to lift | 2 days | Owner |
| 13 | Launch posts | Without them nobody knows the app | 1 day | [Drafts](launch-posts.md) in English and Vietnamese. Posting: owner |

## Choices for the owner

1. **License:** decided on 2026-12-29, Roly stays under the GPL.
2. **Apple Developer Program:** join for $99 a year (suggested, everything else waits for it).
3. **Model and price:** $15 once for 3 Macs, scanning free (suggested).
4. **Payment service:** Dodo Payments (suggested).
5. **Name:** keep Roly (suggested), and pick a domain for the bundle ID.
6. **Artwork:** where it came from, and whether it may be sold.

## Not confirmed

- Whether anyone wants to pay for Roly. This is the largest unknown.
- CleanMyMac's price on its own site (the page refused to load), and iStat Menus prices.
- Whether Apple's store terms still conflict with the GPL today.
- That Sparkle updates a copy signed with the old local certificate to one signed with a Developer ID. Its documentation allows changing the certificate or the update key, not both at once. This has to be tried before the first notarized release.
