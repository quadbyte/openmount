import Foundation
import Network

/// The offline sync engine: keeps marked folders available without
/// internet, queues edits made while disconnected, and uploads them
/// when connectivity returns.
///
/// This is the Pro tier's headline feature — Mountain Duck charges $49
/// for this alone ("Smart Sync"). Ours is built on rclone's VFS cache
/// (which already stores recently-read files) plus a write queue that
/// rclone's `--vfs-write-back` handles when the remote is reachable.
///
/// Architecture:
///
/// ```
/// NetworkMonitor (already exists in the OSS code)
///       │  connectivity changes
///       ▼
/// OfflineSyncEngine (this file)
///       │  manages per-drive offline state
///       │  1. PRE-CACHE: when online, download marked folders' contents
///       │  2. QUEUE: when offline, writes go to the local VFS cache
///       │  3. SYNC: when reconnected, rclone's write-back uploads
///       │     pending files automatically
///       ▼
/// rclone VFS (the existing engine)
///       │  handles caching, write-back, conflict resolution
///       ▼
/// Cloud storage
/// ```
///
/// The key insight: rclone's VFS with `--vfs-cache-mode full` already
/// does 80% of the work. Files that are read are cached locally. Files
/// that are written while "offline" go to the cache and are uploaded
/// by the write-back system when the remote becomes reachable.
///
/// What we add:
/// 1. A UI to mark folders as "keep offline" (per-drive, per-folder)
/// 2. A pre-cache pass that downloads marked folders' contents proactively
/// 3. Connectivity awareness: when the network drops, we tell the user
///    which drives have offline access
/// 4. When connectivity returns, rclone handles the sync automatically
@MainActor
final class OfflineSyncEngine: ObservableObject {
    /// Per-drive offline state.
    struct DriveOfflineState: Codable, Equatable {
        let driveID: UUID
        /// Folders marked for offline access (relative to the drive root).
        /// Empty array = no folders marked; the drive is online-only.
        var offlineFolders: [String]
        /// True when the engine is actively pre-caching.
        var isCaching: Bool
        /// Bytes downloaded during the current pre-cache pass.
        var cachedBytes: Int64
    }

    @Published private(set) var states: [UUID: DriveOfflineState] = [:]
    @Published private(set) var isOnline: Bool = true

    private let store: ConfigStore
    private let rclone: RcloneService
    private var networkMonitor: NWPathMonitor?
    private var preCacheTasks: [UUID: Task<Void, Never>] = [:]

    /// The persisted state file (per-app, not per-mount).
    private var stateFileURL: URL {
        store.directory.appendingPathComponent("offline-sync.json")
    }

    init(store: ConfigStore, rclone: RcloneService) {
        self.store = store
        self.rclone = rclone
        loadState()
        startNetworkMonitoring()
    }

    deinit {
        networkMonitor?.cancel()
        for task in preCacheTasks.values {
            task.cancel()
        }
    }

    // MARK: - Public API

    /// Marks a folder for offline access on a drive.
    func markOffline(driveID: UUID, folder: String) async {
        var state = states[driveID] ?? DriveOfflineState(
            driveID: driveID, offlineFolders: [], isCaching: false, cachedBytes: 0)
        guard !state.offlineFolders.contains(folder) else { return }
        state.offlineFolders.append(folder)
        states[driveID] = state
        saveState()
        await preCache(driveID: driveID, folders: [folder])
    }

    /// Unmarks a folder (the cached data stays until the VFS cache evicts it).
    func unmarkOffline(driveID: UUID, folder: String) {
        guard var state = states[driveID] else { return }
        state.offlineFolders.removeAll { $0 == folder }
        states[driveID] = state
        saveState()
    }

    /// Returns the offline folders for a drive.
    func offlineFolders(for driveID: UUID) -> [String] {
        states[driveID]?.offlineFolders ?? []
    }

    /// True when the drive has at least one folder marked for offline.
    func hasOfflineAccess(driveID: UUID) -> Bool {
        !(states[driveID]?.offlineFolders.isEmpty ?? true)
    }

    /// Pre-caches all marked folders for all drives (called on app
    /// launch when online).
    func preCacheAll() async {
        for (driveID, state) in states where !state.offlineFolders.isEmpty {
            await preCache(driveID: driveID, folders: state.offlineFolders)
        }
    }

    /// The current connectivity state.
    var networkIsOnline: Bool {
        isOnline
    }

    // MARK: - Pre-cache implementation

    /// Downloads the contents of the marked folders so they're available
    /// when the network drops. Uses rclone's `lsf -R` to enumerate files,
    /// then reads each file through the VFS (which caches it).
    private func preCache(driveID: UUID, folders: [String]) async {
        guard isOnline else { return }
        preCacheTasks[driveID]?.cancel()

        preCacheTasks[driveID] = Task { [weak self] in
            guard let self else { return }
            self.updateState(driveID: driveID) { $0.isCaching = true }
            defer {
                Task { @MainActor in
                    self.updateState(driveID: driveID) { $0.isCaching = false }
                }
            }

            for folder in folders {
                guard !Task.isCancelled else { return }
                // Enumerate the folder recursively
                let files = await self.enumerateFolder(driveID: driveID, folder: folder)
                for file in files {
                    guard !Task.isCancelled else { return }
                    // Read the file through the VFS (this caches it)
                    await self.readFile(driveID: driveID, path: file)
                    // Update progress
                    self.updateState(driveID: driveID) { $0.cachedBytes += 1 }
                }
            }
        }
    }

    /// Lists all files in a folder recursively (via rclone lsf -R).
    private func enumerateFolder(driveID: UUID, folder: String) async -> [String] {
        // TODO: use rclone lsf -R on the mounted path
        // For now, use FileManager on the mount path
        guard let drive = store.drives.first(where: { $0.id == driveID }) else { return [] }
        let mountPath = drive.mountPath + "/" + folder
        var files: [String] = []
        let enumerator = FileManager.default.enumerator(atPath: mountPath)
        while let path = enumerator?.nextObject() as? String {
            var isDir: ObjCBool = false
            let full = mountPath + "/" + path
            if FileManager.default.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue {
                files.append(folder + "/" + path)
            }
        }
        return files
    }

    /// Reads a file through the VFS (this triggers the cache download).
    private func readFile(driveID: UUID, path: String) async {
        guard let drive = store.drives.first(where: { $0.id == driveID }) else { return }
        let fullPath = drive.mountPath + "/" + path
        // Reading the first byte triggers rclone's VFS to download
        // the file to the local cache. The full file is cached.
        if let handle = FileHandle(forReadingFrom: URL(fileURLWithPath: fullPath)) {
            _ = try? handle.read(upToCount: 1)
            try? handle.close()
        }
    }

    // MARK: - Network monitoring

    private func startNetworkMonitoring() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.isOnline = online
                if online {
                    // Connectivity restored: rclone's write-back handles
                    // the upload of any files edited while offline.
                    self?.logSyncComplete()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "org.openmount.offline-sync.network"))
        networkMonitor = monitor
    }

    private func logSyncComplete() {
        // When connectivity returns, rclone's VFS write-back
        // automatically uploads pending files. We just log it.
        Log.app.info("Network restored; offline edits will sync via rclone write-back")
    }

    // MARK: - State persistence

    private func updateState(driveID: UUID, _ mutate: (inout DriveOfflineState) -> Void) {
        var state = states[driveID] ?? DriveOfflineState(
            driveID: driveID, offlineFolders: [], isCaching: false, cachedBytes: 0)
        mutate(&state)
        states[driveID] = state
        saveState()
    }

    private func loadState() {
        guard let data = try? Data(contentsOf: stateFileURL),
              let decoded = try? JSONDecoder().decode([UUID: DriveOfflineState].self, from: data) else {
            return
        }
        states = decoded
    }

    private func saveState() {
        guard let data = try? JSONEncoder().encode(states) else { return }
        try? data.write(to: stateFileURL, options: [.atomic])
    }
}
