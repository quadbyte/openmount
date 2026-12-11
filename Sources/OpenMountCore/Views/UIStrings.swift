// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors

import Foundation

/// All user-facing strings in one file. Views reference these constants
/// instead of embedding text inline, which:
/// - separates presentation content from presentation structure
/// - makes localization possible (swap this file per language)
/// - lets forks rebrand every string without touching View logic
/// - keeps upstream merge conflicts to zero (upstream changes logic,
///   forks change strings, the files stay independent)
///
/// Naming: `area` + description, camelCase, no abbreviations.
/// Interpolated strings use Swift's `\(...)` syntax and take parameters.
///
/// This file is the localization-ready surface: to add a language,
/// create a `UIStrings+<lang>.swift` that overrides these constants,
/// or use `String(localized:)` with a Localizable.xcstrings catalog.
enum UIStrings {
    // MARK: - Status (Components.swift, MenuBarView.swift)

    static let mounted = "Mounted"
    static let mounting = "Mounting ..."
    static let unmounting = "Unmounting ..."
    static let unmounted = "Unmounted"
    static let external = "· external"
    static let readOnly = "RO"
    static let connected = "Connected"
    static let checking = "Checking ..."
    static let working = "Working ..."
    static let ready = "Ready"
    static let notInstalled = "Not installed"
    static let detected = "Detected"

    // MARK: - Errors (Components.swift, AddConnectionView.swift)

    static func error(_ message: String) -> String {
        "Error: \(message)"
    }
    static let connectionFailed = "Connection test failed"
    static let accountMissing = "This account's connection is missing from rclone.conf (the config may have been reset or restored). Sign in again to recreate it - then pick the account."

    // MARK: - Drive row (MenuBarView.swift)

    static let noDrivesYet = "No cloud drives yet"
    static let noDrivesHint = "Mount Google Drive, OneDrive, Dropbox, S3 or SFTP as a volume on your Mac."
    static let removeFromCloudOnly = "This deletes the connection settings (rclone remote). Files already uploaded to the cloud are untouched."
    static let removeDrive = "Remove Drive..."
    static let confirmRemoval = "Remove"
    static let forceUnmount = "Force Unmount"
    static let stopWaiting = "Stop waiting for uploads"
    static let refreshFolder = "Refresh Folder..."
    static let openInFinder = "Open in Finder"
    static let fixSignIn = "Fix sign-in..."
    static let showErrorLog = "Show Error Log"
    static let ejectAll = "Eject All"
    static let mountedCount = "mounted"
    static let settings = "Settings"
    static let quit = "Quit"

    // MARK: - Wizard (AddConnectionView.swift)

    static let addConnection = "Add Connection"
    static let back = "Back"
    static let continue_ = "Continue"
    static let addDrive = "Add Drive"
    static let testConnection = "Test Connection"
    static let cancel = "Cancel"
    static let signedIn = "Signed in - account authorized"
    static let waitingForSignIn = "Waiting for you to finish signing in ..."
    static let keepPasswordsSafe = "Keep these passwords safe - they CANNOT be recovered or reset. Losing them makes the drive's contents permanently unreadable."
    static let sshAgentTip = "Tip: if you use ssh-agent, password and key file can stay empty."
    static let everyDriveText = "Every drive mounts as a real volume under /Volumes - no full-disk syncing, files stream on demand."
    static let testingDescription = "Testing signs in, lists the root folder, and (for OAuth) refreshes the token - it verifies everything end to end before the drive is saved."

    // MARK: - Onboarding (OnboardingView.swift)

    static let rcloneEngine = "rclone engine (required)"
    static let fuseT = "FUSE-T (optional)"
    static let macFUSE = "macFUSE"
    static let getStarted = "Get Started"
    static let onboardingDescription = "Mount Google Drive, OneDrive, Dropbox, S3 and SFTP as native volumes - powered by rclone, streaming on demand, nothing synced to your whole disk."
    static let fuseDetected = "Detected. OpenMount will use it only when a drive is set to the FUSE engine."
    static let fuseBackends = "FUSE backends (optional)"

    // MARK: - Settings (SettingsView.swift)

    static let general = "General"
    static let engine = "Engine"
    static let cache = "Cache"
    static let about = "About"
    static let behavior = "Behavior"
    static let credits = "Credits"
    static let customRclone = "Custom rclone location"
    static let cacheFiles = "Cache files"
    static let clearCache = "Clear"
    static let restartNote = "By default mounts keep running when OpenMount quits (like external drives). At the next launch OpenMount adopts them again."

    // MARK: - Upload queue (QueueSheet, DriveRow)

    static let showUploadQueue = "Show Upload Queue..."
    static let noUploadsPending = "No uploads pending"
    static let noQueueEvents = "No upload retries or failures in the recent log."
    static let uploads = "Uploads"

    // MARK: - About

    static let aboutTitle = "About"
    static let license = "MIT License"
    static let version = "Version"
}
