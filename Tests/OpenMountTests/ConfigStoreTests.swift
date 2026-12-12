// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors
import Testing
import Foundation
#if canImport(OpenMount)
@testable import OpenMount
#endif

@Suite
@MainActor
final class ConfigStoreTests {
    private func makeTempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("openmount-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func roundtripPersistsDrivesAndSettings() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var drive = CloudDrive(
            name: "Google Drive",
            remoteName: "gdrive",
            provider: .googleDrive,
            mountPath: "/Volumes/Google Drive"
        )
        drive.crypt = CryptSettings(filenameEncryption: .obfuscate, directoryNameEncryption: false, usesFilenameSalt: true)
        drive.vfs.cacheMode = .writes
        drive.vfs.cacheMaxSizeGB = 12
        drive.readOnly = true

        let writer = ConfigStore(directory: directory)
        writer.upsert(drive)
        writer.settings.unmountAllOnQuit = true
        writer.settings.launchAtLogin = true

        let reader = ConfigStore(directory: directory)
        reader.load()
        #expect(reader.drives == [drive])
        #expect(reader.settings.unmountAllOnQuit)
        #expect(reader.settings.launchAtLogin)
    }

    @Test func loadWithMissingFileIsEmpty() {
        let directory = makeTempDirectory()
        let store = ConfigStore(directory: directory)
        store.load()
        #expect(store.drives.isEmpty)
        #expect(store.settings == AppSettings())
    }

    @Test func defaultsSurviveUnknownFutureFields() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        // Simulates a v1 config written by a future version with new keys.
        let json = """
        {
          "version": 1,
          "drives": [
            {
              "id": "11111111-2222-3333-4444-555555555555",
              "name": "S3 Bucket",
              "remoteName": "s3bucket",
              "provider": "s3",
              "mountPath": "/Volumes/S3 Bucket",
              "mountAtLogin": false
            }
          ],
          "settings": { "someFutureKey": true }
        }
        """
        let fileURL = directory.appendingPathComponent("config.json")
        try Data(json.utf8).write(to: fileURL)

        let store = ConfigStore(directory: directory)
        store.load()
        #expect(store.drives.count == 1)
        #expect(store.drives.first?.provider == .s3)
        #expect(store.drives.first?.crypt == nil)
        #expect(store.drives.first?.backend == .auto)
        #expect(store.drives.first?.vfs.cacheMode == .full)
        #expect(!store.settings.unmountAllOnQuit)
    }

    @Test func uniqueRemoteNameDisambiguates() {
        let directory = makeTempDirectory()
        let store = ConfigStore(directory: directory)

        let first = store.uniqueRemoteName(base: "Google Drive")
        #expect(first == "google-drive")

        let drive = CloudDrive(name: "Google Drive", remoteName: first, provider: .googleDrive, mountPath: "/Volumes/Google Drive")
        store.upsert(drive)

        #expect(store.uniqueRemoteName(base: "Google Drive") == "google-drive-2") // ui-strings:allow - fixture data, not app copy

        let second = CloudDrive(name: "Google Drive 2", remoteName: "google-drive-2", provider: .googleDrive, mountPath: "/Volumes/Google Drive 2")
        store.upsert(second)
        #expect(store.uniqueRemoteName(base: "Google Drive") == "google-drive-3") // ui-strings:allow - fixture data, not app copy
    }

    @Test func uniqueVolumeNameDisambiguates() {
        let directory = makeTempDirectory()
        let store = ConfigStore(directory: directory)

        let first = store.uniqueVolumeName(base: "Backup")
        #expect(first == "Backup")

        let drive = CloudDrive(name: first, remoteName: "backup", provider: .sftp, mountPath: "/Volumes/Backup")
        store.upsert(drive)

        #expect(store.uniqueVolumeName(base: "Backup") == "Backup 2")
    }

    @Test func uniqueVolumeNameIsCaseInsensitive() {
        let directory = makeTempDirectory()
        let store = ConfigStore(directory: directory)

        let drive = CloudDrive(name: "Backup", remoteName: "backup", provider: .sftp, mountPath: "/Volumes/Backup")
        store.upsert(drive)

        // APFS default volumes are case-insensitive: "backup" is taken.
        #expect(store.uniqueVolumeName(base: "backup") == "backup 2")
        #expect(store.uniqueVolumeName(base: "BACKUP") == "BACKUP 2")
    }

    @Test func conflictingDriveMatchesCaseAndResolvedPaths() {
        let directory = makeTempDirectory()
        let store = ConfigStore(directory: directory)

        // A drive mounted under /private/var (the realpath of /var on
        // every macOS).
        let drive = CloudDrive(name: "D", remoteName: "d", provider: .sftp, mountPath: "/private/var/tmp/om-dup")
        store.upsert(drive)

        // The same path typed through the /var symlink collides.
        let asking = UUID()
        #expect(store.conflictingDrive(mountPath: "/var/tmp/om-dup", excluding: asking)?.id == drive.id)
        // Case-insensitive collision.
        #expect(store.conflictingDrive(mountPath: "/PRIVATE/VAR/TMP/OM-DUP", excluding: asking)?.id == drive.id)
        // A genuinely different path does not.
        #expect(store.conflictingDrive(mountPath: "/var/tmp/other", excluding: asking) == nil)
        // The drive itself never conflicts with its own path.
        #expect(store.conflictingDrive(mountPath: drive.mountPath, excluding: drive.id) == nil)
    }

    @Test func mountPathKeyFoldsCaseAndResolves() {
        #expect(MountPathKey.normalize("/Volumes/Google Drive") == MountPathKey.normalize("/volumes/google drive"))
        #expect(MountPathKey.normalize("/private/var/tmp/x") == MountPathKey.normalize("/var/tmp/x"))
        #expect(MountPathKey.normalize("/Volumes/A") != MountPathKey.normalize("/Volumes/B"))
    }

    @Test func removeDrive() {
        let directory = makeTempDirectory()
        let store = ConfigStore(directory: directory)
        let drive = CloudDrive(name: "X", remoteName: "x", provider: .s3, mountPath: "/Volumes/X")
        store.upsert(drive)
        store.remove(driveID: drive.id)
        #expect(store.drives.isEmpty)
    }

    // MARK: Multi-account fields (backward compatibility)

    @Test func legacyDrivesDecodeWithoutAccountFields() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        // A v0.1.0 config: crypt enabled, no accountLabel, no cryptSectionName.
        let json = """
        {
          "version": 1,
          "drives": [
            {
              "id": "11111111-2222-3333-4444-555555555555",
              "name": "Google Drive",
              "remoteName": "gdrive",
              "provider": "googleDrive",
              "mountPath": "/Volumes/Google Drive",
              "crypt": {
                "filenameEncryption": "standard",
                "directoryNameEncryption": true,
                "usesFilenameSalt": false
              }
            }
          ],
          "settings": {}
        }
        """
        let fileURL = directory.appendingPathComponent("config.json")
        try Data(json.utf8).write(to: fileURL)

        let store = ConfigStore(directory: directory)
        store.load()
        let drive = store.drives.first
        #expect(drive?.accountLabel == nil)
        #expect(drive?.cryptSectionName == nil)
        #expect(drive?.cryptRemoteName == "gdrive_crypt")
        #expect(drive?.mountedRemote == "gdrive_crypt:")
    }

    @Test func accountLabelAndCryptSectionNameRoundTrip() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var drive = CloudDrive(
            name: "Google Drive 2",
            remoteName: "gdrive",
            provider: .googleDrive,
            mountPath: "/Volumes/Google Drive 2"
        )
        drive.accountLabel = "work@example.com"
        drive.cryptSectionName = "gdrive_crypt-2"
        drive.crypt = CryptSettings()
        drive.remotePath = "Photos"

        let writer = ConfigStore(directory: directory)
        writer.upsert(drive)

        let reader = ConfigStore(directory: directory)
        reader.load()
        #expect(reader.drives == [drive])
        #expect(reader.drives.first?.accountLabel == "work@example.com")
        #expect(reader.drives.first?.remotePath == "Photos")
        #expect(reader.drives.first?.cryptRemoteName == "gdrive_crypt-2")
        // Crypt drives mount the overlay; the subfolder applies inside it.
        #expect(reader.drives.first?.mountedRemote == "gdrive_crypt-2:")
    }

    @Test func legacyDrivesDecodeWithNilRemotePath() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let drive = CloudDrive(name: "X", remoteName: "x", provider: .s3, mountPath: "/Volumes/X")
        let writer = ConfigStore(directory: directory)
        writer.upsert(drive)

        let reader = ConfigStore(directory: directory)
        reader.load()
        #expect(reader.drives.first?.remotePath == nil)
        #expect(reader.drives.first?.mountedRemote == "x:")
    }

    @Test func drivesWithoutAccountFieldsEncodeWithoutThem() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let drive = CloudDrive(name: "X", remoteName: "x", provider: .s3, mountPath: "/Volumes/X")
        let writer = ConfigStore(directory: directory)
        writer.upsert(drive)

        let text = try String(contentsOf: directory.appendingPathComponent("config.json"), encoding: .utf8)
        #expect(!text.contains("accountLabel"))
        #expect(!text.contains("cryptSectionName"))
    }

    // MARK: Shared-remote queries and name allocation

    @Test func uniqueCryptRemoteNameKeepsLegacyNameWhenFree() {
        let store = ConfigStore(directory: makeTempDirectory())
        #expect(store.uniqueCryptRemoteName(remoteName: "gdrive") == "gdrive_crypt")
    }

    @Test func uniqueCryptRemoteNameSkipsTakenOverlays() {
        let store = ConfigStore(directory: makeTempDirectory())

        var legacy = CloudDrive(name: "Google Drive", remoteName: "gdrive", provider: .googleDrive, mountPath: "/Volumes/Google Drive")
        legacy.crypt = CryptSettings()
        store.upsert(legacy)

        var shared = CloudDrive(name: "Google Drive 2", remoteName: "gdrive", provider: .googleDrive, mountPath: "/Volumes/Google Drive 2")
        shared.crypt = CryptSettings()
        shared.cryptSectionName = "gdrive_crypt-2"
        store.upsert(shared)

        #expect(store.uniqueCryptRemoteName(remoteName: "gdrive") == "gdrive_crypt-3")
    }

    @Test func uniqueRemoteNameSkipsCryptOverlays() {
        let store = ConfigStore(directory: makeTempDirectory())

        var backup = CloudDrive(name: "Backup", remoteName: "backup", provider: .sftp, mountPath: "/Volumes/Backup")
        backup.crypt = CryptSettings()
        store.upsert(backup)

        // "backup" (base name) and "backup_crypt" (overlay) are both taken.
        #expect(store.uniqueRemoteName(base: "Backup_crypt") == "backup_crypt-2")
    }

    @Test func drivesSharingRemoteExcludesTheAskingDrive() {
        let store = ConfigStore(directory: makeTempDirectory())

        let a = CloudDrive(name: "Google Drive", remoteName: "gdrive", provider: .googleDrive, mountPath: "/Volumes/Google Drive")
        let b = CloudDrive(name: "Google Drive 2", remoteName: "gdrive", provider: .googleDrive, mountPath: "/Volumes/Google Drive 2")
        store.upsert(a)
        store.upsert(b)

        #expect(store.drivesSharingRemote("gdrive", excluding: a.id).map(\.id) == [b.id])

        store.remove(driveID: b.id)
        #expect(store.drivesSharingRemote("gdrive", excluding: a.id).isEmpty)
    }

    @Test func existingAccountsGroupsByRemoteAndPrefersALabel() {
        let store = ConfigStore(directory: makeTempDirectory())

        let a = CloudDrive(name: "Google Drive", remoteName: "gdrive", provider: .googleDrive, mountPath: "/Volumes/Google Drive")
        var b = CloudDrive(name: "Google Drive 2", remoteName: "gdrive", provider: .googleDrive, mountPath: "/Volumes/Google Drive 2")
        b.accountLabel = "work@example.com"
        var c = CloudDrive(name: "Personal", remoteName: "gdrive-personal", provider: .googleDrive, mountPath: "/Volumes/Personal")
        c.accountLabel = "me@example.com"
        let s3 = CloudDrive(name: "S3", remoteName: "s3x", provider: .s3, mountPath: "/Volumes/S3")
        store.upsert(a)
        store.upsert(b)
        store.upsert(c)
        store.upsert(s3)

        let accounts = store.existingAccounts(for: .googleDrive)
        #expect(accounts.count == 2)
        #expect(accounts[0].remoteName == "gdrive")
        #expect(accounts[0].label == "work@example.com")
        #expect(accounts[0].driveCount == 2)
        #expect(accounts[1].remoteName == "gdrive-personal")
        #expect(accounts[1].label == "me@example.com")
        #expect(accounts[1].driveCount == 1)
    }

    @Test func labelLessAccountsFallBackToTheFirstDriveName() {
        let store = ConfigStore(directory: makeTempDirectory())

        // Two v0.1.0-era accounts without labels: their picker rows must
        // still be distinguishable (first drive name, never a duplicate
        // "Saved account" placeholder).
        let a = CloudDrive(name: "Google Drive", remoteName: "gdrive", provider: .googleDrive, mountPath: "/Volumes/Google Drive")
        let c = CloudDrive(name: "Personal", remoteName: "gdrive-personal", provider: .googleDrive, mountPath: "/Volumes/Personal")
        store.upsert(a)
        store.upsert(c)

        let accounts = store.existingAccounts(for: .googleDrive)
        #expect(accounts.map(\.title) == ["Google Drive", "Personal"]) // ui-strings:allow - fixture data, not app copy
        #expect(accounts.map(\.firstDriveName) == ["Google Drive", "Personal"]) // ui-strings:allow - fixture data, not app copy
    }

    // MARK: - Unmount on quit default capability

    @Test func unmountOnQuitDefaultTrueAppliesBeforeLoadAndOnMissingFileOrKey() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("config.json")

        let store = ConfigStore(directory: dir, unmountAllOnQuitByDefault: true)
        #expect(store.unmountAllOnQuitByDefault == true)
        #expect(store.settings.unmountAllOnQuit == true)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))

        store.load()
        #expect(store.settings.unmountAllOnQuit == true)

        try Data(#"{"version":1,"drives":[],"settings":{}}"#.utf8).write(to: fileURL)
        store.load()
        #expect(store.settings.unmountAllOnQuit == true)

        try Data(#"{"version":1,"drives":[],"settings":{"unmountAllOnQuit":false}}"#.utf8).write(to: fileURL)
        store.load()
        #expect(store.settings.unmountAllOnQuit == false)

        let writer = ConfigStore(directory: dir, unmountAllOnQuitByDefault: true)
        writer.settings.unmountAllOnQuit = false
        let reader = ConfigStore(directory: dir, unmountAllOnQuitByDefault: true)
        reader.load()
        #expect(reader.settings.unmountAllOnQuit == false)
    }

    @Test func appSettingsStandaloneDecodeUsesBrandDefaultAndRespectsExplicitValue() throws {
        #expect(AppSettings().unmountAllOnQuit == Brand.unmountAllOnQuitByDefault)
        #expect(AppSettings(unmountAllOnQuit: true).unmountAllOnQuit == true)

        let empty = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(empty.unmountAllOnQuit == Brand.unmountAllOnQuitByDefault)

        let explicitTrue = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"unmountAllOnQuit":true}"#.utf8)
        )
        #expect(explicitTrue.unmountAllOnQuit == true)

        let explicitFalse = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"unmountAllOnQuit":false}"#.utf8)
        )
        #expect(explicitFalse.unmountAllOnQuit == false)
    }

    // MARK: - Mount root capability

    @Test func defaultStoreUsesSystemVolumesRootAndKeepsCustomPaths() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ConfigStore(directory: dir)
        let explicitFalse = ConfigStore(directory: dir, mountPointsInAppContainer: false)
        #expect(ConfigStore.systemVolumesFolder == "/Volumes")
        #expect(store.mountPointsInAppContainer == false)
        #expect(explicitFalse.mountPointsInAppContainer == false)
        #expect(store.defaultMountRoot == "/Volumes")
        #expect(store.defaultMountPath(forVolumeName: "Media") == "/Volumes/Media")
        #expect(store.resolvedMountPath(volumeName: "Media", custom: nil) == "/Volumes/Media")
        #expect(store.resolvedMountPath(volumeName: "Media", custom: "   ") == "/Volumes/Media")
        #expect(store.resolvedMountPath(volumeName: "Media", custom: "  /tmp/custom/Media  ") == "/tmp/custom/Media")
        #expect(store.isInsideDefaultMountRoot("/Volumes/Media") == true)
        #expect(store.isInsideDefaultMountRoot("/Volumes") == false)

        store.upsert(CloudDrive(
            name: "Media", remoteName: "gdrive", provider: .googleDrive,
            mountPath: "/Volumes/Media"
        ))
        #expect(
            store.defaultMountPath(forVolumeName: store.uniqueVolumeName(base: "Media"))
                == "/Volumes/Media 2"
        )
    }

    @Test func containerMountRootBuildsUnderSupportVolumesAndRestrictsCustomPaths() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ConfigStore(directory: dir, mountPointsInAppContainer: true)
        let expectedRoot = dir.appendingPathComponent("Volumes").path
        let expectedDefault = "\(expectedRoot)/Media"

        #expect(store.mountPointsInAppContainer == true)
        #expect(store.defaultMountRoot == expectedRoot)
        #expect(store.defaultMountPath(forVolumeName: "Media") == expectedDefault)
        #expect(store.resolvedMountPath(volumeName: "Media", custom: nil) == expectedDefault)
        #expect(store.resolvedMountPath(volumeName: "Media", custom: "   ") == expectedDefault)

        // Strict children inside the root are kept (trimmed) even before <dir>/Volumes exists.
        #expect(
            store.resolvedMountPath(volumeName: "Media", custom: "  \(expectedRoot)/CustomMedia  ")
                == "\(expectedRoot)/CustomMedia"
        )
        #expect(
            store.resolvedMountPath(volumeName: "Media", custom: "\(expectedRoot)/Sub/Deep")
                == "\(expectedRoot)/Sub/Deep"
        )

        // Escape, sibling-prefix, root-itself, and relative paths fall back silently to default.
        let rejected = [
            "/Volumes/Media",
            expectedRoot,
            "\(expectedRoot)/",
            "\(expectedRoot)/.",
            "\(expectedRoot)2/Media",
            "\(expectedRoot)/../Escape",
            "\(expectedRoot)/Sub/../../Escape",
            "Media",
        ]
        for candidate in rejected {
            #expect(store.resolvedMountPath(volumeName: "Media", custom: candidate) == expectedDefault)
        }
    }

    @Test func containerStoreCreatesSupportVolumesDirectoryAndFreeStoreCreatesNothing() throws {
        let freeDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: freeDir) }
        let freeSubdir = freeDir.appendingPathComponent("nested-free", isDirectory: true)

        let containerDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: containerDir) }
        let containerSubdir = containerDir.appendingPathComponent("nested-container", isDirectory: true)

        _ = ConfigStore(directory: freeSubdir)
        _ = ConfigStore(directory: freeDir, mountPointsInAppContainer: false)
        let fm = FileManager.default
        #expect(!fm.fileExists(atPath: freeSubdir.appendingPathComponent("Volumes").path))
        #expect(!fm.fileExists(atPath: freeDir.appendingPathComponent("Volumes").path))
        #expect(!fm.fileExists(atPath: freeDir.appendingPathComponent("config.json").path))

        let containerStore = ConfigStore(directory: containerSubdir, mountPointsInAppContainer: true)
        var isDir: ObjCBool = false
        #expect(fm.fileExists(atPath: containerStore.defaultMountRoot, isDirectory: &isDir))
        #expect(isDir.boolValue)
        let attrs = try fm.attributesOfItem(atPath: containerStore.defaultMountRoot)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o700)
        #expect(!fm.fileExists(atPath: containerSubdir.appendingPathComponent("config.json").path))

        // MountManager.ensureMountPoint creates only the leaf directory (withIntermediateDirectories: false).
        let leafPath = containerStore.defaultMountPath(forVolumeName: "Leaf")
        try fm.createDirectory(atPath: leafPath, withIntermediateDirectories: false)
        var leafIsDir: ObjCBool = false
        #expect(fm.fileExists(atPath: leafPath, isDirectory: &leafIsDir))
        #expect(leafIsDir.boolValue)
    }

    @Test func loadDeduplicatesTwoOutsideDrivesWithSameLeafNameInStoredOrder() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let driveA = CloudDrive(
            name: "Backup", remoteName: "gdrive", provider: .googleDrive,
            mountPath: "/Volumes/Backup"
        )
        let driveB = CloudDrive(
            name: "Other", remoteName: "s3", provider: .s3,
            mountPath: "/Users/a/Other/Backup"
        )
        let writer = ConfigStore(directory: dir)
        writer.upsert(driveA)
        writer.upsert(driveB)

        let freeStore = ConfigStore(directory: dir)
        freeStore.load()
        #expect(freeStore.drives.map(\.mountPath) == ["/Volumes/Backup", "/Users/a/Other/Backup"])

        let restricted = ConfigStore(directory: dir, mountPointsInAppContainer: true)
        restricted.load()
        let root = restricted.defaultMountRoot
        #expect(restricted.drives.map(\.mountPath) == ["\(root)/Backup", "\(root)/Backup 2"])
        for drive in restricted.drives {
            #expect(restricted.conflictingDrive(mountPath: drive.mountPath, excluding: drive.id) == nil)
        }
    }

    @Test func loadRelocatesOutsidePathsRespectingExistingInsideDrivesCaseAndFallbacks() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let containerRoot = dir.appendingPathComponent("Volumes").path

        let seeded: [CloudDrive] = [
            CloudDrive(name: "Backup", remoteName: "r1", provider: .googleDrive, mountPath: "/Volumes/Backup"),
            CloudDrive(name: "ExistingBackup", remoteName: "r2", provider: .googleDrive, mountPath: "\(containerRoot)/Backup"),
            CloudDrive(name: "OtherBackup", remoteName: "r3", provider: .s3, mountPath: "/Users/a/Other/backup"),
            CloudDrive(name: "Nested", remoteName: "r4", provider: .sftp, mountPath: "\(containerRoot)/Sub/Nested"),
            CloudDrive(name: "Archive", remoteName: "r5", provider: .dropbox, mountPath: "/"),
            CloudDrive(name: "Notes", remoteName: "r6", provider: .oneDrive, mountPath: "   "),
        ]
        let writer = ConfigStore(directory: dir)
        for drive in seeded {
            writer.upsert(drive)
        }

        let freeStore = ConfigStore(directory: dir)
        freeStore.load()
        #expect(freeStore.drives.map(\.mountPath) == seeded.map(\.mountPath))

        let restricted = ConfigStore(directory: dir, mountPointsInAppContainer: true)
        restricted.load()
        let expected = [
            "\(containerRoot)/Backup 2",
            "\(containerRoot)/Backup",
            "\(containerRoot)/backup 3",
            "\(containerRoot)/Sub/Nested",
            "\(containerRoot)/Archive",
            "\(containerRoot)/Notes",
        ]
        #expect(restricted.drives.map(\.mountPath) == expected)
        for drive in restricted.drives {
            #expect(restricted.conflictingDrive(mountPath: drive.mountPath, excluding: drive.id) == nil)
        }
        #expect(restricted.uniqueVolumeName(base: "Backup") == "Backup 2")

        // Next save persists the relocated paths.
        restricted.upsert(restricted.drives[0])
        let reloaded = ConfigStore(directory: dir, mountPointsInAppContainer: true)
        reloaded.load()
        #expect(reloaded.drives.map(\.mountPath) == expected)
    }
}
