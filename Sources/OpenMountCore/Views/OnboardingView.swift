// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors
import SwiftUI

/// First-run dependency checker: rclone (required, one-click install via
/// Homebrew or direct download) and FUSE-T (optional - the default NFS
/// engine needs no FUSE at all).
struct OnboardingView: View {
    @ObservedObject var dependencies: DependencyManager
    @ObservedObject var mounts: MountManager
    @Environment(\.dismiss) private var dismiss

    @State private var rcloneError: String?
    @State private var fuseError: String?
    @State private var rcloneWorking = false
    @State private var fuseWorking = false

    /// The error/working parameters exist for the probe harness: @State
    /// storage is copy-local for view values rendered outside a SwiftUI
    /// hierarchy, so button taps alone can never flip these branches in
    /// tests. Production callers use the defaults, which reproduce the
    /// previous initial values exactly.
    init(
        dependencies: DependencyManager,
        mounts: MountManager,
        rcloneError: String? = nil,
        fuseError: String? = nil,
        rcloneWorking: Bool = false,
        fuseWorking: Bool = false
    ) {
        self.dependencies = dependencies
        self.mounts = mounts
        _rcloneError = State(initialValue: rcloneError)
        _fuseError = State(initialValue: fuseError)
        _rcloneWorking = State(initialValue: rcloneWorking)
        _fuseWorking = State(initialValue: fuseWorking)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    rcloneSection
                    if dependencies.offersFuseEngine {
                        fuseSection
                        macFuseSection
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                Spacer()
                Button(UIStrings.skipForNow) { dismiss() }
                Button(UIStrings.done) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!dependencies.rcloneState.isOK)
                }
            .padding(16)
        }
        .frame(minWidth: 560, minHeight: 520)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(UIStrings.welcomeTitle)
                .font(.title2.weight(.bold))
            Text(UIStrings.onboardingDescription)
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: rclone

    private var rcloneSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "terminal")
                        .font(.title3)
                    Text(UIStrings.rcloneEngine)
                        .font(.callout.weight(.semibold))
                    Spacer()
                    stateBadge(dependencies.rcloneState)
                }

                switch dependencies.rcloneState {
                case .ok(let path, let version):
                    Label(UIStrings.rcloneInstalled(version, at: path), systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.caption)
                case .installing(let step):
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(step).font(.caption).foregroundColor(.secondary)
                    }
                case .failed(let message):
                    Label(message, systemImage: "xmark.circle.fill")
                        .foregroundColor(.red)
                        .font(.caption)
                case .missing:
                    Text(dependencies.bundlesRclone ? UIStrings.rcloneBundledMissing : UIStrings.rcloneIntroduction)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                case .checking:
                    ProgressView().controlSize(.small)
                }

                if rcloneError != nil {
                    Label(rcloneError ?? "", systemImage: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                        .font(.caption)
                }

                if !dependencies.bundlesRclone {
                    if rcloneWorking {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(UIStrings.working).font(.caption).foregroundColor(.secondary)
                        }
                    } else {
                        HStack(spacing: 12) {
                            Button(UIStrings.installWithHomebrew) {
                                runRcloneInstall { try await dependencies.installRcloneViaHomebrew() }
                            }
                            Button(UIStrings.downloadWithoutHomebrew) {
                                runRcloneInstall { try await dependencies.installRcloneViaDownload() }
                            }
                            .disabled(dependencies.rcloneState.isOK)
                        }
                    }
                }
            }
        }
    }

    // MARK: FUSE-T

    private var fuseSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "externaldrive")
                        .font(.title3)
                    Text(UIStrings.fuseT)
                        .font(.callout.weight(.semibold))
                    Spacer()
                    stateBadge(dependencies.fuseTState)
                }
                Text(UIStrings.fuseOptionalNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if dependencies.offersFuseInstaller {
                    if fuseError != nil {
                        Label(fuseError ?? "", systemImage: "exclamationmark.triangle")
                            .foregroundColor(.orange)
                            .font(.caption)
                    }

                    if fuseWorking {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(UIStrings.working).font(.caption).foregroundColor(.secondary)
                        }
                    } else {
                        HStack {
                            Button(UIStrings.installFuseT) {
                                fuseWorking = true
                                fuseError = nil
                                Task {
                                    do {
                                        try await dependencies.installFuseT()
                                    } catch {
                                        fuseError = error.localizedDescription
                                    }
                                    fuseWorking = false
                                }
                            }
                            .disabled(dependencies.fuseTState.isOK)
                        }
                    }
                }
            }
        }
    }

    // MARK: macFUSE info

    private var macFuseSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "internaldrive")
                        .font(.title3)
                    Text(UIStrings.macFUSE)
                        .font(.callout.weight(.semibold))
                    Spacer()
                    stateBadge(dependencies.macFuseState)
                }
                if dependencies.macFuseState.isOK {
                    Text(UIStrings.fuseDetected)
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    Text(UIStrings.macFUSENotInstalled)
                        .font(.caption).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func stateBadge(_ state: DependencyManager.State) -> some View {
        HStack(spacing: 4) {
            switch state {
            case .ok:
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                Text(UIStrings.ready).font(.caption).foregroundColor(.green)
            case .missing:
                Image(systemName: "circle.dashed").foregroundColor(.secondary)
                Text(UIStrings.notInstalled).font(.caption).foregroundColor(.secondary)
            case .installing:
                ProgressView().controlSize(.mini)
            case .failed:
                Image(systemName: "xmark.circle.fill").foregroundColor(.red)
            case .checking:
                ProgressView().controlSize(.mini)
            }
        }
    }

    private func runRcloneInstall(_ operation: @escaping () async throws -> Void) {
        rcloneWorking = true
        rcloneError = nil
        Task {
            do {
                try await operation()
            } catch {
                rcloneError = error.localizedDescription
            }
            rcloneWorking = false
        }
    }
}
