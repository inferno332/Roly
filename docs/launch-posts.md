# Drafts for the launch

Nothing here is posted. Words in [brackets] wait for the owner. Post only after a release that opens without the macOS warning: most people who see that warning do not come back.

Write as yourself, say that you made it, and stay near the thread for the first hours. Read the rules of each place on the day, because they change.

## Order

1. A few people you know, one week before. Ask what they did not understand, not whether they like it.
2. Vietnamese groups. The app speaks Vietnamese, and the first questions are easier to answer there.
3. r/macapps.
4. Show HN, on a weekday morning in the US.
5. Product Hunt last, if the others went well.

One place per day, so that each question gets an answer.

## Show HN

**Title:** Show HN: Roly – a Mac cleaner that shows what it will move and can put it back

> I made Roly because I never trusted cleaners. They show a large number and a button, and I could not tell what would be gone.
>
> Roly lists every file and folder first, with the path. Nothing in a scan is selected for you. What you pick goes to the Trash, and History can put back one file or all of it, as long as the Trash still has it.
>
> It looks for caches, build folders of old projects, data of apps you removed, duplicates, and old Claude Code, Codex and Cursor sessions. A cache of an app that is open stays locked until you quit it. There is also a disk map, an uninstaller, and live CPU, memory and temperature.
>
> It is native SwiftUI for macOS 14 and later on Apple silicon, open source under the GPL, with no account and no tracking. Some rules follow Mole, a command line cleaner that I used before. Roly is not affiliated with it.
>
> It will not make your Mac faster. It gives you space back.
>
> [Price in one sentence.] Code: https://github.com/inferno332/Roly
>
> I would most like to hear about things it lists that it should not.

## r/macapps

**Title:** I made Roly, a Mac cleaner where you see everything first and can undo it

> Hi, I am the developer.
>
> Most cleaners show a number and ask you to trust it. Roly shows the list. You open a group, see the paths, pick what you want, and it goes to the Trash. If something was wrong, History puts it back, as long as you have not emptied the Trash.
>
> - Caches, logs, old installers, duplicates, large files
> - Build folders and developer caches (Xcode, npm, Homebrew)
> - Data that removed apps left behind
> - Disk map, uninstaller, app updates, startup items, live memory and CPU
>
> macOS 14 or later on Apple silicon, English and Vietnamese. No account, no tracking, open source.
>
> **Price:** [price, and what is free]. **Link:** [site]
>
> What would make you trust a cleaner?

## Product Hunt

**Tagline (60 characters at most):** The Mac cleaner that shows it first and can undo it

> Roly finds caches, old build folders, leftovers and duplicates on your Mac. You see every file and folder before anything moves, nothing in a scan is selected for you, and History can put it back from the Trash. Native, open source, no account.

## Tiếng Việt

**Tiêu đề:** Mình làm Roly, app dọn máy Mac cho xem trước khi dọn và khôi phục lại được

> Mình làm Roly vì không yên tâm với mấy app dọn máy: hiện một con số thật to, một nút bấm, còn xoá những gì thì không biết.
>
> Roly liệt kê từng tệp, từng thư mục kèm đường dẫn. Quét xong app không chọn sẵn gì cả. Bạn chọn gì thì thứ đó vào Thùng rác, và khi chưa dọn Thùng rác, trang Lịch sử lấy lại được từng tệp hoặc cả nhóm.
>
> Roly tìm được:
>
> - Bộ nhớ đệm, nhật ký, bộ cài cũ, tệp trùng, tệp lớn lâu không mở
> - Thư mục build và bộ nhớ đệm của Xcode, npm, Homebrew
> - Dữ liệu còn sót của ứng dụng đã xoá
> - Phiên cũ của Claude Code, Codex, Cursor
>
> Ngoài ra có bản đồ ổ đĩa, gỡ ứng dụng, cập nhật ứng dụng, theo dõi RAM và CPU. Giao diện có tiếng Việt, chạy từ macOS 14 trên máy dùng chip Apple, mã nguồn mở, không cần tài khoản, không theo dõi.
>
> App không làm máy nhanh hơn, chỉ trả lại dung lượng.
>
> [Giá, phần nào miễn phí.] Tải ở đây: [link]
>
> Bạn nào dùng thử mà thấy app liệt kê thứ không nên dọn thì báo mình nhé.

## Answers to have ready

**Why not CleanMyMac, or the free command line tools?**
CleanMyMac does more, and it is a good app. A command line tool is great if you like the terminal. Roly is for people who want to see the files in a window and be able to undo.

**Is it safe?**
Files only go to the Trash, after you confirmed it. Roly refuses to move your keychains, your mail, your Photos library and iCloud Drive. Two things to know: when you uninstall an app, the data named after it is already ticked, so look at the list. And files on a Desktop or in Documents that iCloud syncs can be listed. Clean Up marks them, because moving one removes it from your other devices too. If you find a row that should not be there, please report it: that is a bug.

**Why does it want Full Disk Access?**
It does not need it. Without it some caches and leftovers are missing from the results, and Roly says so. macOS may also ask before Roly reads a folder such as Downloads.

**Why pay for something that is open source?**
You can build it yourself for free. The price is for the signed app that updates itself, and for the time that goes into it. [Only if it is sold.]

**Does it send anything home?**
No, we get nothing. When you check your apps for updates, Apple gets the IDs of your App Store apps, and other makers get a request to their update address. The page about privacy lists every time it uses the internet.

**It wants to delete something important!**
Thank them, ask for the path, and fix that first. One such report counts more than ten new features.
