# Text for the site

A draft for the page that sells Roly, the refund rule and the privacy page. Nothing here is online.

A first version of the page is in [site/index.html](site/index.html). It is one file with its pictures beside it, so any web host can serve the folder, GitHub Pages too. It leaves out the price, the refund rule and the contact address, because those are not decided, and it describes the version after 0.6.0. Its pictures show made-up files. To see it, open the file in a browser.
 Words in [brackets] wait for the owner: see "Choices for the owner" in [commercial-plan.md](commercial-plan.md).

What the page says about the app was checked in the code on 2026-12-30. Check it again before it goes online, and whenever the app starts to use the network for something new.

## Main page

**Title:** Clean up your Mac without the worry

**Under it:** Roly shows every file and folder before it moves one, and can put it back from the Trash.

**Buttons:** Buy for [$15, once] · Download and scan for free

**Three points**

1. **See it first.** What a scan finds is in a list you can open and search. Nothing in it is selected for you.
2. **Change your mind.** What you remove goes to the Trash, never straight to nothing. ⌘Z puts back the last move, and History any file or group, as long as the Trash still has them.
3. **It stays on your Mac.** No account, no tracking. The names, sizes and contents of your files are never sent anywhere.

**What it finds**

- Caches, logs and old installers
- Build folders and the caches of developer tools
- Data left behind by apps you removed
- Duplicate files, and large files and downloads you have not opened in a long time
- Old Claude Code, Codex and Cursor sessions

**Also in the app:** a map of your disk, uninstalling apps with their data, app updates, startup items, and live memory, CPU, battery and temperature.

**Video:** [site/demo.mp4](site/demo.mp4), 25 seconds, no sound, made with a made-up home folder. The plan was: 30 seconds, no voice. Scan, open a group, look at a file, move it, open History, put it back. The last step is the one that other cleaners do not show.

## Questions and answers

**Do I pay every year?**
No. You pay once and get every update of version [1]. If there is a version [2] one day, version [1] keeps working.

**On how many Macs?**
[Three] of your own.

**What does the free download do?**
It scans, shows every file and folder it found, and puts back what you moved. [What costs money: to be decided.]

**Which Macs?**
macOS 14 Sonoma or later, on Apple silicon. [Intel: say so only after it was tried on one.]

**Does it need Full Disk Access?**
No. Without it some caches and leftovers are missing from the results, and Roly says so. macOS may also ask before Roly reads a folder such as Downloads.

**Will my Mac be faster?**
Do not expect that. A cleaner gives you space back. Roly also shows which apps use the most memory and power, and that is more often why a Mac is slow.

**Is it open source?**
Yes, under the GPL. You may read, change and build it yourself. The price is for the signed app that updates itself, and for the work on it. [Only if the license stays.]

**How much space will I get back?**
It depends on what you use the Mac for. That is why the scan is free.

## Refunds

If Roly is not for you, write to [address] within [14] days of buying it and you get all your money back. You do not have to say why. The payment service sends the money to the card or account you paid with.

This does not limit the rights you have by law where you live.

## Privacy

Last changed: [date]

**In short:** Roly has no account, no ads and no tracking. The names, sizes and contents of your files never leave your Mac.

**What stays on your Mac**

Roly keeps its settings, the History of what you moved, the folders you chose to skip, and the last sizes and results it showed. They are in `~/Library/Application Support/Roly` and in its settings file. The project folders you add in Settings are in `~/.config/mole/purge_paths`, a file that the Mole tool reads too. Delete them, and they are gone. We cannot see them.

**When Roly uses the internet**

| When | Whom it asks | What is sent |
|---|---|---|
| Once a day if you allow it, or when you click Check Now | GitHub, for a new version of Roly. The update comes from there too | A normal web request |
| When you click Check on the Updates page | Apple's App Store, for apps you got there | The ID of each of these apps and the region set on your Mac |
| The same click | The address that each other app uses for its own updates, sometimes GitHub | A normal web request to that address |
| The same click, or when you update an app or tool with Homebrew | Homebrew, if you have it, and the sites it downloads from | What Homebrew itself sends. It has usage statistics of its own, which you can turn off there |
| When you choose Report a Problem in the Help menu | GitHub, in your browser | The page address holds the version of Roly and of macOS, the kind of Mac and the language. Nothing is posted until you send it there |
| When you start the speed test | Apple's network test, which is part of macOS | Test data |
| When you click a link, such as What's New or Open App Store | That page, in your browser or the App Store | What your browser or the App Store sends |

Like any website, the other side sees your IP address and which program asks. We get none of this.

The Mole command line tool is a separate program. If you installed it, Roly can start it to look for more files. [Remove this once Roly no longer uses it.]

**When you buy**

[Payment service] is the seller. It handles your payment and keeps your name, email address and payment details under its own privacy policy. We see your name, email address, country and what you bought, so that we can help you and send refunds. We never see your card number.

**When you write to us**

We keep the message to answer it. Ask, and we delete it.

**Contact:** [name or company, address, email]

## Before this goes online

- Have a lawyer read the refund and privacy parts for the countries you sell to. This is a draft, not legal advice.
- Check what the payment service shows the seller about a buyer.
- Take the screenshots again with the version that is sold. Use a made-up home folder, so that no real file names show.
- Decide where buyers write to. Report a Problem opens a public GitHub issue, which not every buyer wants.
- Do not use Mole's name to advertise the app.
