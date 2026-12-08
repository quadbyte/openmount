import Testing
import Foundation

#if canImport(OpenMount)
@testable import OpenMount
#endif

/// Tests for the OfflineSyncEngine: marking folders, persistence,
/// connectivity awareness, and the pre-cache trigger.
@Suite
@MainActor
struct OfflineSyncEngineTests {

    @Test func markOfflinePersistsAcrossRestart() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let store = ConfigStore(directory: fx.root)
        let engine = OfflineSyncEngine(
            store: store, rclone: makeFakeRclone(fx))

        let driveID = UUID()
        engine.markOffline(driveID: driveID, folder: "Photos/2026")
        #expect(engine.offlineFolders(for: driveID) == ["Photos/2026"])
        #expect(engine.hasOfflineAccess(driveID: driveID))

        // Simulate a restart: create a new engine with the same store.
        let engine2 = OfflineSyncEngine(
            store: store, rclone: makeFakeRclone(fx))
        #expect(engine2.offlineFolders(for: driveID) == ["Photos/2026"])
    }

    @Test func unmarkRemovesTheFolder() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let store = ConfigStore(directory: fx.root)
        let engine = OfflineSyncEngine(
            store: store, rclone: makeFakeRclone(fx))

        let driveID = UUID()
        engine.markOffline(driveID: driveID, folder: "Documents")
        engine.markOffline(driveID: driveID, folder: "Photos")
        engine.unmarkOffline(driveID: driveID, folder: "Photos")
        #expect(engine.offlineFolders(for: driveID) == ["Documents"])
        #expect(engine.hasOfflineAccess(driveID: driveID))

        engine.unmarkOffline(driveID: driveID, folder: "Documents")
        #expect(!engine.hasOfflineAccess(driveID: driveID))
    }

    @Test func duplicateMarkIsIdempotent() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let store = ConfigStore(directory: fx.root)
        let engine = OfflineSyncEngine(
            store: store, rclone: makeFakeRclone(fx))

        let driveID = UUID()
        engine.markOffline(driveID: driveID, folder: "Photos")
        engine.markOffline(driveID: driveID, folder: "Photos")
        #expect(engine.offlineFolders(for: driveID).count == 1)
    }

    @Test func noOfflineFoldersMeansNoOfflineAccess() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let store = ConfigStore(directory: fx.root)
        let engine = OfflineSyncEngine(
            store: store, rclone: makeFakeRclone(fx))
        #expect(!engine.hasOfflineAccess(driveID: UUID()))
    }

    @Test func networkStartsOnline() {
        let fx = Fixtures()
        defer { fx.cleanup() }
        let store = ConfigStore(directory: fx.root)
        let engine = OfflineSyncEngine(
            store: store, rclone: makeFakeRclone(fx))
        #expect(engine.networkIsOnline)
    }

    // MARK: - Helpers

    private func makeFakeRclone(_ fx: Fixtures) -> RcloneService {
        let scripts: [String: String] = [
            "rclone": "#!/bin/bash\necho 'rclone v1.68.2'\nexit 0",
        ]
        let binaries = fx.fakeBinaries(scripts)
        return RcloneService(
            configURL: fx.root.appendingPathComponent("rclone.conf"),
            binaries: binaries)
    }
}
