package ir.khs.save.data

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import ir.khs.save.media.InstagramUrlParser
import ir.khs.save.media.MediaDownloadWorker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

class KhsRepository(
    private val context: Context,
    private val db: KhsDatabase,
    val prefs: PreferencesStore,
    private val syncApi: SyncApiClient = SyncApiClient()
) {
    private val collectionDao = db.collectionDao()
    private val itemDao = db.savedItemDao()
    private val workManager = WorkManager.getInstance(context)

    val collections: Flow<List<CollectionEntity>> = collectionDao.observeAll()
    val allItems: Flow<List<SavedItemEntity>> = itemDao.observeAll()
    val offlineItems: Flow<List<SavedItemEntity>> = itemDao.observeOfflineAndActive()
    val pinnedItems: Flow<List<SavedItemEntity>> = itemDao.observePinned()

    val collectionSummaries: Flow<List<CollectionSummary>> =
        combine(collections, allItems) { cols, items ->
            val byCol = items.groupBy { it.collectionId }
            cols.map { col ->
                val list = byCol[col.id].orEmpty()
                val previews = list.mapNotNull { it.localThumbnailPath ?: it.remoteThumbnailUrl ?: it.localMediaPath }
                    .take(4)
                CollectionSummary(
                    collection = col,
                    itemCount = list.size,
                    offlineCount = list.count { it.isOfflineReady },
                    previewPaths = previews
                )
            }
        }

    fun observeCollection(id: Long): Flow<CollectionEntity?> = collectionDao.observeById(id)
    fun observeItemsInCollection(collectionId: Long): Flow<List<SavedItemEntity>> =
        itemDao.observeByCollection(collectionId)
    fun observeItem(id: Long): Flow<SavedItemEntity?> = itemDao.observeById(id)

    suspend fun ensureDefaultCollection(): CollectionEntity {
        val existing = collectionDao.getDefaultCollection()
        if (existing != null) return existing
        val all = collectionDao.getAll()
        if (all.isNotEmpty()) return all.first()
        val id = collectionDao.insert(
            CollectionEntity(
                name = "ذخیره‌های عمومی",
                colorKey = "mint",
                isDefault = true
            )
        )
        return collectionDao.getById(id)!!
    }

    suspend fun createCollection(name: String, colorKey: String): Long {
        val trimmed = name.trim()
        require(trimmed.isNotEmpty()) { "نام کالکشن نمی‌تواند خالی باشد" }
        val existing = collectionDao.findByName(trimmed)
        if (existing != null) return existing.id
        val now = System.currentTimeMillis()
        val id = collectionDao.insert(
            CollectionEntity(
                name = trimmed,
                colorKey = colorKey,
                isDefault = false,
                createdAt = now,
                updatedAt = now
            )
        )
        scheduleBackgroundSync()
        return id
    }

    suspend fun updateCollection(collection: CollectionEntity, newName: String, newColorKey: String) {
        val trimmed = newName.trim()
        if (trimmed.isEmpty()) return
        collectionDao.update(
            collection.copy(
                name = trimmed,
                colorKey = newColorKey,
                updatedAt = System.currentTimeMillis()
            )
        )
        scheduleBackgroundSync()
    }

    suspend fun deleteCollection(collection: CollectionEntity) {
        if (collection.isDefault) return
        val now = System.currentTimeMillis()
        val fallback = ensureDefaultCollection()
        val items = itemDao.getAll().filter { it.collectionId == collection.id }
        items.forEach { itemDao.moveToCollection(it.id, fallback.id, now) }
        collectionDao.softDelete(collection.id, now)
        scheduleBackgroundSync()
    }

    /**
     * Save a shared or pasted Instagram/YouTube link into a collection and optionally enqueue offline download.
     */
    suspend fun saveSharedLink(
        rawUrlOrText: String,
        collectionId: Long,
        customTitle: String = "",
        downloadOffline: Boolean = false
    ): Long {
        val parsed = InstagramUrlParser.parse(rawUrlOrText)
            ?: throw IllegalArgumentException("لینک معتبر نیست")

        val now = System.currentTimeMillis()
        val itemId = itemDao.insert(
            SavedItemEntity(
                collectionId = collectionId,
                originalUrl = parsed.originalUrl,
                canonicalUrl = parsed.canonicalUrl,
                shortcode = parsed.shortcode,
                postType = parsed.postType.name,
                title = customTitle.trim(),
                isVideo = parsed.postType == PostType.REEL ||
                    parsed.postType == PostType.TV ||
                    parsed.postType.isYouTube ||
                    parsed.isDirectMedia,
                downloadStatus = if (downloadOffline) DownloadStatus.QUEUED.name else DownloadStatus.NONE.name,
                savedAt = now,
                updatedAt = now
            )
        )
        collectionDao.touch(collectionId, now)
        prefs.setLastUsedCollectionId(collectionId)

        enqueueWork(itemId = itemId, downloadMedia = downloadOffline)
        scheduleBackgroundSync()
        return itemId
    }

    suspend fun startOfflineDownload(
        itemId: Long,
        directUrlOverride: String? = null,
        slideIndex: Int = -1
    ) {
        itemDao.updateDownloadProgress(itemId, DownloadStatus.QUEUED.name, 0, null)
        enqueueWork(
            itemId = itemId,
            downloadMedia = true,
            directUrlOverride = directUrlOverride,
            slideIndex = slideIndex
        )
    }

    suspend fun refreshItemMetadata(itemId: Long) {
        enqueueWork(itemId = itemId, downloadMedia = false)
    }

    fun cancelDownload(itemId: Long) {
        workManager.cancelUniqueWork("download_item_$itemId")
    }

    private suspend fun enqueueWork(
        itemId: Long,
        downloadMedia: Boolean,
        directUrlOverride: String? = null,
        slideIndex: Int = -1
    ) {
        val userPrefs = prefs.current()
        val netType = if (downloadMedia && userPrefs.wifiOnlyDownloads) {
            NetworkType.UNMETERED
        } else {
            NetworkType.CONNECTED
        }
        val input = Data.Builder()
            .putLong(MediaDownloadWorker.KEY_ITEM_ID, itemId)
            .putBoolean(MediaDownloadWorker.KEY_DOWNLOAD_MEDIA, downloadMedia)
            .putInt(MediaDownloadWorker.KEY_SLIDE_INDEX, slideIndex)
            .apply {
                if (!directUrlOverride.isNullOrBlank()) {
                    putString(MediaDownloadWorker.KEY_DIRECT_URL_OVERRIDE, directUrlOverride)
                }
            }
            .build()

        val request = OneTimeWorkRequestBuilder<MediaDownloadWorker>()
            .setInputData(input)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(netType).build())
            .addTag("khs_media")
            .build()

        workManager.enqueueUniqueWork(
            "download_item_$itemId",
            ExistingWorkPolicy.REPLACE,
            request
        )
    }

    suspend fun moveItemToCollection(itemId: Long, targetCollectionId: Long) {
        val now = System.currentTimeMillis()
        itemDao.moveToCollection(itemId, targetCollectionId, now)
        collectionDao.touch(targetCollectionId, now)
        scheduleBackgroundSync()
    }

    suspend fun updateItemTitle(item: SavedItemEntity, newTitle: String) {
        itemDao.update(item.copy(title = newTitle.trim(), updatedAt = System.currentTimeMillis()))
        scheduleBackgroundSync()
    }

    /** Pin or unpin an item to appear at the top of Collections (strict max 3 pinned items). */
    suspend fun togglePinItem(item: SavedItemEntity): Pair<Boolean, String> {
        val now = System.currentTimeMillis()
        return if (item.isPinned) {
            itemDao.setPinned(item.id, null, now)
            scheduleBackgroundSync()
            true to "از بخش پین‌شده‌ها برداشته شد"
        } else {
            if (itemDao.countPinned() >= 3) {
                false to "حداکثر ۳ پست می‌توانید پین کنید؛ ابتدا یکی از موارد پین‌شده را بردارید"
            } else {
                itemDao.setPinned(item.id, now, now)
                scheduleBackgroundSync()
                true to "بالای کالکشن‌ها پین شد"
            }
        }
    }

    // ==================== OPTIONAL CLOUD SYNC ====================

    suspend fun loginAndSync(
        serverUrl: String,
        username: String,
        password: String
    ): AuthResult = withContext(Dispatchers.IO) {
        val res = syncApi.login(serverUrl, username, password)
        if (res.ok) {
            prefs.setAuthSession(res.username, res.token, serverUrl)
            syncWithCloud()
        }
        res
    }

    suspend fun registerAndSync(
        serverUrl: String,
        username: String,
        password: String,
        inviteCode: String = ""
    ): AuthResult = withContext(Dispatchers.IO) {
        val res = syncApi.register(serverUrl, username, password, inviteCode)
        if (res.ok) {
            prefs.setAuthSession(res.username, res.token, serverUrl)
            syncWithCloud()
        }
        res
    }

    suspend fun logoutAccount() = withContext(Dispatchers.IO) {
        val current = prefs.current()
        if (current.isLoggedIn) {
            syncApi.logout(current.syncServerUrl, current.authToken)
        }
        prefs.clearAuthSession()
    }

    suspend fun scheduleBackgroundSync() {
        val current = prefs.current()
        if (!current.isLoggedIn) return
        val req = OneTimeWorkRequestBuilder<SyncWorker>()
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .addTag("khs_sync")
            .build()
        workManager.enqueueUniqueWork("khs_cloud_sync", ExistingWorkPolicy.REPLACE, req)
    }

    /**
     * Two-way delta sync with save.aminkhs.com (or configured server).
     * Local offline video files remain strictly on-device; only metadata & links sync.
     */
    suspend fun syncWithCloud(): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        val current = prefs.current()
        if (!current.isLoggedIn) return@withContext false to "وارد حساب کاربری نشده‌اید"

        val localCols = collectionDao.getAllIncludingDeleted()
        val colSyncById = localCols.associate { it.id to it.syncId }
        val localItems = itemDao.getAllIncludingDeleted()

        val outgoingCols = localCols.map { c ->
            RemoteCollectionDto(
                syncId = c.syncId,
                name = c.name,
                colorKey = c.colorKey,
                isDefault = c.isDefault,
                createdAt = c.createdAt,
                updatedAt = c.updatedAt,
                deletedAt = c.deletedAt
            )
        }
        val outgoingItems = localItems.map { i ->
            RemoteItemDto(
                syncId = i.syncId,
                collectionSyncId = i.collectionId?.let { colSyncById[it] },
                originalUrl = i.originalUrl,
                canonicalUrl = i.canonicalUrl,
                shortcode = i.shortcode,
                postType = i.postType,
                title = i.title,
                caption = i.caption,
                authorUsername = i.authorUsername,
                remoteThumbnailUrl = i.remoteThumbnailUrl,
                isVideo = i.isVideo,
                savedAt = i.savedAt,
                updatedAt = i.updatedAt,
                deletedAt = i.deletedAt,
                pinnedAt = i.pinnedAt
            )
        }

        val resp = syncApi.sync(
            serverUrl = current.syncServerUrl,
            token = current.authToken,
            lastSyncAt = current.lastSyncAt,
            collections = outgoingCols,
            items = outgoingItems
        )

        if (!resp.ok) {
            if (resp.unauthorized) {
                prefs.clearAuthSession()
            } else {
                prefs.setSyncResult(current.lastSyncAt, resp.error ?: "خطا در همگام‌سازی")
            }
            return@withContext false to (resp.error ?: "خطا در همگام‌سازی")
        }

        // Apply remote collections
        for (rc in resp.collections) {
            val local = collectionDao.findBySyncId(rc.syncId)
            if (local == null) {
                if (rc.deletedAt == null) {
                    // Avoid duplicate default collection if we already have one locally
                    val existingDefault = if (rc.isDefault) collectionDao.getDefaultCollection() else null
                    if (existingDefault != null && existingDefault.name == rc.name) {
                        collectionDao.update(
                            existingDefault.copy(
                                syncId = rc.syncId,
                                colorKey = rc.colorKey,
                                updatedAt = maxOf(existingDefault.updatedAt, rc.updatedAt)
                            )
                        )
                    } else {
                        collectionDao.insert(
                            CollectionEntity(
                                name = rc.name,
                                colorKey = rc.colorKey,
                                isDefault = rc.isDefault && collectionDao.getDefaultCollection() == null,
                                createdAt = rc.createdAt,
                                updatedAt = rc.updatedAt,
                                syncId = rc.syncId,
                                deletedAt = null
                            )
                        )
                    }
                }
            } else if (rc.updatedAt >= local.updatedAt) {
                collectionDao.update(
                    local.copy(
                        name = rc.name,
                        colorKey = rc.colorKey,
                        updatedAt = rc.updatedAt,
                        deletedAt = rc.deletedAt
                    )
                )
            }
        }

        val defaultCol = ensureDefaultCollection()
        val refreshedCols = collectionDao.getAllIncludingDeleted()
        val colIdBySync = refreshedCols.associate { it.syncId to it.id }

        // Apply remote items (preserving any local offline downloaded video files!)
        for (ri in resp.items) {
            val targetColId = ri.collectionSyncId?.let { colIdBySync[it] } ?: defaultCol.id
            val local = itemDao.findBySyncId(ri.syncId)
            if (local == null) {
                if (ri.deletedAt == null) {
                    val insertedId = itemDao.insert(
                        SavedItemEntity(
                            collectionId = targetColId,
                            originalUrl = ri.originalUrl,
                            canonicalUrl = ri.canonicalUrl,
                            shortcode = ri.shortcode,
                            postType = ri.postType,
                            title = ri.title,
                            caption = ri.caption,
                            authorUsername = ri.authorUsername,
                            remoteThumbnailUrl = ri.remoteThumbnailUrl,
                            isVideo = ri.isVideo,
                            downloadStatus = DownloadStatus.NONE.name,
                            savedAt = ri.savedAt,
                            syncId = ri.syncId,
                            updatedAt = ri.updatedAt,
                            deletedAt = null,
                            pinnedAt = ri.pinnedAt
                        )
                    )
                    // Light metadata/thumbnail cache for links added from laptop/web
                    if (ri.remoteThumbnailUrl.isNullOrBlank() && ri.title.isBlank()) {
                        enqueueWork(itemId = insertedId, downloadMedia = false)
                    }
                }
            } else if (ri.updatedAt >= local.updatedAt) {
                if (ri.deletedAt != null) {
                    local.localMediaPath?.let { File(it).delete() }
                    local.localThumbnailPath?.let { File(it).delete() }
                }
                itemDao.update(
                    local.copy(
                        collectionId = targetColId,
                        originalUrl = ri.originalUrl,
                        canonicalUrl = ri.canonicalUrl,
                        shortcode = ri.shortcode ?: local.shortcode,
                        postType = ri.postType,
                        title = ri.title.ifBlank { local.title },
                        caption = ri.caption.ifBlank { local.caption },
                        authorUsername = ri.authorUsername.ifBlank { local.authorUsername },
                        remoteThumbnailUrl = ri.remoteThumbnailUrl ?: local.remoteThumbnailUrl,
                        isVideo = ri.isVideo,
                        updatedAt = ri.updatedAt,
                        deletedAt = ri.deletedAt,
                        pinnedAt = if (ri.deletedAt != null) null else ri.pinnedAt,
                        localMediaPath = if (ri.deletedAt != null) null else local.localMediaPath,
                        downloadStatus = if (ri.deletedAt != null) DownloadStatus.NONE.name else local.downloadStatus
                    )
                )
            }
        }

        prefs.setSyncResult(resp.serverTime, "همگام‌سازی موفق")
        true to "همگام‌سازی با موفقیت انجام شد"
    }

    // ==================== LOCAL MEDIA & BACKUP ====================

    /** Attach a local video/image file from the user's device storage as offline media for an item. */
    suspend fun attachLocalMedia(itemId: Long, sourceUri: Uri): Boolean = withContext(Dispatchers.IO) {
        runCatching {
            val mime = context.contentResolver.getType(sourceUri).orEmpty().lowercase()
            val isVideo = !mime.startsWith("image/")
            val ext = if (isVideo) "mp4" else "jpg"
            val dir = File(context.filesDir, "offline_media").apply { mkdirs() }
            val dest = File(dir, "local_${itemId}_${System.currentTimeMillis()}.$ext")
            context.contentResolver.openInputStream(sourceUri)?.use { input ->
                FileOutputStream(dest).use { output -> input.copyTo(output) }
            } ?: return@withContext false

            val thumbPath = if (isVideo) {
                runCatching {
                    val retriever = MediaMetadataRetriever()
                    try {
                        retriever.setDataSource(dest.absolutePath)
                        val bmp = retriever.getFrameAtTime(300_000L) ?: retriever.frameAtTime
                        if (bmp != null) {
                            val tDir = File(context.filesDir, "thumbnails").apply { mkdirs() }
                            val tFile = File(tDir, "thumb_$itemId.jpg")
                            FileOutputStream(tFile).use { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it) }
                            bmp.recycle()
                            tFile.absolutePath
                        } else null
                    } finally {
                        retriever.release()
                    }
                }.getOrNull()
            } else {
                dest.absolutePath
            }

            itemDao.markDownloadCompleted(
                itemId = itemId,
                mediaPath = dest.absolutePath,
                thumbPath = thumbPath,
                sizeBytes = dest.length(),
                isVideo = isVideo
            )
            true
        }.getOrDefault(false)
    }

    /** Export a single offline slide to the Android public Gallery. */
    suspend fun exportSlideToGallery(item: SavedItemEntity, slide: MediaSlide): Boolean = withContext(Dispatchers.IO) {
        val path = slide.localPath ?: return@withContext false
        exportFileToGallery(
            file = File(path),
            isVideo = slide.isVideo,
            displayNameBase = "KhsSave_${item.shortcode ?: item.id}_s${slide.index + 1}"
        )
    }

    /** Export all downloaded slides (or single file) of a saved item to the Android public Gallery. */
    suspend fun exportAllDownloadedToGallery(item: SavedItemEntity): Int = withContext(Dispatchers.IO) {
        val downloadedSlides = item.slides.filter { it.isDownloaded }
        if (downloadedSlides.isNotEmpty()) {
            var count = 0
            downloadedSlides.forEach { s ->
                if (exportSlideToGallery(item, s)) count++
            }
            return@withContext count
        }
        if (exportToGallery(item)) 1 else 0
    }

    /** Export an offline saved video/photo to the Android public Gallery (Movies/KhsSave or Pictures/KhsSave). */
    suspend fun exportToGallery(item: SavedItemEntity): Boolean = withContext(Dispatchers.IO) {
        val path = item.localMediaPath ?: return@withContext false
        exportFileToGallery(
            file = File(path),
            isVideo = item.isVideo,
            displayNameBase = "KhsSave_${item.shortcode ?: item.id}"
        )
    }

    private fun exportFileToGallery(file: File, isVideo: Boolean, displayNameBase: String): Boolean {
        if (!file.exists()) return false
        return runCatching {
            val mime = if (isVideo) "video/mp4" else "image/jpeg"
            val ext = if (isVideo) "mp4" else "jpg"
            val displayName = "$displayNameBase.$ext"
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val root = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "$root/KhsSave")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
            }
            val collection = if (isVideo) {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            }
            val uri = context.contentResolver.insert(collection, values) ?: return false
            context.contentResolver.openOutputStream(uri)?.use { out ->
                FileInputStream(file).use { input -> input.copyTo(out) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                context.contentResolver.update(uri, values, null, null)
            }
            true
        }.getOrDefault(false)
    }

    /** Delete only the downloaded offline file(s) while keeping the saved bookmark & remote slides metadata. */
    suspend fun deleteOfflineMediaOnly(item: SavedItemEntity) = withContext(Dispatchers.IO) {
        cancelDownload(item.id)
        item.localMediaPath?.let { File(it).delete() }
        val slides = item.slides
        if (slides.isNotEmpty()) {
            slides.forEach { s -> s.localPath?.let { File(it).delete() } }
            val cleared = slides.map { it.copy(localPath = null, fileSizeBytes = 0L) }
            itemDao.updateSlidesJson(item.id, MediaSlide.toJson(cleared))
        }
        itemDao.clearOfflineFile(item.id)
    }

    /** Delete both the bookmark (soft-deleted for cloud sync) and any offline files/thumbnails associated with it. */
    suspend fun deleteItemCompletely(item: SavedItemEntity) = withContext(Dispatchers.IO) {
        cancelDownload(item.id)
        item.localMediaPath?.let { File(it).delete() }
        item.localThumbnailPath?.let { File(it).delete() }
        item.slides.forEach { s -> s.localPath?.let { File(it).delete() } }
        itemDao.softDeleteById(item.id, System.currentTimeMillis())
        scheduleBackgroundSync()
    }

    /** Delete all offline media files to free storage, keeping bookmarks intact. */
    suspend fun clearAllOfflineFiles() = withContext(Dispatchers.IO) {
        workManager.cancelAllWorkByTag("khs_media")
        val items = itemDao.getAll()
        items.forEach { item ->
            item.localMediaPath?.let { File(it).delete() }
            val slides = item.slides
            if (slides.isNotEmpty()) {
                slides.forEach { s -> s.localPath?.let { File(it).delete() } }
                val cleared = slides.map { it.copy(localPath = null, fileSizeBytes = 0L) }
                itemDao.updateSlidesJson(item.id, MediaSlide.toJson(cleared))
            }
            if (item.downloadStatus != DownloadStatus.NONE.name) {
                itemDao.clearOfflineFile(item.id)
            }
        }
        File(context.filesDir, "offline_media").listFiles()?.forEach { it.delete() }
    }

    suspend fun calculateOfflineStorageBytes(): Long = withContext(Dispatchers.IO) {
        val mediaDir = File(context.filesDir, "offline_media")
        val thumbDir = File(context.filesDir, "thumbnails")
        val mediaSize = mediaDir.listFiles()?.sumOf { it.length() } ?: 0L
        val thumbSize = thumbDir.listFiles()?.sumOf { it.length() } ?: 0L
        mediaSize + thumbSize
    }

    /** Export collections and saved links as a portable JSON backup string. */
    suspend fun exportBackupJson(): String = withContext(Dispatchers.IO) {
        val cols = collectionDao.getAll()
        val items = itemDao.getAll()
        val root = JSONObject().apply {
            put("app", "KhsSave")
            put("version", 2)
            put("exportedAt", System.currentTimeMillis())
            put("collections", JSONArray().apply {
                cols.forEach { c ->
                    put(JSONObject().apply {
                        put("id", c.id)
                        put("syncId", c.syncId)
                        put("name", c.name)
                        put("colorKey", c.colorKey)
                        put("isDefault", c.isDefault)
                    })
                }
            })
            put("items", JSONArray().apply {
                items.forEach { i ->
                    put(JSONObject().apply {
                        put("syncId", i.syncId)
                        put("collectionId", i.collectionId ?: JSONObject.NULL)
                        put("originalUrl", i.originalUrl)
                        put("canonicalUrl", i.canonicalUrl)
                        put("shortcode", i.shortcode ?: JSONObject.NULL)
                        put("postType", i.postType)
                        put("title", i.title)
                        put("caption", i.caption)
                        put("authorUsername", i.authorUsername)
                        put("savedAt", i.savedAt)
                    })
                }
            })
        }
        root.toString(2)
    }

    /**
     * Import collections and bookmarks from either:
     * - Native KhsSave JSON backup
     * - Muse Instagram HTML export (`var COLLECTIONS = [...]`)
     * - Official Meta/Instagram saved collections JSON/HTML
     * Returns (importedCollectionsCount, importedItemsCount).
     */
    suspend fun importCollectionsFromFile(rawContent: String): Pair<Int, Int> = withContext(Dispatchers.IO) {
        if (InstagramExportImporter.isNativeKhsBackup(rawContent)) {
            val itemsCount = importBackupJson(rawContent)
            return@withContext 0 to itemsCount
        }

        val parsed = InstagramExportImporter.parseExport(rawContent)
        if (parsed.collections.isEmpty() && parsed.totalItems == 0) {
            throw IllegalArgumentException("فایل خروجی معتبر نبود یا کالکشنی در آن یافت نشد")
        }

        val defaultCol = ensureDefaultCollection()
        val existingItems = itemDao.getAll()
        val existingKeys = existingItems.mapTo(mutableSetOf()) { "${it.collectionId}|${it.canonicalUrl}" }

        var colsCreated = 0
        var itemsImported = 0
        val now = System.currentTimeMillis()

        for (col in parsed.collections) {
            val targetColId = if (col.isDefaultBucket) {
                defaultCol.id
            } else {
                val existing = collectionDao.findByName(col.name)
                if (existing != null) {
                    existing.id
                } else {
                    colsCreated++
                    createCollection(col.name, col.colorKey)
                }
            }

            for (item in col.items) {
                val dedupKey = "$targetColId|${item.canonicalUrl}"
                if (!existingKeys.add(dedupKey)) continue
                itemDao.insert(
                    SavedItemEntity(
                        collectionId = targetColId,
                        originalUrl = item.originalUrl,
                        canonicalUrl = item.canonicalUrl,
                        shortcode = item.shortcode,
                        postType = item.postType.name,
                        title = item.title,
                        caption = item.caption,
                        authorUsername = item.authorUsername,
                        isVideo = item.isVideo,
                        downloadStatus = DownloadStatus.NONE.name,
                        savedAt = item.savedAt,
                        updatedAt = now
                    )
                )
                itemsImported++
            }
            collectionDao.touch(targetColId, now)
        }

        scheduleBackgroundSync()
        colsCreated to itemsImported
    }

    /** Import collections and bookmarks from a previously exported JSON backup. */
    suspend fun importBackupJson(rawJson: String): Int = withContext(Dispatchers.IO) {
        val root = JSONObject(rawJson)
        val colMap = mutableMapOf<Long, Long>()
        val colsArr = root.optJSONArray("collections") ?: JSONArray()
        for (i in 0 until colsArr.length()) {
            val c = colsArr.getJSONObject(i)
            val oldId = c.optLong("id")
            val name = c.optString("name").trim()
            if (name.isEmpty()) continue
            val newId = createCollection(name, c.optString("colorKey", "mint"))
            colMap[oldId] = newId
        }
        val defaultCol = ensureDefaultCollection()
        val itemsArr = root.optJSONArray("items") ?: JSONArray()
        var imported = 0
        for (i in 0 until itemsArr.length()) {
            val obj = itemsArr.getJSONObject(i)
            val url = obj.optString("canonicalUrl").ifBlank { obj.optString("originalUrl") }
            if (url.isBlank()) continue
            val oldColId = if (obj.isNull("collectionId")) -1L else obj.optLong("collectionId", -1L)
            val targetColId = colMap[oldColId] ?: defaultCol.id
            val now = System.currentTimeMillis()
            itemDao.insert(
                SavedItemEntity(
                    collectionId = targetColId,
                    originalUrl = obj.optString("originalUrl", url),
                    canonicalUrl = url,
                    shortcode = if (obj.isNull("shortcode")) null else obj.optString("shortcode"),
                    postType = obj.optString("postType", PostType.REEL.name),
                    title = obj.optString("title", ""),
                    caption = obj.optString("caption", ""),
                    authorUsername = obj.optString("authorUsername", ""),
                    savedAt = obj.optLong("savedAt", now),
                    updatedAt = now
                )
            )
            imported++
        }
        scheduleBackgroundSync()
        imported
    }
}
