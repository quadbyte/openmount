// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors

import SwiftUI

/// The view-copy catalog: the user-facing text the view layer shows,
/// kept in one file so a fork changes copy here and never in view
/// logic (FORKING.md, "Strings").
///
/// What belongs here: text a person reads on screen - titles, labels,
/// buttons, placeholders, tooltips, alerts, status and error text,
/// panel prompts, menu and window titles. What stays out: data (paths,
/// identifiers, rclone keys, SF Symbol names), log lines, and copy the
/// model layer owns (ProviderKind.displayName and its relatives).
///
/// Two types, chosen by the surface that renders the text:
/// - `LocalizedStringKey`: passed straight to a SwiftUI view or
///   modifier (Text, Button, Label, Toggle, Picker, a text field's
///   title, .help, .alert). SwiftUI resolves a key through the
///   localization table, so a localization translates these.
/// - `String`: text that travels any other way - AppKit (menus, panels,
///   alerts), scene titles (Window), this app's view helpers
///   (LabeledRow, PickerOption, reviewRow), and messages that pass
///   through view logic. SwiftUI shows these verbatim.
///
/// scripts/check-ui-strings.py enforces the contract in CI: no
/// user-facing literal in a view-layer file, every entry consumed in
/// Sources/, a String entry never passed where SwiftUI takes a key,
/// view tests comparing against these constants. Its header states
/// exactly what it can and cannot detect.
///
/// Naming: say what the text is or does from the reader's side
/// (`forceUnmount`, `noDrivesYet`), camelCase, no abbreviations beyond
/// those the copy itself uses. An interpolated entry is a function that
/// takes the plain values and owns every word, so pluralization stays
/// here. Each entry is one expression (no branching), which keeps the
/// coverage of a consumer the coverage of the entry.
enum UIStrings {
    // MARK: - Shared (more than one view)

    static let cancel = LocalizedStringKey("Cancel")
    static let installWithHomebrew = LocalizedStringKey("Install with Homebrew")
    static let notInstalled = LocalizedStringKey("Not installed")

    // MARK: - Menu bar (MenuBarView, MenuBarController, App.swift)

    static let readOnly = LocalizedStringKey("RO")
    static let noDrivesYet = LocalizedStringKey("No cloud drives yet")
    static let noDrivesHint = LocalizedStringKey("Mount Google Drive, OneDrive, Dropbox, S3 or SFTP as a volume on your Mac.")
    static let ejectAll = LocalizedStringKey("Eject All")
    static let addConnection = LocalizedStringKey("Add Connection")
    static let getStarted = LocalizedStringKey("Get Started")
    static let settings = LocalizedStringKey("Settings")
    static let quit = LocalizedStringKey("Quit")
    static let openInFinder = LocalizedStringKey("Open in Finder")
    static let fixSignIn = LocalizedStringKey("Fix sign-in...")
    static let refreshFolder = LocalizedStringKey("Refresh Folder...")
    static let forceUnmount = LocalizedStringKey("Force Unmount")
    static let stopWaiting = LocalizedStringKey("Stop waiting for uploads")
    static let showErrorLog = LocalizedStringKey("Show Error Log")
    static let removeDrive = LocalizedStringKey("Remove Drive...")
    static let confirmRemoval = LocalizedStringKey("Remove")
    static let removeFromCloudOnly = LocalizedStringKey("This deletes the connection settings (rclone remote). Files already uploaded to the cloud are untouched.")
    static let addCloudDrive = LocalizedStringKey("Add a cloud drive")
    static let rcloneNotInstalled = LocalizedStringKey("rclone is not installed")
    static let encryptedWithCrypt = LocalizedStringKey("Encrypted with rclone crypt")
    static let editDrive = LocalizedStringKey("Edit Drive...")
    static let editDriveHelp = LocalizedStringKey("Change this drive's name, folder, engine, cache, or schedule without removing it")
    static let fixSignInHelp = LocalizedStringKey("Opens the provider's sign-in page again and stores the fresh token for this account, then remounts")
    static let stopWaitingHelp = LocalizedStringKey("Ends the upload drain at its next check; the unmount then proceeds with the pending uploads aborted")
    static let networkOfflineBanner = "Network offline - drives may be unresponsive"
    static let refreshFoldersHint = "Eject and remount this drive in \(Brand.appName) to refresh folders."
    static let refreshFolderPanelMessage = "Choose a folder to reload its listing from the server."
    static let refreshFolderPrompt = "Refresh"
    static let aboutMenuTitle = "About \(Brand.appName)"
    static let quitMenuTitle = "Quit \(Brand.appName)"
    static let newConnectionWindowTitle = "New Connection"
    static let settingsWindowTitle = "\(Brand.appName) Settings"
    static let onboardingWindowTitle = "Get Started"

    static func rcloneProblem(_ message: String) -> String {
        "rclone problem: \(message)"
    }

    static func mountedRatio(_ mountedCount: Int, _ total: Int) -> LocalizedStringKey {
        "\(mountedCount)/\(total) mounted"
    }

    static func vfsCacheUsage(_ size: String) -> LocalizedStringKey {
        "VFS cache \(size)"
    }

    static func removeDriveTitle(_ name: String) -> LocalizedStringKey {
        "Remove \(name)?"
    }

    static func accountKeptExplanation(_ others: Int) -> LocalizedStringKey {
        "Only this drive is removed; the account's sign-in is kept because \(others) other drive\(others == 1 ? "" : "s") still use\(others == 1 ? "s" : "") it. Files already uploaded to the cloud are untouched."
    }

    static func refreshFolderPanelTitle(_ drive: String) -> String {
        "Refresh a Folder on \(drive)"
    }

    // MARK: - Add connection (AddConnectionView)

    static let connected = LocalizedStringKey("Connected")
    static let accountMissing = LocalizedStringKey("This account's connection is missing from rclone.conf (the config may have been reset or restored). Sign in again to recreate it - then pick the account.")
    static let everyDriveText = LocalizedStringKey("Every drive mounts as a real volume under /Volumes - no full-disk syncing, files stream on demand.")
    static let sshAgentTip = LocalizedStringKey("Tip: if you use ssh-agent, password and key file can stay empty.")
    static let keepPasswordsSafe = LocalizedStringKey("Keep these passwords safe - they CANNOT be recovered or reset. Losing them makes the drive's contents permanently unreadable.")
    static let back = LocalizedStringKey("Back")
    static let continue_ = LocalizedStringKey("Continue")
    static let addDrive = LocalizedStringKey("Add Drive")
    static let testConnection = "Test Connection"
    static let signedIn = LocalizedStringKey("Signed in - account authorized")
    static let waitingForSignIn = LocalizedStringKey("Waiting for you to finish signing in ...")
    static let testingDescription = LocalizedStringKey("Testing signs in, lists the root folder, and (for OAuth) refreshes the token - it verifies everything end to end before the drive is saved.")

    // MARK: - Settings (SettingsView)

    static let general = LocalizedStringKey("General")
    static let engine = LocalizedStringKey("Engine")
    static let cache = LocalizedStringKey("Cache")
    static let about = LocalizedStringKey("About")
    static let behavior = LocalizedStringKey("Behavior")
    static let customRclone = LocalizedStringKey("Custom rclone location")
    static let fuseBackends = LocalizedStringKey("FUSE backends (optional)")
    static let checking = LocalizedStringKey("Checking ...")
    static let detected = LocalizedStringKey("Detected")
    static let cacheFiles = LocalizedStringKey("Cache files")
    static let credits = LocalizedStringKey("Credits")
    static let startAtLogin = LocalizedStringKey("Start \(Brand.appName) at login")
    static let startup = LocalizedStringKey("Startup")
    static let remountOnWake = LocalizedStringKey("Re-mount drives after wake / network recovery")
    static let unmountOnQuit = LocalizedStringKey("Unmount all drives when \(Brand.appName) quits")
    static let restartNote = LocalizedStringKey("By default mounts keep running when \(Brand.appName) quits (like external drives). At the next launch \(Brand.appName) adopts them again.")
    static let showCacheUsage = LocalizedStringKey("Show VFS cache usage in the drive list")
    static let menuBar = LocalizedStringKey("Menu bar")
    static let status = LocalizedStringKey("Status")
    static let path = LocalizedStringKey("Path")
    static let checkForRcloneUpdates = LocalizedStringKey("Check for rclone updates")
    static let download = LocalizedStringKey("Download")
    static let reDetect = LocalizedStringKey("Re-detect")
    static let rclone = LocalizedStringKey("rclone")
    static let rcloneSearchOrder = LocalizedStringKey("Search order: custom path below, ~/Library/Application Support/\(Brand.supportDirectoryName)/bin, /opt/homebrew/bin, /usr/local/bin, PATH.")
    static let rclonePathPlaceholder = LocalizedStringKey("/path/to/rclone")
    static let useThisPath = LocalizedStringKey("Use this path")
    static func fuseTInstallNote(_ command: String) -> LocalizedStringKey {
        "The NFS engine works without either. FUSE-T install: \(command)"
    }
    static let notMounted = LocalizedStringKey("not mounted")
    static let cacheNoDrivesYet = LocalizedStringKey("No drives yet.")
    static let perDriveCacheUsage = LocalizedStringKey("Per-drive VFS cache usage")
    static let openCacheFolderInFinder = LocalizedStringKey("Open cache folder in Finder")
    static let clearAllVfsCaches = LocalizedStringKey("Clear all VFS caches")
    static let unmountAllBeforeClearing = LocalizedStringKey("Unmount all drives first - clearing the cache while mounted could discard pending uploads.")
    static let license = LocalizedStringKey("License")
    static let rcloneMIT = LocalizedStringKey("rclone (MIT)")
    static let project = LocalizedStringKey("Project")
    static let viewSource = LocalizedStringKey("View source")
    static let copyright = LocalizedStringKey("Copyright")
    static let openSourceNote = LocalizedStringKey("\(Brand.appName) is open source and delegates all cloud protocols to rclone. Mounts use the rclone NFS engine by default: kext-less, unprivileged, and zero-dependency. FUSE-T or macFUSE can be used instead for local-disk semantics.")
    static let howMountingWorks = LocalizedStringKey("How mounting works")
    static let rcloneWebsite = LocalizedStringKey("rclone.org")
    static let fuseTCredit = LocalizedStringKey("FUSE-T")
    static let fuseTGitHub = LocalizedStringKey("github.com/macos-fuse-t/fuse-t")
    static let fuseTLicenseNote = LocalizedStringKey("FUSE-T is free for personal use; a commercial license applies when embedding it in a product. \(Brand.appName) only installs it as a system component and drives rclone's own FUSE integration.")
    static let fuseTName = "FUSE-T (kext-less)"
    static let macFUSEName = "macFUSE (kext)"
    static let rcloneInstalledMessage = "rclone installed."
    static let rcloneUpdatedMessage = "rclone updated."
    static let cacheClearedMessage = "Cache cleared."
    static func rcloneVersion(_ version: String) -> LocalizedStringKey {
        "rclone \(version.isEmpty ? "installed" : "v\(version)")"
    }
    static func cacheExplanation(_ directory: String) -> LocalizedStringKey {
        "Each drive keeps its VFS cache in a private folder under \(directory) (excluded from Time Machine). Caps per drive are set in each drive's options (default: \(Brand.defaultCacheMaxSizeGB) GB, \(Brand.defaultCacheMaxAgeHours) h)."
    }
    static func cacheClearFailed(_ error: String) -> String {
        "Some cache files could not be removed: \(error)"
    }
    static func legacyCacheClearFailed(_ error: String) -> String {
        "Some legacy cache files could not be removed: \(error)"
    }

    // MARK: - Onboarding (OnboardingView)

    static let onboardingDescription = LocalizedStringKey("Mount Google Drive, OneDrive, Dropbox, S3 and SFTP as native volumes - powered by rclone, streaming on demand, nothing synced to your whole disk.")
    static let rcloneEngine = LocalizedStringKey("rclone engine (required)")
    static let fuseT = LocalizedStringKey("FUSE-T (optional)")
    static let working = LocalizedStringKey("Working ...")
    static let macFUSE = LocalizedStringKey("macFUSE")
    static let ready = LocalizedStringKey("Ready")
    static let welcomeTitle = LocalizedStringKey("Welcome to \(Brand.appName)")
    static let rcloneIntroduction = LocalizedStringKey("rclone is the battle-tested open-source engine behind every mount. \(Brand.appName) installs it into its own Application Support folder (no system changes).")
    static let downloadWithoutHomebrew = LocalizedStringKey("Download (no Homebrew needed)")
    static let skipForNow = LocalizedStringKey("Skip for now")
    static let done = LocalizedStringKey("Done")
    static let fuseOptionalNote = LocalizedStringKey("Optional: \(Brand.appName)'s default NFS engine needs no FUSE, no kernel extensions, and no Recovery-Mode changes. FUSE-T only matters if you prefer drives that appear as local disks instead of network volumes.")
    static let installFuseT = LocalizedStringKey("Install FUSE-T")
    static let fuseDetected = LocalizedStringKey("Detected. \(Brand.appName) will use it only when a drive is set to the FUSE engine.")
    static let macFUSENotInstalled = LocalizedStringKey("Not installed. Installing macFUSE requires lowering system security (Recovery Mode) on Apple Silicon; \(Brand.appName) never does that for you. Use the NFS engine or FUSE-T instead.")
    static func rcloneInstalled(_ version: String, at path: String) -> LocalizedStringKey {
        "Installed - rclone \(version.isEmpty ? "" : "v\(version)") at \(path)"
    }

    // MARK: - Status components (Components.swift)

    static let mounted = LocalizedStringKey("Mounted")
    static let mounting = LocalizedStringKey("Mounting ...")
    static let unmounting = LocalizedStringKey("Unmounting ...")
    static let unmounted = LocalizedStringKey("Unmounted")
    static let external = LocalizedStringKey("· external")
    static let copy = LocalizedStringKey("Copy")
    static let retryMount = LocalizedStringKey("Retry Mount")
    static let close = LocalizedStringKey("Close")
    static func engineTag(_ backend: ResolvedBackend) -> LocalizedStringKey {
        "· \(backend == .fuse ? "FUSE" : "NFS")"
    }
    static func uploadingTag(_ pending: Int) -> LocalizedStringKey {
        "· uploading \(pending)"
    }
    static func mountingElapsed(_ seconds: Int) -> LocalizedStringKey {
        "Mounting (\(seconds)s) ..."
    }
    static func waitingForUploads(_ pending: Int) -> LocalizedStringKey {
        "Waiting for \(pending) \(pending == 1 ? "upload" : "uploads") ..."
    }
    static func errorMessage(_ message: String) -> LocalizedStringKey {
        "Error: \(message)"
    }
    static func rcloneLogTitle(_ drive: String) -> LocalizedStringKey {
        "rclone log - \(drive)"
    }
}
