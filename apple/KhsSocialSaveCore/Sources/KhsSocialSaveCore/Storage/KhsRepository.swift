import Foundation
import Combine

/// Unified observable repository shared across iOS Main App, iOS Share Extension, and macOS App.
@MainActor
public final class KhsRepository: ObservableObject {
    @Published public private(set) var collections: [CollectionItem] = []
    @Published public private(set) var allItems: [SavedItem] = []
    @Published public private(set) var prefs: UserPreferences

    private let store: KhsLocalStore
    private let prefsStore: KhsPreferencesStore
    private let downloadManager: MediaDownloadManager
    private let syncApi: SyncApiClient
    private var activeTasks: [String: Task<Void, Never>] = [:]
    private var syncTask: Task<Void, Never>?

    public init(
        store: KhsLocalStore = KhsLocalStore(),
        prefsStore: KhsPreferencesStore = KhsPreferencesStore(),
        downloadManager: MediaDownloadManager = MediaDownloadManager(),
        syncApi: SyncApiClient = SyncApiClient()
    ) {
        self.store = store
        self.prefsStore = prefsStore
        self.downloadManager = downloadManager
        self.syncApi = syncApi
        self.prefs = prefsStore.load()
    }

    // MARK: - Derived Views

    public var activeCollections: [CollectionItem] {
        collections
            .filter { !$0.isDeleted }
            .sorted { a, b in
                if a.isDefault != b.isDefault { return a.isDefault }
                return a.updatedAt > b.updatedAt
            }
    }

    public var activeItems: [SavedItem] {
        allItems
            .filter { !$0.isDeleted }
            .sorted { $0.savedAt > $1.savedAt }
    }

    public var pinnedItems: [SavedItem] {
        activeItems
            .filter(\.isPinned)
            .sorted { ($0.pinnedAt ?? 0) > ($1.pinnedAt ?? 0) }
    }

    public var offlineAndActiveItems: [SavedItem] {
        activeItems.filter { item in
            item.isOfflineReady ||
            item.downloadStatus == .queued ||
            item.downloadStatus == .downloading ||
            item.downloadStatus == .failed
        }
    }

    public var offlineReadyCount: Int {
        activeItems.filter(\.isOfflineReady).count
    }

    public var collectionSummaries: [CollectionSummary] {
        let grouped = Dictionary(grouping: activeItems, by: \.collectionId)
        return activeCollections.map { col in
            let items = grouped[col.id] ?? []
            let previews = items.compactMap(\.bestPreviewSource).prefix(4)
            return CollectionSummary(
                collection: col,
                itemCount: items.count,
                offlineCount: items.filter(\.isOfflineReady).count,
                previewSources: Array(previews)
            )
        }
    }

    public func items(in collectionId: String?) -> [SavedItem] {
        guard let collectionId else { return activeItems }
        return activeItems.filter { $0.collectionId == collectionId }
    }

    public func collection(byId id: String?) -> CollectionItem? {
        guard let id else { return nil }
        return activeCollections.first { $0.id == id }
    }

    public func item(byId id: String) -> SavedItem? {
        activeItems.first { $0.id == id }
    }

    // MARK: - Reload & Pending Queue Pickup (Share Extension -> Main App)

    public func reloadFromDisk(pickUpPendingDownloads: Bool = true) async {
        prefs = prefsStore.load()
        let (_, snapshot) = await store.mutate { snap in
            if !snap.collections.contains(where: { !$0.isDeleted && $0.isDefault }) {
                if let firstActive = snap.collections.firstIndex(where: { !$0.isDeleted }) {
                    snap.collections[firstActive].isDefault = true
                } else {
                    snap.collections.append(
                        CollectionItem(name: "ذخیره‌های عمومی", colorKey: "mint", isDefault: true)
                    )
                }
            }
        }
        applySnapshot(snapshot)

        if pickUpPendingDownloads {
            let pending = activeItems.filter { item in
                item.pendingOfflineDownload || item.downloadStatus == .queued
            }
            for item in pending {
                if activeTasks[item.id] == nil {
                    if item.pendingOfflineDownload {
                        await startOfflineDownload(itemId: item.id)
                    } else {
                        await startOfflineDownload(itemId: item.id)
                    }
                }
            }
        }
    }

    private func applySnapshot(_ snapshot: VaultSnapshot) {
        self.collections = snapshot.collections
        self.allItems = snapshot.items
    }

    // MARK: - Collections CRUD

    @discardableResult
    public func ensureDefaultCollection() async -> CollectionItem {
        let (col, snap) = await store.mutate { snap -> CollectionItem in
            if let existing = snap.collections.first(where: { !$0.isDeleted && $0.isDefault }) {
                return existing
            }
            if let first = snap.collections.first(where: { !$0.isDeleted }) {
                return first
            }
            let created = CollectionItem(name: "ذخیره‌های عمومی", colorKey: "mint", isDefault: true)
            snap.collections.append(created)
            return created
        }
        applySnapshot(snap)
        return col
    }

    @discardableResult
    public func createCollection(name: String, colorKey: String) async -> CollectionItem? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let (created, snap) = await store.mutate { snap -> CollectionItem in
            if let existing = snap.collections.first(where: { !$0.isDeleted && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                return existing
            }
            let now = KhsClock.nowMs()
            let col = CollectionItem(name: trimmed, colorKey: colorKey, isDefault: false, createdAt: now, updatedAt: now)
            snap.collections.append(col)
            return col
        }
        applySnapshot(snap)
        scheduleBackgroundSync()
        return created
    }

    public func updateCollection(_ collection: CollectionItem, newName: String, newColorKey: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let (_, snap) = await store.mutate { snap in
            if let idx = snap.collections.firstIndex(where: { $0.id == collection.id }) {
                snap.collections[idx].name = trimmed
                snap.collections[idx].colorKey = newColorKey
                snap.collections[idx].updatedAt = KhsClock.nowMs()
            }
        }
        applySnapshot(snap)
        scheduleBackgroundSync()
    }

    public func deleteCollection(_ collection: CollectionItem) async {
        guard !collection.isDefault else { return }
        let fallback = await ensureDefaultCollection()
        let now = KhsClock.nowMs()
        let (_, snap) = await store.mutate { snap in
            for i in snap.items.indices where snap.items[i].collectionId == collection.id && !snap.items[i].isDeleted {
                snap.items[i].collectionId = fallback.id
                snap.items[i].updatedAt = now
            }
            if let idx = snap.collections.firstIndex(where: { $0.id == collection.id }) {
                snap.collections[idx].deletedAt = now
                snap.collections[idx].updatedAt = now
            }
        }
        applySnapshot(snap)
        scheduleBackgroundSync()
    }

    // MARK: - Save & Manage Items

    /// Saves a shared or pasted link. When `runExtractionInProcess` is false (e.g., from Share Extension),
    /// it writes immediately to the shared App Group store and marks `pendingOfflineDownload` so the Main App picks it up.
    @discardableResult
    public func saveSharedLink(
        rawUrlOrText: String,
        collectionId: String?,
        customTitle: String = "",
        downloadOffline: Bool = false,
        runExtractionInProcess: Bool = true
    ) async throws -> SavedItem {
        guard let parsed = SocialUrlParser.parse(rawUrlOrText) else {
            throw NSError(domain: "KhsSave", code: 400, userInfo: [NSLocalizedDescriptionKey: "لینک معتبر نیست"])
        }

        let targetColId: String
        if let cid = collectionId, !cid.isEmpty, activeCollections.contains(where: { $0.id == cid }) {
            targetColId = cid
        } else {
            targetColId = await ensureDefaultCollection().id
        }

        let now = KhsClock.nowMs()
        let newItem = SavedItem(
            collectionId: targetColId,
            originalUrl: parsed.originalUrl,
            canonicalUrl: parsed.canonicalUrl,
            shortcode: parsed.shortcode,
            postType: parsed.postType,
            title: customTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            isVideo: parsed.postType == .reel || parsed.postType == .tv || parsed.postType.isYouTube || parsed.isDirectMedia,
            downloadStatus: downloadOffline ? .queued : .none,
            savedAt: now,
            updatedAt: now,
            pendingOfflineDownload: downloadOffline && !runExtractionInProcess
        )

        let (_, snap) = await store.mutate { snap in
            snap.items.insert(newItem, at: 0)
            if let cIdx = snap.collections.firstIndex(where: { $0.id == targetColId }) {
                snap.collections[cIdx].updatedAt = now
            }
        }
        applySnapshot(snap)

        prefs = prefsStore.update { $0.lastUsedCollectionId = targetColId }

        if runExtractionInProcess {
            enqueueProcessing(itemId: newItem.id, downloadMedia: downloadOffline)
            scheduleBackgroundSync()
        }
        return newItem
    }

    public func startOfflineDownload(
        itemId: String,
        directUrlOverride: String? = nil,
        slideIndex: Int = -1
    ) async {
        let (_, snap) = await store.mutate { snap in
            if let idx = snap.items.firstIndex(where: { $0.id == itemId }) {
                snap.items[idx].downloadStatus = .queued
                snap.items[idx].downloadProgress = 0
                snap.items[idx].downloadError = nil
                snap.items[idx].pendingOfflineDownload = false
            }
        }
        applySnapshot(snap)
        enqueueProcessing(itemId: itemId, downloadMedia: true, directUrlOverride: directUrlOverride, slideIndex: slideIndex)
    }

    public func refreshItemMetadata(itemId: String) async {
        enqueueProcessing(itemId: itemId, downloadMedia: false)
    }

    public func cancelDownload(itemId: String) {
        activeTasks[itemId]?.cancel()
        activeTasks.removeValue(forKey: itemId)
    }

    private func enqueueProcessing(
        itemId: String,
        downloadMedia: Bool,
        directUrlOverride: String? = nil,
        slideIndex: Int = -1
    ) {
        activeTasks[itemId]?.cancel()
        let currentPrefs = prefs
        let manager = downloadManager
        let localStore = store

        let task = Task { [weak self] in
            guard let self else { return }
            guard let item = self.item(byId: itemId) else { return }

            if downloadMedia {
                let (_, s) = await localStore.mutate { snap in
                    if let idx = snap.items.firstIndex(where: { $0.id == itemId }) {
                        snap.items[idx].downloadStatus = .downloading
                        snap.items[idx].downloadProgress = 5
                        snap.items[idx].downloadError = nil
                    }
                }
                self.applySnapshot(s)
            }

            let outcome = await manager.processItem(
                item,
                prefs: currentPrefs,
                downloadMedia: downloadMedia,
                directUrlOverride: directUrlOverride,
                slideIndex: slideIndex
            ) { [weak self] pct, slidesUpdate in
                guard let self else { return }
                let (_, updated) = await localStore.mutate { snap in
                    if let idx = snap.items.firstIndex(where: { $0.id == itemId }) {
                        snap.items[idx].downloadStatus = .downloading
                        snap.items[idx].downloadProgress = pct
                        if let slidesUpdate {
                            snap.items[idx].slides = slidesUpdate
                        }
                    }
                }
                await MainActor.run {
                    self.applySnapshot(updated)
                }
            }

            guard !Task.isCancelled else { return }

            let (_, finalSnap) = await localStore.mutate { snap in
                if let idx = snap.items.firstIndex(where: { $0.id == itemId }) {
                    if !outcome.title.isEmpty && snap.items[idx].title.isEmpty {
                        snap.items[idx].title = outcome.title
                    }
                    if !outcome.caption.isEmpty {
                        snap.items[idx].caption = outcome.caption
                    }
                    if !outcome.authorUsername.isEmpty {
                        snap.items[idx].authorUsername = outcome.authorUsername
                    }
                    if let rt = outcome.remoteThumbnailUrl {
                        snap.items[idx].remoteThumbnailUrl = rt
                    }
                    if let rm = outcome.remoteMediaUrl {
                        snap.items[idx].remoteMediaUrl = rm
                    }
                    if let lt = outcome.localThumbnailRelPath {
                        snap.items[idx].localThumbnailRelPath = lt
                    }
                    if let lm = outcome.localMediaRelPath {
                        snap.items[idx].localMediaRelPath = lm
                    }
                    if let rc = outcome.resolvedCanonicalUrl, !rc.isEmpty {
                        snap.items[idx].canonicalUrl = rc
                    }
                    if let rs = outcome.resolvedShortcode, !rs.isEmpty {
                        snap.items[idx].shortcode = rs
                    }
                    snap.items[idx].isVideo = outcome.isVideo
                    snap.items[idx].fileSizeBytes = outcome.fileSizeBytes
                    snap.items[idx].slides = outcome.slides
                    snap.items[idx].downloadStatus = outcome.status
                    snap.items[idx].downloadProgress = outcome.status == .completed ? 100 : 0
                    snap.items[idx].downloadError = outcome.errorMessage
                    snap.items[idx].pendingOfflineDownload = false
                    snap.items[idx].updatedAt = KhsClock.nowMs()
                }
            }
            self.applySnapshot(finalSnap)
            self.activeTasks.removeValue(forKey: itemId)
            self.scheduleBackgroundSync()
        }
        activeTasks[itemId] = task
    }

    public func moveItemToCollection(itemId: String, targetCollectionId: String) async {
        let now = KhsClock.nowMs()
        let (_, snap) = await store.mutate { snap in
            if let idx = snap.items.firstIndex(where: { $0.id == itemId }) {
                snap.items[idx].collectionId = targetCollectionId
                snap.items[idx].updatedAt = now
            }
            if let cIdx = snap.collections.firstIndex(where: { $0.id == targetCollectionId }) {
                snap.collections[cIdx].updatedAt = now
            }
        }
        applySnapshot(snap)
        scheduleBackgroundSync()
    }

    public func updateItemTitle(itemId: String, newTitle: String) async {
        let now = KhsClock.nowMs()
        let (_, snap) = await store.mutate { snap in
            if let idx = snap.items.firstIndex(where: { $0.id == itemId }) {
                snap.items[idx].title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                snap.items[idx].updatedAt = now
            }
        }
        applySnapshot(snap)
        scheduleBackgroundSync()
    }

    /// Pin or unpin an item to appear at the top of Collections (strict max 3 pinned items).
    @discardableResult
    public func togglePinItem(_ item: SavedItem) async -> (Bool, String) {
        let now = KhsClock.nowMs()
        if item.isPinned {
            let (_, snap) = await store.mutate { snap in
                if let idx = snap.items.firstIndex(where: { $0.id == item.id }) {
                    snap.items[idx].pinnedAt = nil
                    snap.items[idx].updatedAt = now
                }
            }
            applySnapshot(snap)
            scheduleBackgroundSync()
            return (true, "از بخش پین‌شده‌ها برداشته شد")
        } else {
            if pinnedItems.count >= 3 {
                return (false, "حداکثر ۳ پست می‌توانید پین کنید؛ ابتدا یکی از موارد پین‌شده را بردارید")
            }
            let (_, snap) = await store.mutate { snap in
                if let idx = snap.items.firstIndex(where: { $0.id == item.id }) {
                    snap.items[idx].pinnedAt = now
                    snap.items[idx].updatedAt = now
                }
            }
            applySnapshot(snap)
            scheduleBackgroundSync()
            return (true, "بالای کالکشن‌ها پین شد")
        }
    }

    /// Attach a local video/image file from the device as offline media for an item.
    public func attachLocalMedia(itemId: String, sourceURL: URL, isVideo: Bool) async -> Bool {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }

        let ext = isVideo ? "mp4" : "jpg"
        let safeId = String(itemId.filter { $0.isLetter || $0.isNumber }.prefix(12))
        let fileName = "local_\(safeId)_\(KhsClock.nowMs()).\(ext)"
        let destURL = AppGroupContainer.offlineMediaDirectory().appendingPathComponent(fileName)

        do {
            let data = try Data(contentsOf: sourceURL)
            try data.write(to: destURL, options: .atomic)
            let relPath = "offline_media/\(fileName)"
            let size = Int64(data.count)

            var thumbRel: String?
            if isVideo {
                if let jpg = await AVFoundationMp4Muxer.extractVideoThumbnailData(from: destURL) {
                    let tName = "thumb_\(safeId).jpg"
                    let tURL = AppGroupContainer.thumbnailsDirectory().appendingPathComponent(tName)
                    try? jpg.write(to: tURL, options: .atomic)
                    thumbRel = "thumbnails/\(tName)"
                }
            } else {
                thumbRel = relPath
            }

            let (_, snap) = await store.mutate { snap in
                if let idx = snap.items.firstIndex(where: { $0.id == itemId }) {
                    snap.items[idx].localMediaRelPath = relPath
                    if let thumbRel { snap.items[idx].localThumbnailRelPath = thumbRel }
                    snap.items[idx].fileSizeBytes = size
                    snap.items[idx].isVideo = isVideo
                    snap.items[idx].downloadStatus = .completed
                    snap.items[idx].downloadProgress = 100
                    snap.items[idx].downloadError = nil
                    snap.items[idx].updatedAt = KhsClock.nowMs()
                }
            }
            applySnapshot(snap)
            return true
        } catch {
            return false
        }
    }

    public func deleteOfflineMediaOnly(_ item: SavedItem) async {
        cancelDownload(itemId: item.id)
        if let mediaURL = item.resolvedLocalMediaURL {
            try? FileManager.default.removeItem(at: mediaURL)
        }
        for s in item.slides {
            if let sURL = s.resolvedLocalURL {
                try? FileManager.default.removeItem(at: sURL)
            }
        }
        let (_, snap) = await store.mutate { snap in
            if let idx = snap.items.firstIndex(where: { $0.id == item.id }) {
                snap.items[idx].localMediaRelPath = nil
                snap.items[idx].fileSizeBytes = 0
                snap.items[idx].downloadStatus = .none
                snap.items[idx].downloadProgress = 0
                snap.items[idx].downloadError = nil
                snap.items[idx].slides = snap.items[idx].slides.map {
                    MediaSlide(index: $0.index, remoteUrl: $0.remoteUrl, thumbnailUrl: $0.thumbnailUrl, isVideo: $0.isVideo, localRelPath: nil, fileSizeBytes: 0)
                }
            }
        }
        applySnapshot(snap)
    }

    public func deleteItemCompletely(_ item: SavedItem) async {
        cancelDownload(itemId: item.id)
        if let mediaURL = item.resolvedLocalMediaURL { try? FileManager.default.removeItem(at: mediaURL) }
        if let thumbURL = item.resolvedLocalThumbnailURL { try? FileManager.default.removeItem(at: thumbURL) }
        for s in item.slides {
            if let sURL = s.resolvedLocalURL { try? FileManager.default.removeItem(at: sURL) }
        }
        let now = KhsClock.nowMs()
        let (_, snap) = await store.mutate { snap in
            if let idx = snap.items.firstIndex(where: { $0.id == item.id }) {
                snap.items[idx].deletedAt = now
                snap.items[idx].pinnedAt = nil
                snap.items[idx].localMediaRelPath = nil
                snap.items[idx].downloadStatus = .none
                snap.items[idx].updatedAt = now
            }
        }
        applySnapshot(snap)
        scheduleBackgroundSync()
    }

    public func clearAllOfflineFiles() async {
        for (_, t) in activeTasks { t.cancel() }
        activeTasks.removeAll()

        let mediaDir = AppGroupContainer.offlineMediaDirectory()
        if let files = try? FileManager.default.contentsOfDirectory(at: mediaDir, includingPropertiesForKeys: nil) {
            for f in files { try? FileManager.default.removeItem(at: f) }
        }

        let (_, snap) = await store.mutate { snap in
            for i in snap.items.indices {
                snap.items[i].localMediaRelPath = nil
                snap.items[i].fileSizeBytes = 0
                snap.items[i].downloadStatus = .none
                snap.items[i].downloadProgress = 0
                snap.items[i].downloadError = nil
                snap.items[i].slides = snap.items[i].slides.map {
                    MediaSlide(index: $0.index, remoteUrl: $0.remoteUrl, thumbnailUrl: $0.thumbnailUrl, isVideo: $0.isVideo, localRelPath: nil, fileSizeBytes: 0)
                }
            }
        }
        applySnapshot(snap)
    }

    public func calculateOfflineStorageBytes() -> Int64 {
        let dirs = [AppGroupContainer.offlineMediaDirectory(), AppGroupContainer.thumbnailsDirectory()]
        var total: Int64 = 0
        for dir in dirs {
            if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
                for f in files {
                    let size = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    total += Int64(size)
                }
            }
        }
        return total
    }

    // MARK: - Preferences Updates

    public func updatePreferences(_ mutate: (inout UserPreferences) -> Void) {
        prefs = prefsStore.update(mutate)
    }

    // MARK: - Optional Cloud Sync (`save.aminkhs.com`)

    public func loginAndSync(serverUrl: String, username: String, password: String) async -> AuthResult {
        let res = await syncApi.login(serverUrl: serverUrl, username: username, password: password)
        if res.ok {
            let normalized = SyncApiClient.normalizeBaseUrl(serverUrl)
            prefs = prefsStore.update {
                $0.authUsername = res.username
                $0.authToken = res.token
                $0.syncServerUrl = normalized
                $0.lastSyncAt = 0
                $0.lastSyncStatus = ""
            }
            _ = await syncWithCloud()
        }
        return res
    }

    public func registerAndSync(serverUrl: String, username: String, password: String, inviteCode: String = "") async -> AuthResult {
        let res = await syncApi.register(serverUrl: serverUrl, username: username, password: password, inviteCode: inviteCode)
        if res.ok {
            let normalized = SyncApiClient.normalizeBaseUrl(serverUrl)
            prefs = prefsStore.update {
                $0.authUsername = res.username
                $0.authToken = res.token
                $0.syncServerUrl = normalized
                $0.lastSyncAt = 0
                $0.lastSyncStatus = ""
            }
            _ = await syncWithCloud()
        }
        return res
    }

    public func logoutAccount() async {
        let current = prefs
        if current.isLoggedIn {
            await syncApi.logout(serverUrl: current.syncServerUrl, token: current.authToken)
        }
        prefs = prefsStore.update {
            $0.authUsername = ""
            $0.authToken = ""
            $0.lastSyncAt = 0
            $0.lastSyncStatus = ""
        }
    }

    public func scheduleBackgroundSync() {
        guard prefs.isLoggedIn else { return }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            _ = await self?.syncWithCloud()
        }
    }

    public func syncWithCloud() async -> (Bool, String) {
        let current = prefs
        guard current.isLoggedIn else { return (false, "وارد حساب کاربری نشده‌اید") }

        let snapshot = await store.load()
        let colSyncById = Dictionary(uniqueKeysWithValues: snapshot.collections.map { ($0.id, $0.syncId) })

        let outgoingCols = snapshot.collections.map { c in
            RemoteCollectionDto(
                syncId: c.syncId,
                name: c.name,
                colorKey: c.colorKey,
                isDefault: c.isDefault,
                createdAt: c.createdAt,
                updatedAt: c.updatedAt,
                deletedAt: c.deletedAt
            )
        }

        let outgoingItems = snapshot.items.map { i in
            RemoteItemDto(
                syncId: i.syncId,
                collectionSyncId: i.collectionId.flatMap { colSyncById[$0] },
                originalUrl: i.originalUrl,
                canonicalUrl: i.canonicalUrl,
                shortcode: i.shortcode,
                postType: i.postType.rawValue,
                title: i.title,
                caption: i.caption,
                authorUsername: i.authorUsername,
                remoteThumbnailUrl: i.remoteThumbnailUrl,
                isVideo: i.isVideo,
                savedAt: i.savedAt,
                updatedAt: i.updatedAt,
                deletedAt: i.deletedAt,
                pinnedAt: i.pinnedAt
            )
        }

        let resp = await syncApi.sync(
            serverUrl: current.syncServerUrl,
            token: current.authToken,
            lastSyncAt: current.lastSyncAt,
            collections: outgoingCols,
            items: outgoingItems
        )

        guard resp.ok else {
            if resp.unauthorized {
                prefs = prefsStore.update {
                    $0.authUsername = ""
                    $0.authToken = ""
                    $0.lastSyncAt = 0
                    $0.lastSyncStatus = ""
                }
            } else {
                prefs = prefsStore.update {
                    $0.lastSyncStatus = resp.error ?? "خطا در همگام‌سازی"
                }
            }
            return (false, resp.error ?? "خطا در همگام‌سازی")
        }

        var newlyImportedIdsToFetch: [String] = []
        let (_, mergedSnap) = await store.mutate { snap in
            // 1. Merge remote collections
            for rc in resp.collections {
                if let idx = snap.collections.firstIndex(where: { $0.syncId == rc.syncId }) {
                    if rc.updatedAt >= snap.collections[idx].updatedAt {
                        snap.collections[idx].name = rc.name
                        snap.collections[idx].colorKey = rc.colorKey
                        snap.collections[idx].updatedAt = rc.updatedAt
                        snap.collections[idx].deletedAt = rc.deletedAt
                    }
                } else if rc.deletedAt == nil {
                    if rc.isDefault,
                       let defIdx = snap.collections.firstIndex(where: { !$0.isDeleted && $0.isDefault && $0.name == rc.name }) {
                        snap.collections[defIdx].syncId = rc.syncId
                        snap.collections[defIdx].colorKey = rc.colorKey
                        snap.collections[defIdx].updatedAt = max(snap.collections[defIdx].updatedAt, rc.updatedAt)
                    } else {
                        let hasDefault = snap.collections.contains(where: { !$0.isDeleted && $0.isDefault })
                        snap.collections.append(
                            CollectionItem(
                                id: rc.syncId,
                                syncId: rc.syncId,
                                name: rc.name,
                                colorKey: rc.colorKey,
                                isDefault: rc.isDefault && !hasDefault,
                                createdAt: rc.createdAt,
                                updatedAt: rc.updatedAt,
                                deletedAt: nil
                            )
                        )
                    }
                }
            }

            // Ensure default exists
            let defaultId: String
            if let def = snap.collections.first(where: { !$0.isDeleted && $0.isDefault }) {
                defaultId = def.id
            } else {
                let def = CollectionItem(name: "ذخیره‌های عمومی", colorKey: "mint", isDefault: true)
                snap.collections.append(def)
                defaultId = def.id
            }

            let colIdBySync = Dictionary(uniqueKeysWithValues: snap.collections.map { ($0.syncId, $0.id) })

            // 2. Merge remote items (preserving local offline files!)
            for ri in resp.items {
                let targetColId = ri.collectionSyncId.flatMap { colIdBySync[$0] } ?? defaultId
                if let idx = snap.items.firstIndex(where: { $0.syncId == ri.syncId }) {
                    if ri.updatedAt >= snap.items[idx].updatedAt {
                        if ri.deletedAt != nil {
                            if let m = snap.items[idx].resolvedLocalMediaURL { try? FileManager.default.removeItem(at: m) }
                            if let t = snap.items[idx].resolvedLocalThumbnailURL { try? FileManager.default.removeItem(at: t) }
                            snap.items[idx].localMediaRelPath = nil
                            snap.items[idx].downloadStatus = .none
                        }
                        snap.items[idx].collectionId = targetColId
                        snap.items[idx].originalUrl = ri.originalUrl
                        snap.items[idx].canonicalUrl = ri.canonicalUrl
                        snap.items[idx].shortcode = ri.shortcode ?? snap.items[idx].shortcode
                        snap.items[idx].postType = PostType.fromRaw(ri.postType)
                        if !ri.title.isEmpty { snap.items[idx].title = ri.title }
                        if !ri.caption.isEmpty { snap.items[idx].caption = ri.caption }
                        if !ri.authorUsername.isEmpty { snap.items[idx].authorUsername = ri.authorUsername }
                        if let rt = ri.remoteThumbnailUrl { snap.items[idx].remoteThumbnailUrl = rt }
                        snap.items[idx].isVideo = ri.isVideo
                        snap.items[idx].updatedAt = ri.updatedAt
                        snap.items[idx].deletedAt = ri.deletedAt
                        snap.items[idx].pinnedAt = ri.deletedAt != nil ? nil : ri.pinnedAt
                    }
                } else if ri.deletedAt == nil {
                    let created = SavedItem(
                        id: ri.syncId,
                        syncId: ri.syncId,
                        collectionId: targetColId,
                        originalUrl: ri.originalUrl,
                        canonicalUrl: ri.canonicalUrl,
                        shortcode: ri.shortcode,
                        postType: PostType.fromRaw(ri.postType),
                        title: ri.title,
                        caption: ri.caption,
                        authorUsername: ri.authorUsername,
                        remoteThumbnailUrl: ri.remoteThumbnailUrl,
                        isVideo: ri.isVideo,
                        downloadStatus: .none,
                        savedAt: ri.savedAt,
                        updatedAt: ri.updatedAt,
                        deletedAt: nil,
                        pinnedAt: ri.pinnedAt
                    )
                    snap.items.append(created)
                    if (ri.remoteThumbnailUrl ?? "").isEmpty && ri.title.isEmpty {
                        newlyImportedIdsToFetch.append(created.id)
                    }
                }
            }
        }

        applySnapshot(mergedSnap)
        prefs = prefsStore.update {
            if resp.serverTime > 0 { $0.lastSyncAt = resp.serverTime }
            $0.lastSyncStatus = "همگام‌سازی موفق"
        }

        for id in newlyImportedIdsToFetch.prefix(6) {
            await refreshItemMetadata(itemId: id)
        }
        return (true, "همگام‌سازی با موفقیت انجام شد")
    }

    // MARK: - Backup JSON & HTML/JSON Import

    public func exportBackupJson() -> String {
        let colsPayload: [[String: Any]] = activeCollections.map { c in
            [
                "id": c.id,
                "syncId": c.syncId,
                "name": c.name,
                "colorKey": c.colorKey,
                "isDefault": c.isDefault
            ]
        }
        let itemsPayload: [[String: Any]] = activeItems.map { i in
            [
                "syncId": i.syncId,
                "collectionId": i.collectionId as Any? ?? NSNull(),
                "originalUrl": i.originalUrl,
                "canonicalUrl": i.canonicalUrl,
                "shortcode": i.shortcode as Any? ?? NSNull(),
                "postType": i.postType.rawValue,
                "title": i.title,
                "caption": i.caption,
                "authorUsername": i.authorUsername,
                "savedAt": i.savedAt,
                "pinnedAt": i.pinnedAt as Any? ?? NSNull()
            ]
        }
        let root: [String: Any] = [
            "app": "KhsSave",
            "version": 2,
            "exportedAt": KhsClock.nowMs(),
            "collections": colsPayload,
            "items": itemsPayload
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    public func importCollectionsFromFile(_ rawContent: String) async throws -> (collectionsCreated: Int, itemsImported: Int) {
        if SocialExportImporter.isNativeKhsBackup(rawContent) {
            let count = try await importNativeBackupJson(rawContent)
            return (0, count)
        }

        let parsed = SocialExportImporter.parseExport(rawContent)
        guard !parsed.collections.isEmpty || parsed.totalItems > 0 else {
            throw NSError(domain: "KhsImport", code: 400, userInfo: [NSLocalizedDescriptionKey: "فایل خروجی معتبر نبود یا کالکشنی در آن یافت نشد"])
        }

        let defaultCol = await ensureDefaultCollection()
        var existingKeys = Set(activeItems.map { "\($0.collectionId ?? "")|\($0.canonicalUrl)" })
        var colsCreated = 0
        var itemsImported = 0
        let now = KhsClock.nowMs()

        for col in parsed.collections {
            let targetColId: String
            if col.isDefaultBucket {
                targetColId = defaultCol.id
            } else if let existing = activeCollections.first(where: { $0.name.caseInsensitiveCompare(col.name) == .orderedSame }) {
                targetColId = existing.id
            } else if let created = await createCollection(name: col.name, colorKey: col.colorKey) {
                colsCreated += 1
                targetColId = created.id
            } else {
                targetColId = defaultCol.id
            }

            var toInsert: [SavedItem] = []
            for item in col.items {
                let dedupKey = "\(targetColId)|\(item.canonicalUrl)"
                if existingKeys.insert(dedupKey).inserted {
                    toInsert.append(
                        SavedItem(
                            collectionId: targetColId,
                            originalUrl: item.originalUrl,
                            canonicalUrl: item.canonicalUrl,
                            shortcode: item.shortcode,
                            postType: item.postType,
                            title: item.title,
                            caption: item.caption,
                            authorUsername: item.authorUsername,
                            isVideo: item.isVideo,
                            downloadStatus: .none,
                            savedAt: item.savedAt,
                            updatedAt: now
                        )
                    )
                    itemsImported += 1
                }
            }

            if !toInsert.isEmpty {
                let (_, snap) = await store.mutate { snap in
                    snap.items.append(contentsOf: toInsert)
                    if let cIdx = snap.collections.firstIndex(where: { $0.id == targetColId }) {
                        snap.collections[cIdx].updatedAt = now
                    }
                }
                applySnapshot(snap)
            }
        }

        scheduleBackgroundSync()
        return (colsCreated, itemsImported)
    }

    private func importNativeBackupJson(_ rawJson: String) async throws -> Int {
        guard let data = rawJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "KhsImport", code: 400, userInfo: [NSLocalizedDescriptionKey: "فرمت JSON معتبر نیست"])
        }

        var colMap: [String: String] = [:]
        if let colsArr = root["collections"] as? [[String: Any]] {
            for c in colsArr {
                let name = ((c["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let oldId: String
                if let s = c["id"] as? String { oldId = s }
                else if let n = c["id"] as? NSNumber { oldId = n.stringValue }
                else { oldId = name }

                if let created = await createCollection(name: name, colorKey: (c["colorKey"] as? String) ?? "mint") {
                    colMap[oldId] = created.id
                }
            }
        }

        let defaultCol = await ensureDefaultCollection()
        let itemsArr = root["items"] as? [[String: Any]] ?? []
        var existingKeys = Set(activeItems.map { "\($0.collectionId ?? "")|\($0.canonicalUrl)" })
        var toInsert: [SavedItem] = []
        let now = KhsClock.nowMs()

        for obj in itemsArr {
            let canonical = ((obj["canonicalUrl"] as? String) ?? "").isEmpty
                ? ((obj["originalUrl"] as? String) ?? "")
                : ((obj["canonicalUrl"] as? String) ?? "")
            guard !canonical.isEmpty else { continue }

            let oldColKey: String?
            if let s = obj["collectionId"] as? String { oldColKey = s }
            else if let n = obj["collectionId"] as? NSNumber { oldColKey = n.stringValue }
            else { oldColKey = nil }

            let targetColId = oldColKey.flatMap { colMap[$0] } ?? defaultCol.id
            let dedupKey = "\(targetColId)|\(canonical)"
            guard existingKeys.insert(dedupKey).inserted else { continue }

            let savedAt: Int64
            if let n = obj["savedAt"] as? NSNumber { savedAt = n.int64Value }
            else { savedAt = now }

            toInsert.append(
                SavedItem(
                    collectionId: targetColId,
                    originalUrl: (obj["originalUrl"] as? String) ?? canonical,
                    canonicalUrl: canonical,
                    shortcode: obj["shortcode"] as? String,
                    postType: PostType.fromRaw(obj["postType"] as? String),
                    title: (obj["title"] as? String) ?? "",
                    caption: (obj["caption"] as? String) ?? "",
                    authorUsername: (obj["authorUsername"] as? String) ?? "",
                    savedAt: savedAt,
                    updatedAt: now
                )
            )
        }

        if !toInsert.isEmpty {
            let (_, snap) = await store.mutate { snap in
                snap.items.append(contentsOf: toInsert)
            }
            applySnapshot(snap)
        }
        scheduleBackgroundSync()
        return toInsert.count
    }
}
