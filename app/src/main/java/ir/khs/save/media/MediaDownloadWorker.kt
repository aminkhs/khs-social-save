package ir.khs.save.media

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import ir.khs.save.data.DownloadStatus
import ir.khs.save.data.KhsDatabase
import ir.khs.save.data.MediaSlide
import ir.khs.save.data.PreferencesStore
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream

/**
 * WorkManager worker that:
 * - Always resolves post/video/carousel metadata, extracts all slides (Instagram & X carousels),
 *   and caches the cover thumbnail locally with proper CDN headers.
 * - When KEY_DOWNLOAD_MEDIA=true:
 *   - If KEY_SLIDE_INDEX >= 0, downloads ONLY that specific slide and updates mediaSlidesJson.
 *   - If KEY_SLIDE_INDEX == -1 and the post has multiple slides, downloads all slides sequentially
 *     (skipping already downloaded slides) and updates mediaSlidesJson after every slide.
 *   - Otherwise downloads the single video/image (with lossless MediaMuxer for YouTube HD/FHD).
 */
class MediaDownloadWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    companion object {
        const val KEY_ITEM_ID = "item_id"
        const val KEY_DOWNLOAD_MEDIA = "download_media"
        const val KEY_DIRECT_URL_OVERRIDE = "direct_url_override"
        const val KEY_SLIDE_INDEX = "slide_index"
        private const val DEFAULT_DESKTOP_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    }

    override suspend fun doWork(): Result {
        val itemId = inputData.getLong(KEY_ITEM_ID, -1L)
        if (itemId <= 0L) return Result.failure()
        val downloadMedia = inputData.getBoolean(KEY_DOWNLOAD_MEDIA, true)
        val directOverride = inputData.getString(KEY_DIRECT_URL_OVERRIDE)?.takeIf { it.isNotBlank() }
        val slideIndex = inputData.getInt(KEY_SLIDE_INDEX, -1)

        val db = KhsDatabase.getInstance(applicationContext)
        val dao = db.savedItemDao()
        val prefs = PreferencesStore(applicationContext).current()
        val item = dao.getById(itemId) ?: return Result.failure()

        val client = InstagramMediaExtractor.defaultClient()
        val extractor = InstagramMediaExtractor(client)

        if (downloadMedia) {
            dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, 5, null)
        }

        val existingSlides = item.slides
        val canReuseSingleSlide = downloadMedia &&
            slideIndex >= 0 &&
            slideIndex < existingSlides.size &&
            existingSlides[slideIndex].remoteUrl.startsWith("http")

        // Step 1: Extract metadata & media URLs (always refresh unless downloading an already-known single slide)
        val extracted = if (directOverride != null) {
            val isVid = InstagramUrlParser.isDirectVideoUrl(directOverride) || !directOverride.endsWith(".jpg", true)
            ExtractedMedia(
                mediaUrl = directOverride,
                thumbnailUrl = item.remoteThumbnailUrl ?: if (!isVid) directOverride else null,
                title = item.title,
                caption = item.caption,
                authorUsername = item.authorUsername,
                isVideo = isVid,
                slides = listOf(ExtractedSlide(directOverride, if (!isVid) directOverride else item.remoteThumbnailUrl, isVid))
            )
        } else if (canReuseSingleSlide) {
            val s = existingSlides[slideIndex]
            ExtractedMedia(
                mediaUrl = s.remoteUrl,
                thumbnailUrl = item.remoteThumbnailUrl ?: s.thumbnailUrl,
                title = item.title,
                caption = item.caption,
                authorUsername = item.authorUsername,
                isVideo = item.isVideo,
                slides = existingSlides.map { ExtractedSlide(it.remoteUrl, it.thumbnailUrl, it.isVideo) }
            )
        } else {
            extractor.extract(
                url = item.canonicalUrl,
                shortcodeHint = item.shortcode,
                customResolverUrl = prefs.customResolverUrl,
                instagramCookie = prefs.instagramCookie,
                youtubeMaxHeight = prefs.youtubeQuality.height
            )
        }

        // Merge newly extracted slides with any already-downloaded local slide files
        val mergedSlides = mergeSlides(existingSlides, extracted)
        val mergedSlidesJson = MediaSlide.toJson(mergedSlides)

        val bestThumbRemote = extracted.thumbnailUrl
            ?: mergedSlides.firstOrNull()?.thumbnailUrl
            ?: mergedSlides.firstOrNull { !it.isVideo }?.remoteUrl
            ?: item.remoteThumbnailUrl

        val defaultReferer = extracted.downloadReferer ?: when {
            item.typeEnum.isYouTube -> "https://www.youtube.com/"
            item.typeEnum.isTwitter -> "https://x.com/"
            else -> "https://www.instagram.com/"
        }

        // Step 2: Cache thumbnail locally with proper CDN headers
        val localThumb = bestThumbRemote?.let { thumbUrl ->
            downloadSmallThumbnail(client, thumbUrl, itemId, prefs.instagramCookie, defaultReferer)
        } ?: item.localThumbnailPath

        dao.updateMetadata(
            itemId = itemId,
            title = extracted.title,
            caption = extracted.caption,
            author = extracted.authorUsername,
            remoteThumb = bestThumbRemote,
            remoteMedia = extracted.mediaUrl ?: mergedSlides.firstOrNull()?.remoteUrl,
            localThumb = localThumb,
            isVideo = extracted.isVideo,
            slidesJson = mergedSlidesJson
        )
        (applicationContext as? ir.khs.save.KhsSaveApplication)?.repository?.scheduleBackgroundSync()

        if (!downloadMedia) {
            return Result.success()
        }

        val offlineDir = File(applicationContext.filesDir, "offline_media").apply { mkdirs() }
        val prefix = when {
            item.typeEnum.isYouTube -> "yt"
            item.typeEnum.isTwitter -> "x"
            else -> "ig"
        }
        val safeCode = (extracted.resolvedShortcode ?: item.shortcode ?: "media")
            .replace(Regex("[^A-Za-z0-9_-]"), "")
            .take(24)
        val downloadUa = extracted.downloadUserAgent ?: DEFAULT_DESKTOP_UA

        // Step 3A: Single slide download OR multi-slide carousel download
        val isMultiSlideJob = mergedSlides.size > 1 || (slideIndex >= 0 && slideIndex < mergedSlides.size)
        if (isMultiSlideJob && directOverride == null && extracted.audioUrl.isNullOrBlank()) {
            return runCatching {
                val workingSlides = mergedSlides.toMutableList()
                val indicesToDownload = if (slideIndex >= 0 && slideIndex < workingSlides.size) {
                    listOf(slideIndex)
                } else {
                    workingSlides.indices.toList()
                }
                val totalToProcess = indicesToDownload.size.coerceAtLeast(1)
                var anyDownloadedOrExisting = false
                var lastError: String? = null

                indicesToDownload.forEachIndexed { stepIdx, idx ->
                    val slide = workingSlides[idx]
                    val startPct = 5 + (stepIdx * 90) / totalToProcess
                    val endPct = 5 + ((stepIdx + 1) * 90) / totalToProcess

                    if (slide.isDownloaded) {
                        anyDownloadedOrExisting = true
                        dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, endPct, null)
                        return@forEachIndexed
                    }

                    if (slide.remoteUrl.isBlank()) return@forEachIndexed

                    val ext = if (slide.isVideo) "mp4" else "jpg"
                    val targetFile = File(offlineDir, "${prefix}_${safeCode}_${itemId}_s$idx.$ext")
                    val tempFile = File(offlineDir, "${prefix}_${safeCode}_${itemId}_s$idx.$ext.part")

                    val slideResult = runCatching {
                        val contentType = streamToFile(
                            client = client,
                            url = slide.remoteUrl,
                            destFile = tempFile,
                            userAgent = downloadUa,
                            referer = defaultReferer,
                            cookie = prefs.instagramCookie,
                            progressStart = startPct,
                            progressEnd = endPct
                        ) { pct ->
                            dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, pct, null)
                        }
                        val actualVid = when {
                            contentType.startsWith("video/") -> true
                            contentType.startsWith("image/") -> false
                            else -> slide.isVideo
                        }
                        val finalFile = if (actualVid != slide.isVideo) {
                            File(offlineDir, "${prefix}_${safeCode}_${itemId}_s$idx.${if (actualVid) "mp4" else "jpg"}")
                        } else targetFile
                        moveIntoPlace(tempFile, finalFile)
                        workingSlides[idx] = slide.copy(
                            isVideo = actualVid,
                            localPath = finalFile.absolutePath,
                            fileSizeBytes = finalFile.length()
                        )
                        anyDownloadedOrExisting = true
                    }.onFailure { err ->
                        tempFile.delete()
                        lastError = err.message
                    }

                    // Persist progress after every slide so UI updates live!
                    if (slideResult.isSuccess) {
                        dao.updateSlidesJson(itemId, MediaSlide.toJson(workingSlides))
                    }
                }

                if (!anyDownloadedOrExisting) {
                    throw IllegalStateException(lastError ?: "دانلود اسلایدها ناموفق بود")
                }

                val firstDownloaded = workingSlides.firstOrNull { it.isDownloaded }
                    ?: throw IllegalStateException("هیچ فایلی ذخیره نشد")
                val totalBytes = workingSlides.filter { it.isDownloaded }.sumOf {
                    it.localPath?.let { p -> File(p).length() } ?: it.fileSizeBytes
                }
                val finalThumb = localThumb ?: if (firstDownloaded.isVideo) {
                    firstDownloaded.localPath?.let { extractVideoFrameThumbnail(File(it), itemId) }
                } else {
                    firstDownloaded.localPath
                }

                dao.markDownloadCompleted(
                    itemId = itemId,
                    mediaPath = firstDownloaded.localPath!!,
                    thumbPath = finalThumb,
                    sizeBytes = totalBytes,
                    isVideo = firstDownloaded.isVideo,
                    slidesJson = MediaSlide.toJson(workingSlides)
                )
                Result.success()
            }.getOrElse { err ->
                // Preserve COMPLETED status if some other slides were already downloaded!
                val refreshed = dao.getById(itemId)
                val prevDownloaded = refreshed?.slides?.firstOrNull { it.isDownloaded }
                if (prevDownloaded != null && prevDownloaded.localPath != null) {
                    val prevBytes = refreshed.slides.filter { it.isDownloaded }.sumOf { File(it.localPath!!).length() }
                    dao.markDownloadCompleted(
                        itemId = itemId,
                        mediaPath = prevDownloaded.localPath,
                        thumbPath = localThumb,
                        sizeBytes = prevBytes,
                        isVideo = prevDownloaded.isVideo,
                        slidesJson = refreshed.mediaSlidesJson
                    )
                } else {
                    dao.updateDownloadProgress(
                        itemId = itemId,
                        status = DownloadStatus.FAILED.name,
                        progress = 0,
                        error = err.message ?: "خطا در دانلود اسلاید"
                    )
                }
                Result.success()
            }
        }

        // Step 3B: Single media item download (Instagram single video/photo, YouTube HD/FHD mux, X single video/photo)
        val mediaUrl = extracted.mediaUrl ?: item.remoteMediaUrl
        if (mediaUrl.isNullOrBlank()) {
            dao.updateDownloadProgress(
                itemId = itemId,
                status = DownloadStatus.FAILED.name,
                progress = 0,
                error = extracted.failureHint ?: "لینک دانلود مستقیم یافت نشد."
            )
            return Result.success()
        }

        val ext = if (extracted.isVideo) "mp4" else "jpg"
        val targetFile = File(offlineDir, "${prefix}_${safeCode}_$itemId.$ext")

        return runCatching {
            val actualIsVideo: Boolean

            if (!extracted.audioUrl.isNullOrBlank() && extracted.isVideo) {
                // YouTube HD/FHD adaptive video + audio -> lossless native Android MediaMuxer
                val vidTemp = File(offlineDir, "${prefix}_${safeCode}_$itemId.vid.part")
                val audTemp = File(offlineDir, "${prefix}_${safeCode}_$itemId.aud.part")
                val muxedOk = runCatching {
                    streamToFile(
                        client = client,
                        url = mediaUrl,
                        destFile = vidTemp,
                        userAgent = downloadUa,
                        referer = defaultReferer,
                        cookie = prefs.instagramCookie,
                        progressStart = 5,
                        progressEnd = 65
                    ) { pct ->
                        dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, pct, null)
                    }
                    streamToFile(
                        client = client,
                        url = extracted.audioUrl,
                        destFile = audTemp,
                        userAgent = downloadUa,
                        referer = defaultReferer,
                        cookie = prefs.instagramCookie,
                        progressStart = 65,
                        progressEnd = 90
                    ) { pct ->
                        dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, pct, null)
                    }
                    dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, 93, null)
                    Mp4Muxer.mux(vidTemp, audTemp, targetFile)
                    targetFile.exists() && targetFile.length() > 0L
                }.getOrDefault(false).also {
                    vidTemp.delete()
                    audTemp.delete()
                }

                if (muxedOk) {
                    actualIsVideo = true
                } else if (!extracted.fallbackProgressiveUrl.isNullOrBlank()) {
                    val tempFile = File(offlineDir, "${prefix}_${safeCode}_$itemId.$ext.part")
                    try {
                        streamToFile(
                            client = client,
                            url = extracted.fallbackProgressiveUrl,
                            destFile = tempFile,
                            userAgent = downloadUa,
                            referer = defaultReferer,
                            cookie = prefs.instagramCookie,
                            progressStart = 15,
                            progressEnd = 95
                        ) { pct ->
                            dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, pct, null)
                        }
                        moveIntoPlace(tempFile, targetFile)
                    } finally {
                        tempFile.delete()
                    }
                    actualIsVideo = true
                } else {
                    throw IllegalStateException("خطا در ترکیب صدا و تصویر ویدیو")
                }
            } else {
                val tempFile = File(offlineDir, "${prefix}_${safeCode}_$itemId.$ext.part")
                try {
                    val contentType = streamToFile(
                        client = client,
                        url = mediaUrl,
                        destFile = tempFile,
                        userAgent = downloadUa,
                        referer = defaultReferer,
                        cookie = prefs.instagramCookie,
                        progressStart = 5,
                        progressEnd = 95
                    ) { pct ->
                        dao.updateDownloadProgress(itemId, DownloadStatus.DOWNLOADING.name, pct, null)
                    }
                    actualIsVideo = when {
                        contentType.startsWith("video/") -> true
                        contentType.startsWith("image/") -> false
                        else -> extracted.isVideo
                    }
                    moveIntoPlace(tempFile, targetFile)
                } finally {
                    tempFile.delete()
                }
            }

            val finalTarget = if (actualIsVideo != extracted.isVideo) {
                val fixed = File(offlineDir, "${prefix}_${safeCode}_$itemId.${if (actualIsVideo) "mp4" else "jpg"}")
                moveIntoPlace(targetFile, fixed)
                fixed
            } else targetFile

            val finalThumb = localThumb ?: if (actualIsVideo) {
                extractVideoFrameThumbnail(finalTarget, itemId)
            } else {
                finalTarget.absolutePath
            }

            val updatedSingleSlides = if (mergedSlides.isNotEmpty()) {
                mergedSlides.mapIndexed { idx, s ->
                    if (idx == 0) s.copy(
                        isVideo = actualIsVideo,
                        localPath = finalTarget.absolutePath,
                        fileSizeBytes = finalTarget.length()
                    ) else s
                }
            } else {
                listOf(
                    MediaSlide(
                        index = 0,
                        remoteUrl = mediaUrl,
                        thumbnailUrl = bestThumbRemote,
                        isVideo = actualIsVideo,
                        localPath = finalTarget.absolutePath,
                        fileSizeBytes = finalTarget.length()
                    )
                )
            }

            dao.markDownloadCompleted(
                itemId = itemId,
                mediaPath = finalTarget.absolutePath,
                thumbPath = finalThumb,
                sizeBytes = finalTarget.length(),
                isVideo = actualIsVideo,
                slidesJson = MediaSlide.toJson(updatedSingleSlides)
            )
            Result.success()
        }.getOrElse { err ->
            dao.updateDownloadProgress(
                itemId = itemId,
                status = DownloadStatus.FAILED.name,
                progress = 0,
                error = err.message ?: "خطا در دانلود فایل"
            )
            Result.success()
        }
    }

    private fun mergeSlides(existing: List<MediaSlide>, extracted: ExtractedMedia): List<MediaSlide> {
        val freshList = if (extracted.slides.isNotEmpty()) {
            extracted.slides
        } else if (!extracted.mediaUrl.isNullOrBlank()) {
            listOf(ExtractedSlide(extracted.mediaUrl, extracted.thumbnailUrl, extracted.isVideo))
        } else {
            return existing
        }

        return freshList.mapIndexed { idx, fresh ->
            val prev = existing.getOrNull(idx)
            val keepLocal = prev?.localPath?.takeIf { File(it).exists() }
            MediaSlide(
                index = idx,
                remoteUrl = fresh.mediaUrl,
                thumbnailUrl = fresh.thumbnailUrl ?: prev?.thumbnailUrl,
                isVideo = fresh.isVideo,
                localPath = keepLocal,
                fileSizeBytes = if (keepLocal != null) File(keepLocal).length() else 0L
            )
        }
    }

    private suspend fun streamToFile(
        client: OkHttpClient,
        url: String,
        destFile: File,
        userAgent: String,
        referer: String,
        cookie: String,
        progressStart: Int,
        progressEnd: Int,
        onProgress: suspend (Int) -> Unit
    ): String {
        val reqBuilder = Request.Builder()
            .url(url)
            .header("User-Agent", userAgent)
            .header("Accept", "*/*")
            .header("Referer", referer)
        if (cookie.isNotBlank() && url.contains("instagram.com")) {
            reqBuilder.header("Cookie", cookie)
        }

        client.newCall(reqBuilder.build()).execute().use { response ->
            if (!response.isSuccessful) {
                throw IllegalStateException("خطای سرور هنگام دانلود (کد ${response.code})")
            }
            val body = response.body ?: throw IllegalStateException("پاسخ سرور خالی بود")
            val totalBytes = body.contentLength()
            val contentType = response.header("Content-Type").orEmpty().lowercase()
            if (contentType.contains("text/html")) {
                throw IllegalStateException("سرور به جای فایل رسانه صفحه وب برگرداند")
            }

            val span = (progressEnd - progressStart).coerceAtLeast(1)
            var downloaded = 0L
            var lastReported = progressStart

            body.byteStream().use { input ->
                FileOutputStream(destFile).use { output ->
                    val buffer = ByteArray(32 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read == -1) break
                        output.write(buffer, 0, read)
                        downloaded += read
                        val pct = if (totalBytes > 0L) {
                            (progressStart + ((downloaded * span) / totalBytes).toInt())
                                .coerceIn(progressStart, progressEnd)
                        } else {
                            (progressStart + (downloaded / (256 * 1024)).toInt())
                                .coerceIn(progressStart, progressEnd - 2)
                        }
                        if (pct - lastReported >= 4) {
                            lastReported = pct
                            onProgress(pct)
                        }
                    }
                    output.flush()
                }
            }

            if (downloaded <= 0L) {
                destFile.delete()
                throw IllegalStateException("فایل دانلود شده خالی است")
            }
            return contentType
        }
    }

    private fun moveIntoPlace(tempFile: File, targetFile: File) {
        if (targetFile.exists()) targetFile.delete()
        if (!tempFile.renameTo(targetFile)) {
            tempFile.copyTo(targetFile, overwrite = true)
            tempFile.delete()
        }
    }

    private fun downloadSmallThumbnail(
        client: OkHttpClient,
        url: String,
        itemId: Long,
        cookie: String,
        referer: String
    ): String? = runCatching {
        val dir = File(applicationContext.filesDir, "thumbnails").apply { mkdirs() }
        val file = File(dir, "thumb_$itemId.jpg")
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", DEFAULT_DESKTOP_UA)
            .header("Accept", "image/avif,image/webp,image/apng,image/*,*/*;q=0.8")
            .header("Referer", referer)
            .apply { if (cookie.isNotBlank() && url.contains("instagram.com")) header("Cookie", cookie) }
            .build()
        client.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) return@use null
            val bytes = resp.body?.bytes() ?: return@use null
            if (bytes.isEmpty()) return@use null
            file.writeBytes(bytes)
            file.absolutePath
        }
    }.getOrNull()

    private fun extractVideoFrameThumbnail(videoFile: File, itemId: Long): String? = runCatching {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(videoFile.absolutePath)
            val bitmap = retriever.getFrameAtTime(500_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: retriever.frameAtTime
                ?: return@runCatching null
            val dir = File(applicationContext.filesDir, "thumbnails").apply { mkdirs() }
            val thumbFile = File(dir, "thumb_$itemId.jpg")
            FileOutputStream(thumbFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
            }
            bitmap.recycle()
            thumbFile.absolutePath
        } finally {
            retriever.release()
        }
    }.getOrNull()
}
