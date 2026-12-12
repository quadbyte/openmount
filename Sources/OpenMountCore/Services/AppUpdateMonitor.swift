// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors
import Foundation
import AppKit

/// Immutable on-disk identity of an `.app` bundle captured at launch or on a
/// later check. Reads `Info.plist` directly from disk (never `Bundle.infoDictionary`,
/// which macOS caches in RAM for the life of the process).
struct AppBundleSnapshot: Equatable, Sendable {
    let bundleURL: URL
    let executableURL: URL
    let inode: UInt64?
    let version: String?

    static func read(bundleURL: URL, executableURL: URL) -> AppBundleSnapshot {
        let inode = ((try? FileManager.default.attributesOfItem(atPath: executableURL.path))?[.systemFileNumber] as? NSNumber)?.uint64Value
        let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")
        var version: String?
        if let data = try? Data(contentsOf: plistURL),
           let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let shortVersion = dict["CFBundleShortVersionString"] as? String,
           !shortVersion.isEmpty {
            version = shortVersion
        }
        return AppBundleSnapshot(
            bundleURL: bundleURL,
            executableURL: executableURL,
            inode: inode,
            version: version
        )
    }

    static func fromBundle(_ bundle: Bundle) -> AppBundleSnapshot? {
        guard bundle.bundleURL.pathExtension == "app",
              let executableURL = bundle.executableURL else { return nil }
        return read(bundleURL: bundle.bundleURL, executableURL: executableURL)
    }
}

/// Detects when the running `.app` bundle has been replaced on disk (for
/// example by `brew upgrade --cask`, `make install`, or drag-and-drop) and
/// coordinates a mount-preserving self-restart into the updated bundle.
@MainActor
final class AppUpdateMonitor: ObservableObject {
    /// Non-nil when a replacement bundle is detected on disk. Holds the
    /// on-disk `CFBundleShortVersionString`, or `""` when replaced without a
    /// readable version string.
    @Published private(set) var installedUpdateVersion: String?
    /// True once `restartToApplyUpdate()` has spawned the relaunch helper, so
    /// `applicationShouldTerminate` preserves active mounts across the restart.
    private(set) var isRestartingForUpdate = false

    private let initial: AppBundleSnapshot?
    private let reader: (URL, URL) -> AppBundleSnapshot
    private let relauncher: ((URL) throws -> Void)?
    private let terminator: (@MainActor () -> Void)?

    init(
        initial: AppBundleSnapshot? = nil,
        reader: @escaping (URL, URL) -> AppBundleSnapshot = AppBundleSnapshot.read,
        relauncher: ((URL) throws -> Void)? = nil,
        terminator: (@MainActor () -> Void)? = nil
    ) {
        self.initial = initial
        self.reader = reader
        self.relauncher = relauncher
        self.terminator = terminator
    }

    /// Re-stats the running bundle on disk and updates `installedUpdateVersion`.
    /// Ignores transient missing-inode states while an installer is mid-swap.
    func checkForReplacedBundle() {
        guard let initial else { return }
        let current = reader(initial.bundleURL, initial.executableURL)
        guard current.inode != nil else { return }
        let inodeChanged = initial.inode != nil && current.inode != initial.inode
        let versionChanged = initial.version != nil && current.version != nil && current.version != initial.version
        if inodeChanged || versionChanged {
            installedUpdateVersion = current.version ?? ""
        } else {
            installedUpdateVersion = nil
        }
    }

    /// Spawns a detached relaunch helper targeting the exact bundle path and
    /// terminates this instance so the updated binary takes over cleanly.
    func restartToApplyUpdate() {
        guard let initial, let relauncher, let terminator else { return }
        isRestartingForUpdate = true
        do {
            try relauncher(initial.bundleURL)
            terminator()
        } catch {
            isRestartingForUpdate = false
            Log.app.error("Failed to relaunch after update: \(error.localizedDescription)")
        }
    }

    /// Launches `bundleURL` via `open -n` once `pid` exits (bounded to 10 s).
    /// Detached stdio ensures the shell survives the parent process exiting.
    nonisolated static func launchAfterExit(
        bundleURL: URL,
        pid: Int32 = ProcessInfo.processInfo.processIdentifier,
        openPath: String = "/usr/bin/open"
    ) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "i=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ \"$i\" -lt 100 ]; do /bin/sleep 0.1; i=$((i+1)); done; \"$2\" -n \"$3\"",
            "_",
            String(pid),
            openPath,
            bundleURL.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}

/// Minimal seam over `NSRunningApplication` so single-instance handoff is
/// unit-testable without spawning real Cocoa apps.
protocol TerminatableApp: AnyObject {
    var processIdentifier: pid_t { get }
    var isTerminated: Bool { get }
    @discardableResult func terminate() -> Bool
}

extension NSRunningApplication: TerminatableApp {}

/// Ensures only one `OpenMount` instance stays active when a newly installed
/// bundle is launched while an older instance is still running.
enum AppInstanceHandoff {
    @MainActor
    @discardableResult
    static func terminateOtherInstances(
        siblings: [any TerminatableApp],
        currentPID: pid_t,
        timeout: TimeInterval = 2.0,
        pollIntervalNanoseconds: UInt64 = 50_000_000
    ) async -> Int {
        let others = siblings.filter { $0.processIdentifier != currentPID && !$0.isTerminated }
        guard !others.isEmpty else { return 0 }
        for app in others {
            _ = app.terminate()
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline && others.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }
        return others.count
    }
}
