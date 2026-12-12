// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors
import Testing
import Foundation
import SwiftUI

#if canImport(OpenMount)
@testable import OpenMount
#endif

/// OnboardingView rendering coverage: every rclone dependency state
/// (checking, missing, ok, installing, failed), the FUSE-T install
/// button flow, the macFUSE section, and the @State error/working
/// branches (driven through the probe-only init parameters, since
/// @State storage is copy-local for probe-rendered views).
@MainActor
@Suite
struct OnboardingViewTests {

    // MARK: - Helpers

    private func waitFor(_ timeout: TimeInterval = 60, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private func isFailed(_ state: DependencyManager.State) -> Bool {
        if case .failed = state { return true }
        return false
    }

    private func isInstalling(_ state: DependencyManager.State) -> Bool {
        if case .installing = state { return true }
        return false
    }

    private func displayString(_ text: Text) -> String {
        let key = ViewProbe.textString(text)
        if !key.isEmpty { return key }
        for child in Mirror(reflecting: text).children where child.label == "storage" {
            for inner in Mirror(reflecting: child.value).children where inner.label == "verbatim" {
                return inner.value as? String ?? ""
            }
        }
        return key
    }

    private func allTexts(in view: Any) -> [String] {
        ViewProbe.findAll(view, of: Text.self).map(displayString)
    }

    private func makeMounts(_ fx: Fixtures) -> MountManager {
        let store = ConfigStore(directory: fx.root)
        let rclone = RcloneService(
            configURL: fx.root.appendingPathComponent("rclone.conf"),
            binaries: fx.fakeBinaries([:])
        )
        let dependencies = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        return MountManager(store: store, rclone: rclone, dependencies: dependencies)
    }

    private func makeView(
        _ dependencies: DependencyManager,
        _ fx: Fixtures,
        rcloneError: String? = nil,
        fuseError: String? = nil,
        rcloneWorking: Bool = false,
        fuseWorking: Bool = false
    ) -> OnboardingView {
        OnboardingView(
            dependencies: dependencies,
            mounts: makeMounts(fx),
            rcloneError: rcloneError,
            fuseError: fuseError,
            rcloneWorking: rcloneWorking,
            fuseWorking: fuseWorking
        )
    }

    // MARK: - Dependency state branches

    @Test func checkingStateRendersSectionsThenMissingAfterRefresh() async {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        let view = makeView(dependencies, fx)

        // Fresh state is .checking: bare ProgressViews, no install copy.
        let checkingTexts = allTexts(in: view.body)
        #expect(checkingTexts.contains(UIStrings.welcomeTitle.displayString))
        #expect(checkingTexts.contains(UIStrings.rcloneEngine.displayString))
        #expect(checkingTexts.contains(UIStrings.fuseT.displayString))
        #expect(checkingTexts.contains(UIStrings.macFUSE.displayString))
        // The rclone section has no install copy while checking; the
        // FUSE-T and macFUSE badges already read "Not installed".
        #expect(!checkingTexts.contains { $0.contains("rclone is the battle-tested open-source engine") })

        // Buttons render before OK: Skip works, Done is disabled.
        let checkingButtons = ViewProbe.buttons(in: view.body).compactMap(\.labelText)
        #expect(checkingButtons.contains(UIStrings.skipForNow.displayString))
        #expect(checkingButtons.contains(UIStrings.done.displayString))

        await dependencies.refresh()
        let missingTexts = allTexts(in: view.body)
        #expect(missingTexts.contains(UIStrings.notInstalled.displayString))
        #expect(missingTexts.contains { $0.contains("rclone is the battle-tested open-source engine") })
        #expect(missingTexts.contains { $0.contains("\(Brand.appName)'s default NFS engine needs no FUSE") })

        // Skip and Done call the default dismiss action (a safe no-op
        // outside a presentation context).
        let buttons = ViewProbe.buttons(in: view.body)
        buttons.first { $0.labelText == UIStrings.skipForNow.displayString }?.tap()
        buttons.first { $0.labelText == UIStrings.done.displayString }?.tap()
    }

    @Test func okStateRendersReadyBadgeAndInstallButtonsStayReachable() async {
        let fx = Fixtures()
        defer { fx.cleanup() }
        // Stubbed session with no registered replies: the download flow
        // fails fast at transport (or at the missing unzip binary if a
        // parallel suite's stubs overlap) without touching the network.
        let dependencies = DependencyManager(
            directory: fx.root,
            binaries: fx.fakeBinaries(["rclone": "#!/bin/bash\necho 'rclone v1.2.3'\n"]),
            session: StubbedSession.make()
        )
        await dependencies.refresh()
        let view = makeView(dependencies, fx)

        let texts = allTexts(in: view.body)
        #expect(texts.contains(UIStrings.ready.displayString))
        #expect(texts.contains { $0.contains("Installed - rclone v1.2.3 at ") })
        #expect(ViewProbe.imageSymbols(in: view.body).contains("checkmark.circle.fill"))

        // Tapping the Homebrew button with no brew around throws
        // brewNotFound before any state change; the Download button runs
        // a real download flow against the stubbed transport.
        let buttons = ViewProbe.buttons(in: view.body)
        buttons.first { $0.labelText == UIStrings.installWithHomebrew.displayString }?.tap()
        let download = buttons.first { $0.labelText == UIStrings.downloadWithoutHomebrew.displayString }
        download?.tap()
        await waitFor { isFailed(dependencies.rcloneState) }
        #expect(isFailed(dependencies.rcloneState))
    }

    @Test func installingStateShowsStepProgressThenFails() async {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(
            directory: fx.root,
            binaries: fx.fakeBinaries(["brew": "#!/bin/bash\nsleep 1\necho 'brew exploded' >&2\nexit 1"])
        )
        let task = Task { try? await dependencies.installRcloneViaHomebrew() }

        await waitFor { isInstalling(dependencies.rcloneState) }
        let view = makeView(dependencies, fx)
        let texts = allTexts(in: view.body)
        #expect(texts.contains("Installing rclone with Homebrew ..."))
        #expect(ViewProbe.progressLabels(in: view.body).contains(""))

        await task.value
        await waitFor { isFailed(dependencies.rcloneState) }
        let failedTexts = allTexts(in: makeView(dependencies, fx).body)
        #expect(failedTexts.contains("Install failed: brew exploded"))
        #expect(ViewProbe.imageSymbols(in: makeView(dependencies, fx).body).contains("xmark.circle.fill"))
    }

    @Test func errorAndWorkingBranchesRenderThroughInitInjection() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        let view = makeView(
            dependencies, fx,
            rcloneError: "stale sign-in",
            fuseError: "fuse install failed",
            rcloneWorking: true,
            fuseWorking: true
        )
        let texts = allTexts(in: view.body)
        #expect(texts.contains("stale sign-in"))
        #expect(texts.contains("fuse install failed"))
        #expect(texts.contains(UIStrings.working.displayString))
        #expect(ViewProbe.progressLabels(in: view.body).contains(""))
        // Working branches replace the install buttons.
        let labels = ViewProbe.buttons(in: view.body).compactMap(\.labelText)
        #expect(!labels.contains(UIStrings.installWithHomebrew.displayString))
        #expect(!labels.contains(UIStrings.installFuseT.displayString))
    }

    @Test func fuseTInstallButtonRunsAndSurfacesFailure() async {
        let fx = Fixtures()
        defer { fx.cleanup() }
        // No stub registered for the release lookup: the request fails at
        // transport (or, if a parallel suite's stubs overlap, at the
        // missing unzip/installer binaries). Either way installFuseT
        // throws, the button's task records the error, and the badge
        // shows failure. Never register the shared GitHub prefix here -
        // DependencyManagerMoreTests owns its canned replies.
        let dependencies = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]), session: StubbedSession.make())
        let view = makeView(dependencies, fx)

        let install = ViewProbe.buttons(in: view.body).first { $0.labelText == UIStrings.installFuseT.displayString }
        install?.tap()
        await waitFor(30) { isFailed(dependencies.fuseTState) }
        #expect(isFailed(dependencies.fuseTState))
        #expect(ViewProbe.imageSymbols(in: makeView(dependencies, fx).body).contains("xmark.circle.fill"))
    }

    @Test func macFuseSectionRendersBothBranchesDeterministically() async {
        let fx = Fixtures()
        defer { fx.cleanup() }
        // Absent marker: the not-installed branch renders.
        let absent = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        await absent.refresh()
        #expect(!absent.macFuseState.isOK)
        let absentTexts = allTexts(in: makeView(absent, fx).body)
        #expect(absentTexts.contains { $0.contains("Not installed. Installing macFUSE") })

        // Present marker (the injected probe path): the detected branch.
        try? "x".data(using: .utf8)?.write(
            to: fx.root.appendingPathComponent("fake-bin/macfuse-present"))
        let present = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        await present.refresh()
        #expect(present.macFuseState.isOK)
        let presentTexts = allTexts(in: makeView(present, fx).body)
        #expect(presentTexts.contains { $0.contains("Detected. \(Brand.appName) will use it") })
    }

    @Test func fuseInstallerButtonHiddenWhenOff() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(
            directory: fx.root,
            binaries: fx.fakeBinaries([:]),
            offersFuseInstaller: false
        )
        let view = makeView(dependencies, fx)
        let texts = allTexts(in: view.body)
        #expect(texts.contains(UIStrings.fuseT.displayString))
        #expect(texts.contains(UIStrings.fuseOptionalNote.displayString))
        let labels = ViewProbe.buttons(in: view.body).compactMap(\.labelText)
        #expect(!labels.contains(UIStrings.installFuseT.displayString))

        let busy = makeView(dependencies, fx, fuseError: "fuse install failed", fuseWorking: true)
        let busyTexts = allTexts(in: busy.body)
        #expect(!busyTexts.contains("fuse install failed"))
        #expect(!busyTexts.contains(UIStrings.working.displayString))
    }

    @Test func fuseInstallerButtonShownByDefault() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        #expect(dependencies.offersFuseInstaller == Brand.offersFuseInstaller)
        let labels = ViewProbe.buttons(in: makeView(dependencies, fx).body).compactMap(\.labelText)
        #expect(labels.contains(UIStrings.installFuseT.displayString))
    }

    @Test func bundledRcloneHidesInstallButtons() async {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(
            directory: fx.root,
            binaries: fx.fakeBinaries([:]),
            bundleURL: fx.root,
            bundlesRclone: true
        )
        await dependencies.refresh()
        let view = makeView(dependencies, fx)
        let texts = allTexts(in: view.body)
        #expect(texts.contains(UIStrings.rcloneBundledMissing.displayString))
        #expect(!texts.contains(UIStrings.rcloneIntroduction.displayString))
        let labels = ViewProbe.buttons(in: view.body).compactMap(\.labelText)
        #expect(!labels.contains(UIStrings.installWithHomebrew.displayString))
        #expect(!labels.contains(UIStrings.downloadWithoutHomebrew.displayString))

        let busy = makeView(dependencies, fx, rcloneWorking: true)
        #expect(!allTexts(in: busy.body).contains(UIStrings.working.displayString))
    }

    @Test func bundledRcloneOffShowsInstallButtons() async {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        #expect(dependencies.bundlesRclone == Brand.bundlesRclone)
        await dependencies.refresh()
        let view = makeView(dependencies, fx)
        let texts = allTexts(in: view.body)
        #expect(texts.contains(UIStrings.rcloneIntroduction.displayString))
        #expect(!texts.contains(UIStrings.rcloneBundledMissing.displayString))
        let labels = ViewProbe.buttons(in: view.body).compactMap(\.labelText)
        #expect(labels.contains(UIStrings.installWithHomebrew.displayString))
        #expect(labels.contains(UIStrings.downloadWithoutHomebrew.displayString))
    }

    @Test func fuseEngineOffHidesBothFuseSections() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(
            directory: fx.root,
            binaries: fx.fakeBinaries([:]),
            offersFuseEngine: false
        )
        let view = makeView(dependencies, fx)
        let texts = allTexts(in: view.body)
        #expect(texts.contains(UIStrings.rcloneEngine.displayString))
        #expect(!texts.contains(UIStrings.fuseT.displayString))
        #expect(!texts.contains(UIStrings.fuseOptionalNote.displayString))
        #expect(!texts.contains(UIStrings.macFUSE.displayString))
        #expect(!texts.contains(UIStrings.macFUSENotInstalled.displayString))
        #expect(!texts.contains(UIStrings.fuseDetected.displayString))
        let labels = ViewProbe.buttons(in: view.body).compactMap(\.labelText)
        #expect(!labels.contains(UIStrings.installFuseT.displayString))

        let busy = makeView(dependencies, fx, fuseError: "fuse install failed", fuseWorking: true)
        let busyTexts = allTexts(in: busy.body)
        #expect(!busyTexts.contains("fuse install failed"))
        #expect(!busyTexts.contains(UIStrings.working.displayString))
    }

    @Test func fuseEngineOnShowsBothFuseSectionsByDefault() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let dependencies = DependencyManager(directory: fx.root, binaries: fx.fakeBinaries([:]))
        #expect(dependencies.offersFuseEngine == Brand.offersFuseEngine)
        let view = makeView(dependencies, fx)
        let texts = allTexts(in: view.body)
        #expect(texts.contains(UIStrings.fuseT.displayString))
        #expect(texts.contains(UIStrings.macFUSE.displayString))
    }
}
