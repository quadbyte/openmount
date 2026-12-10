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

    // MARK: - Onboarding (OnboardingView)

    static let onboardingDescription = LocalizedStringKey("Mount Google Drive, OneDrive, Dropbox, S3 and SFTP as native volumes - powered by rclone, streaming on demand, nothing synced to your whole disk.")
    static let rcloneEngine = LocalizedStringKey("rclone engine (required)")
    static let fuseT = LocalizedStringKey("FUSE-T (optional)")
    static let working = LocalizedStringKey("Working ...")
    static let macFUSE = LocalizedStringKey("macFUSE")
    static let ready = LocalizedStringKey("Ready")

    // MARK: - Status components (Components.swift)

    static let mounted = LocalizedStringKey("Mounted")
    static let mounting = LocalizedStringKey("Mounting ...")
    static let unmounting = LocalizedStringKey("Unmounting ...")
    static let unmounted = LocalizedStringKey("Unmounted")
    static let external = LocalizedStringKey("· external")
}
