// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Only what a man page, the maker of the program or another solid public source says. Without one, a program has no note.
/// The parts are short, as an older compiler needs too long for one long list.
extension ProgramNote {
    static let macOS: [ProgramNote] = [screen, search, photosAndCloud, intelligence, safety, devices, system, reports, web].flatMap { $0 }

    private static let screen: [ProgramNote] = [
        .init("WindowServer", does: "Draws every window on the screen and passes each click to the right app.",
              also: "Many windows, Spaces or displays make it use more."),
        .init("NotificationCenter", does: "Shows your notifications and widgets."),
        .init("usernoted", does: "Handles the notifications of all apps."),
        .init("ControlCenter", does: "Shows the system controls in the menu bar."),
        .init("MenuBarAgent", does: "Runs the menu bar."),
        .init("chronod", does: "Updates the content of widgets, including some that you do not show."),
        .init("loginwindow", does: "Logs you in and out, and shows the window for Force Quit."),
    ]

    private static let search: [ProgramNote] = [
        .init("mds", does: "Runs the index that Spotlight searches.",
              also: "Busy while Spotlight reads new files or a newly connected drive."),
        .init("mds_stores", does: "Writes what Spotlight finds to its index.",
              also: "Busy while Spotlight reads new files or a newly connected drive."),
        .init("mdworker", "mdworker_shared", does: "Reads new and changed files for Spotlight.",
              also: "Busy while Spotlight reads new files or a newly connected drive."),
        .init("corespotlightd", does: "Keeps the Spotlight index of what is inside your apps."),
        .init("suggestd", does: "Looks for contacts and events in Mail, Messages and other apps, to suggest them."),
    ]

    private static let photosAndCloud: [ProgramNote] = [
        .init("bird", does: "Looks after the documents you keep in iCloud."),
        .init("cloudd", does: "Syncs the data that apps keep in iCloud."),
        .init("fileproviderd", does: "Connects Finder with cloud storage such as iCloud Drive."),
        .init("nsurlsessiond", does: "Downloads and uploads files for apps in the background."),
        .init("cloudphotod", does: "Does the work of iCloud Photos."),
        .init("photolibraryd", does: "Handles every request to your photo library."),
        .init("photoanalysisd", does: "Looks for people, objects and scenes in your photos, and prepares Memories.",
              also: "Busy until it has gone through the whole photo library."),
        .init("mediaanalysisd", does: "Finds text and objects in pictures, for Live Text and Visual Look Up.",
              also: "It works when you open a picture, and later again for Spotlight."),
    ]

    private static let intelligence: [ProgramNote] = [
        .init("assistantd", does: "Runs Siri."),
        .init("modelmanagerd", does: "Manages the AI models of macOS and the requests to them."),
        .init("generativeexperiencesd", does: "Summarizes and writes text on this Mac."),
        .init("duetexpertd", does: "Adapts parts of macOS to how you use this Mac."),
        .init("mobileassetd", does: "Downloads parts of macOS that do not come with it, such as languages and Siri voices."),
    ]

    private static let safety: [ProgramNote] = [
        .init("softwareupdated", does: "Runs the software updates of macOS."),
        .init("syspolicyd", does: "Decides whether an app may be installed or opened."),
        .init("XProtect", "XprotectService", "xprotectd", does: "Looks for known malware and blocks it.",
              also: "Busy when an app is new or has changed, and during its regular scans."),
        .init("trustd", does: "Checks the certificates of websites and apps."),
        .init("tccd", does: "Keeps track of which apps may use your files, camera and other private data."),
        .init("secd", "securityd", does: "Guards the passwords and keys in your keychain."),
    ]

    private static let devices: [ProgramNote] = [
        .init("airportd", "WiFiAgent", does: "Manages the Wi-Fi connection."),
        .init("com.apple.DriverKit-AppleBCMWLAN", does: "The driver of the Wi-Fi chip. macOS runs it as a process of its own."),
        .init("mDNSResponder", does: "Looks up internet addresses and finds devices on your network."),
        .init("locationd", does: "Finds out where this Mac is, and which apps may know."),
        .init("searchpartyd", does: "Helps to find lost Apple devices with Find My, even when they are offline."),
        .init("sharingd", does: "Runs AirDrop, Handoff and the shared computers in Finder."),
        .init("rapportd", does: "Connects this Mac with your other Apple devices, for example to take a call."),
        .init("apsd", does: "Receives push notifications from Apple."),
        .init("coreaudiod", does: "Handles the sound of all apps."),
        .init("replayd", does: "Records or broadcasts the screen when an app asks for it."),
        .init("com.apple.cmio.registerassistantservice", does: "Registers plug-ins that give apps pictures and sound from cameras."),
    ]

    private static let system: [ProgramNote] = [
        .init("launchd", does: "The first process to run. It starts and manages the others."),
        .init("runningboardd", does: "Keeps apps and their helpers running while they are needed."),
        .init("fseventsd", does: "Keeps a record of changed folders, for backups and other apps."),
        .init("distnoted", does: "Passes messages between running apps."),
        .init("cfprefsd", does: "Reads and saves the settings of apps."),
        .init("containermanagerd", does: "Keeps the files of sandboxed apps in folders of their own."),
        .init("opendirectoryd", does: "Looks up user accounts and checks their passwords."),
        .init("iconservicesagent", does: "Draws the icons of apps and files."),
        .init("deleted", does: "Frees up space when the disk is almost full, by asking parts of macOS to clear what they can spare."),
        .init("backupd", "backupd-helper", does: "Makes the Time Machine backups."),
    ]

    private static let reports: [ProgramNote] = [
        .init("dasd", does: "Decides when background work may run.", also: "It holds work back while the Mac is hot or busy."),
        .init("logd", does: "Collects and stores the log messages of macOS and apps."),
        .init("diagnosticd", does: "Passes on log messages live, for example to Console.", also: "Busy while Console shows them."),
        .init("analyticsd", does: "Collects diagnostics and usage data, if you allowed it."),
        .init("ReportCrash", does: "Writes a report when an app crashes."),
        .init("spindump", does: "Writes a report when an app that does not respond is force quit."),
    ]

    private static let web: [ProgramNote] = [
        .init("com.apple.WebKit.WebContent", does: "Shows web pages in Safari and other apps.",
              also: "Web pages load in processes of their own, so there can be many."),
        .init("com.apple.WebKit.GPU", does: "Draws graphics and plays video for web pages."),
        .init("com.apple.WebKit.Networking", does: "Loads web pages from the network and keeps their cache."),
    ]

    /// Background helpers of widely used apps.
    static let helpers: [ProgramNote] = updaters + services

    private static let updaters: [ProgramNote] = [
        .init("GoogleUpdater", "GoogleSoftwareUpdateAgent", labels: ["com.google.GoogleUpdater", "com.google.keystone"],
              does: "Google's updater for Chrome and its other apps.",
              also: "When it is off, they may miss security fixes until you update them yourself."),
        .init("EdgeUpdater", labels: ["com.microsoft.EdgeUpdater"], does: "Microsoft's updater for Edge.",
              also: "When it is off, Edge may miss security fixes until you update it yourself."),
        .init("Microsoft AutoUpdate", "Microsoft Update Assistant", labels: ["com.microsoft.update.agent", "com.microsoft.autoupdate"],
              does: "Microsoft's updater for Word, Excel and its other apps.",
              also: "When it is off, these apps may show an error and ask you to turn it on again."),
        .init("DropboxMacUpdate", labels: ["com.dropbox.DropboxMacUpdate"], does: "The updater of Dropbox. It also runs while Dropbox is closed."),
        .init("Acrobat Update Helper", labels: ["com.adobe.ARMDC", "com.adobe.ARMDCHelper"], does: "Adobe's updater for Acrobat and Acrobat Reader."),
        .init(labels: ["com.logi.optionsplus.updater", "com.logi.ghub.updater"], does: "Logitech's updater for Options+ and G HUB."),
        .init(labels: ["us.zoom.ZoomDaemon"], does: "Installs updates of Zoom without asking for your password."),
    ]

    private static let services: [ProgramNote] = [
        .init("CCXProcess", labels: ["com.adobe.ccxprocess"], does: "Brings tutorials, stock templates and filters to the apps of Adobe."),
        .init("Core Sync", does: "Syncs files and other content of Adobe Creative Cloud."),
        .init("AGSService", labels: ["com.adobe.agsservice"], does: "Adobe Genuine Service. It checks whether the Adobe apps on this Mac are genuine.",
              also: "It removes itself with the last Adobe app."),
        .init(labels: ["com.microsoft.office.licensingV2.helper"], does: "Activates an Office that was bought once, for everyone who uses this Mac."),
        .init("com.docker.vmnetd", labels: ["com.docker.vmnetd"], does: "Lets Docker use network ports below 1024.",
              also: "Newer versions of Docker Desktop can use them without it."),
        .init("CloudflareWARP", labels: ["com.cloudflare.1dot1dot1dot1.macos.warp.daemon"], does: "Makes the connection of Cloudflare WARP. The app itself is only its window."),
        .init("logioptionsplus_agent", labels: ["com.logi.optionsplus", "com.logi.ghub"], does: "Lets Logitech's apps find your mouse, keyboard and other devices.",
              also: "When it is off, your settings for them stop working and the app does not finish loading."),
        .init(labels: ["com.wacom.wacomtablet"], does: "The driver of Wacom tablets.", also: "When it is off, this Mac may not recognize the tablet."),
        .init("bzserv", "bztransmit", "bzbmenu", labels: ["com.backblaze"], does: "Finds new and changed files for the Backblaze backup and uploads them.",
              also: "The backup needs it to work."),
        .init(labels: ["homebrew.mxcl"], does: "A service that you started with Homebrew.", also: "When it is off, it no longer starts when you log in."),
    ]
}
