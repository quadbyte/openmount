// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors
import SwiftUI

/// Settings window: general behavior, binary management, VFS cache, about.
struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var dependencies: DependencyManager
    @ObservedObject var mounts: MountManager
    @ObservedObject var loginItem: LoginItemManager
    @ObservedObject var rclone: RcloneService

    init(
        store: ConfigStore,
        dependencies: DependencyManager,
        mounts: MountManager,
        loginItem: LoginItemManager,
        rclone: RcloneService
    ) {
        self.store = store
        self.dependencies = dependencies
        self.mounts = mounts
        self.loginItem = loginItem
        self.rclone = rclone
    }

    var body: some View {
        TabView {
            GeneralSettingsTab(store: store, loginItem: loginItem, mounts: mounts)
                .tabItem { Label(UIStrings.general, systemImage: "gearshape") }
            BinariesSettingsTab(store: store, dependencies: dependencies, rclone: rclone)
                .tabItem { Label(UIStrings.engine, systemImage: "terminal") }
            CacheSettingsTab(store: store, mounts: mounts)
                .tabItem { Label(UIStrings.cache, systemImage: "internaldrive") }
            AboutSettingsTab(
                offersFuseInstaller: dependencies.offersFuseInstaller,
                offersFuseEngine: dependencies.offersFuseEngine
            )
                .tabItem { Label(UIStrings.about, systemImage: "info.circle") }
        }
        .padding(16)
        .frame(width: 520, height: 480)
    }
}

// MARK: - General

struct GeneralSettingsTab: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var loginItem: LoginItemManager
    @ObservedObject var mounts: MountManager
    @State private var loginError: String?

    /// The state parameters exist for the probe harness (see
    /// AddConnectionView): @State storage is copy-local for view values
    /// rendered outside a SwiftUI hierarchy. The defaults reproduce the
    /// previous initial values exactly.
    init(
        store: ConfigStore,
        loginItem: LoginItemManager,
        mounts: MountManager,
        loginAtLogin: Bool = false,
        loginError: String? = nil
    ) {
        self.store = store
        self.loginItem = loginItem
        self.mounts = mounts
        _loginAtLogin = State(initialValue: loginAtLogin)
        _loginError = State(initialValue: loginError)
    }

    var body: some View {
        Form {
            Section {
                Toggle(UIStrings.startAtLogin, isOn: $loginAtLogin)
                    .onChange(of: loginAtLogin) { enabled in
                        Task {
                            do {
                                try await loginItem.setEnabled(enabled)
                                loginError = nil
                            } catch {
                                loginAtLogin = !enabled
                                loginError = error.localizedDescription
                            }
                        }
                    }
                if !loginError.isEmptyOrNil {
                    Label(loginError ?? "", systemImage: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                        .font(.caption)
                }
                Text(loginItem.statusDescription)
                    .font(.caption)
                    .foregroundColor(.secondary)
            } header: {
                Text(UIStrings.startup)
            }

            Section {
                Toggle(UIStrings.remountOnWake, isOn: $store.settings.remountOnWake)
                Toggle(UIStrings.unmountOnQuit, isOn: $store.settings.unmountAllOnQuit)
            } header: {
                Text(UIStrings.behavior)
            } footer: {
                Text(store.unmountAllOnQuitByDefault ? UIStrings.restartNoteUnmountByDefault : UIStrings.restartNote)
            }

            Section {
                Toggle(UIStrings.showCacheUsage, isOn: $store.settings.showCacheUsage)
            } header: {
                Text(UIStrings.menuBar)
            }
        }
        .formStyle(.grouped)
        .onAppear { loginAtLogin = loginItem.enabled }
    }

    @State private var loginAtLogin = false
}

private extension Optional {
    var isEmptyOrNil: Bool {
        switch self {
        case .none: return true
        case .some(let wrapped as String): return wrapped.isEmpty
        default: return false
        }
    }
}

// MARK: - Binaries

struct BinariesSettingsTab: View {
    enum StatusMessage: Equatable {
        case success(String)
        case error(String)

        var text: String {
            switch self {
            case .success(let value), .error(let value): return value
            }
        }

        var isError: Bool {
            if case .error = self { return true }
            return false
        }
    }

    @ObservedObject var store: ConfigStore
    @ObservedObject var dependencies: DependencyManager
    @ObservedObject var rclone: RcloneService

    @State private var customPath: String = ""
    @State private var working = false
    @State private var statusMessage: StatusMessage?

    /// Probe-harness state parameters (see AddConnectionView).
    init(
        store: ConfigStore,
        dependencies: DependencyManager,
        rclone: RcloneService,
        customPath: String = "",
        working: Bool = false,
        statusMessage: StatusMessage? = nil
    ) {
        self.store = store
        self.dependencies = dependencies
        self.rclone = rclone
        _customPath = State(initialValue: customPath)
        _working = State(initialValue: working)
        _statusMessage = State(initialValue: statusMessage)
    }

    var body: some View {
        Form {
            Section {
                switch dependencies.rcloneState {
                case .ok(let path, let version):
                    LabeledContent(UIStrings.status) {
                        Label(UIStrings.rcloneVersion(version), systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    }
                    LabeledContent(UIStrings.path) { Text(path).font(.caption).textSelection(.enabled) }
                    if isManaged(path) {
                        Button(UIStrings.checkForRcloneUpdates) { updateRclone() }
                            .disabled(working)
                    }
                case .missing, .failed:
                    LabeledContent(UIStrings.status) {
                        Label(UIStrings.notInstalled, systemImage: "circle.dashed")
                            .foregroundColor(.orange)
                    }
                    if !dependencies.bundlesRclone {
                        HStack {
                            Button(UIStrings.installWithHomebrew) { install(with: dependencies.installRcloneViaHomebrew) }
                            Button(UIStrings.download) { install(with: dependencies.installRcloneViaDownload) }
                        }
                        .disabled(working)
                    }
                case .installing(let step):
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(step)
                            .font(.caption).foregroundColor(.secondary)
                    }
                case .checking:
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(UIStrings.checking)
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Button(UIStrings.reDetect) {
                    Task { await dependencies.refresh(preferredRclonePath: customPath) }
                }
                .disabled(working)
            } header: {
                Text(UIStrings.rclone)
            } footer: {
                Text(dependencies.bundlesRclone ? UIStrings.rcloneBundledFooter : UIStrings.rcloneSearchOrder)
            }

            if !dependencies.bundlesRclone {
                Section {
                    TextField(UIStrings.rclonePathPlaceholder, text: $customPath)
                        .textFieldStyle(.roundedBorder)
                    Button(UIStrings.useThisPath) {
                        store.settings.preferredRclonePath = customPath.isEmpty ? nil : customPath
                        Task { await dependencies.refresh(preferredRclonePath: customPath) }
                    }
                } header: {
                    Text(UIStrings.customRclone)
                }
            }

            if dependencies.offersFuseEngine {
                Section {
                    fuseRow(state: dependencies.fuseTState, name: UIStrings.fuseTName)
                    fuseRow(state: dependencies.macFuseState, name: UIStrings.macFUSEName)
                } header: {
                    Text(UIStrings.fuseBackends)
                } footer: {
                    if dependencies.offersFuseInstaller {
                        Text(UIStrings.fuseTInstallNote(DependencyManager.brewTapCommand))
                    } else {
                        Text(UIStrings.fuseBackendsNote)
                    }
                }
            }

            if let statusMessage {
                Label(statusMessage.text, systemImage: statusMessage.isError ? "xmark.circle" : "checkmark.circle")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
        .onAppear { customPath = store.settings.preferredRclonePath ?? "" }
    }

    private func fuseRow(state: DependencyManager.State, name: String) -> some View {
        LabeledContent(name) {
            switch state {
            case .ok:
                Label(UIStrings.detected, systemImage: "checkmark.circle.fill").foregroundColor(.green)
            case .missing:
                Label(UIStrings.notInstalled, systemImage: "circle.dashed").foregroundColor(.secondary)
            default:
                ProgressView().controlSize(.small)
            }
        }
    }

    private var isManaged: (String) -> Bool {
        { path in path.hasPrefix(dependencies.managedBinDirectory.path) }
    }

    private func install(with operation: @escaping () async throws -> Void) {
        working = true
        statusMessage = nil
        Task {
            do {
                try await operation()
                statusMessage = .success(UIStrings.rcloneInstalledMessage)
            } catch {
                statusMessage = .error(error.localizedDescription)
            }
            working = false
        }
    }

    private func updateRclone() {
        working = true
        statusMessage = nil
        Task {
            do {
                try await dependencies.updateManagedRclone()
                statusMessage = .success(UIStrings.rcloneUpdatedMessage)
            } catch {
                statusMessage = .error(error.localizedDescription)
            }
            working = false
        }
    }
}

// MARK: - Cache

struct CacheSettingsTab: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var mounts: MountManager

    @State private var clearing = false
    @State private var message: String?

    /// Test seam: roots the LEGACY VFS cache lookup at an injected
    /// directory so tests never touch the real ~/Library/Caches/rclone
    /// (SystemBinaries doctrine: fixed system locations are injectable).
    /// nil = the real user home, exactly like before.
    let legacyCacheRoot: URL?

    /// Probe-harness state parameters (see AddConnectionView).
    init(
        store: ConfigStore,
        mounts: MountManager,
        legacyCacheRoot: URL? = nil,
        clearing: Bool = false,
        message: String? = nil
    ) {
        self.store = store
        self.mounts = mounts
        self.legacyCacheRoot = legacyCacheRoot
        _clearing = State(initialValue: clearing)
        _message = State(initialValue: message)
    }

    private var anyMounted: Bool {
        store.drives.contains { mounts.phase(for: $0.id) == .mounted }
    }

    var body: some View {
        Form {
            Section {
                ForEach(store.drives) { drive in
                    LabeledContent(drive.name) {
                        if let bytes = mounts.runtime(for: drive.id).cacheBytes,
                           mounts.phase(for: drive.id) == .mounted {
                            Text(SizeFormatter.string(fromBytes: bytes))
                        } else {
                            Text(UIStrings.notMounted).foregroundColor(.secondary)
                        }
                    }
                }
                if store.drives.isEmpty {
                    Text(UIStrings.cacheNoDrivesYet).foregroundColor(.secondary)
                }
            } header: {
                Text(UIStrings.perDriveCacheUsage)
            }

            Section {
                Button(UIStrings.openCacheFolderInFinder) {
                    NSWorkspace.shared.open(cacheDirectory)
                }
                Button(UIStrings.clearAllVfsCaches, role: .destructive) {
                    Task { await clearCaches() }
                }
                .disabled(anyMounted || clearing)
                if anyMounted {
                    Text(UIStrings.unmountAllBeforeClearing)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                if let message {
                    Text(message).font(.caption)
                }
            } header: {
                Text(UIStrings.cacheFiles)
            } footer: {
                Text(UIStrings.cacheExplanation(cacheDirectory.path))
            }
        }
        .formStyle(.grouped)
    }

    private var cacheDirectory: URL {
        store.directory.appendingPathComponent("cache", isDirectory: true)
    }

    /// rclone's pre-0.2.0 default location; cleared once so nothing is
    /// orphaned after the per-drive cache relocation. The home root is
    /// injectable so tests point it at a temp tree.
    private var legacyCacheDirectory: URL {
        let home = legacyCacheRoot ?? FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Library/Caches/rclone", isDirectory: true)
    }

    private func clearCaches() async {
        clearing = true
        defer { clearing = false }
        let fm = FileManager.default
        var removed = true

        // Per-drive cache directories (vfs + vfsMeta live inside each).
        for drive in store.drives {
            let url = store.driveCacheDirectory(driveID: drive.id)
            do {
                if fm.fileExists(atPath: url.path) {
                    try fm.removeItem(at: url)
                }
            } catch {
                removed = false
                message = UIStrings.cacheClearFailed(error.localizedDescription)
            }
        }

        // One-time cleanup of the abandoned default location.
        for sub in ["vfs", "vfsMeta"] {
            let url = legacyCacheDirectory.appendingPathComponent(sub, isDirectory: true)
            do {
                if fm.fileExists(atPath: url.path) {
                    try fm.removeItem(at: url)
                }
            } catch {
                removed = false
                message = UIStrings.legacyCacheClearFailed(error.localizedDescription)
            }
        }
        if removed {
            message = UIStrings.cacheClearedMessage
        }
    }
}

// MARK: - About

struct AboutSettingsTab: View {
    let offersFuseInstaller: Bool
    let offersFuseEngine: Bool

    init(
        offersFuseInstaller: Bool = Brand.offersFuseInstaller,
        offersFuseEngine: Bool = Brand.offersFuseEngine
    ) {
        self.offersFuseInstaller = offersFuseInstaller
        self.offersFuseEngine = offersFuseEngine
    }

    /// Bundle version (CFBundleShortVersionString); falls back for
    /// bundle-less dev runs.
    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(Brand.appName) { Text(appVersion) }
                LabeledContent(UIStrings.license) { Text(Brand.license) }
                LabeledContent(UIStrings.engine) { Text(UIStrings.rcloneMIT) }
                LabeledContent(UIStrings.project) { Link(UIStrings.viewSource, destination: URL(string: Brand.repositoryURL)!) }
                LabeledContent(UIStrings.copyright) { Text(Brand.copyright) }
            } header: {
                Text(UIStrings.about)
            } footer: {
                Text(Brand.tagline)
            }
            Section {
                Text(offersFuseEngine ? UIStrings.openSourceNote : UIStrings.openSourceNoteNFSOnly)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(UIStrings.howMountingWorks)
            }
            Section {
                LabeledContent(UIStrings.rclone) { Link(UIStrings.rcloneWebsite, destination: URL(string: "https://rclone.org")!) }
                if offersFuseEngine {
                    LabeledContent(UIStrings.fuseTCredit) { Link(UIStrings.fuseTGitHub, destination: URL(string: "https://github.com/macos-fuse-t/fuse-t")!) }
                }
            } header: {
                Text(UIStrings.credits)
            } footer: {
                if offersFuseEngine {
                    if offersFuseInstaller {
                        Text(UIStrings.fuseTLicenseNote)
                    } else {
                        Text(UIStrings.fuseTDetectOnlyLicenseNote)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
