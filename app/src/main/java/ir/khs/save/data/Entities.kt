package ir.khs.save.data

import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.PrimaryKey
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/** One slide inside a single or multi-slide (carousel) Instagram or X/Twitter post. */
data class MediaSlide(
    val index: Int,
    val remoteUrl: String,
    val thumbnailUrl: String? = null,
    val isVideo: Boolean = false,
    val localPath: String? = null,
    val fileSizeBytes: Long = 0L
) {
    val isDownloaded: Boolean
        get() = !localPath.isNullOrBlank() && File(localPath).exists()

    val previewModel: String?
        get() = localPath?.takeIf { File(it).exists() }
            ?: thumbnailUrl?.takeIf { it.isNotBlank() }
            ?: remoteUrl.takeIf { !isVideo && it.isNotBlank() }

    companion object {
        fun parseList(json: String?): List<MediaSlide> {
            if (json.isNullOrBlank()) return emptyList()
            return runCatching {
                val arr = JSONArray(json)
                buildList {
                    for (i in 0 until arr.length()) {
                        val obj = arr.optJSONObject(i) ?: continue
                        val remote = obj.optString("remoteUrl", "")
                        val local = obj.optString("localPath", "").takeIf { it.isNotBlank() }
                        if (remote.isBlank() && local.isNullOrBlank()) continue
                        add(
                            MediaSlide(
                                index = obj.optInt("index", i),
                                remoteUrl = remote,
                                thumbnailUrl = obj.optString("thumbnailUrl", "").takeIf { it.isNotBlank() },
                                isVideo = obj.optBoolean("isVideo", false),
                                localPath = local,
                                fileSizeBytes = obj.optLong("fileSizeBytes", 0L)
                            )
                        )
                    }
                }
            }.getOrDefault(emptyList())
        }

        fun toJson(slides: List<MediaSlide>): String? {
            if (slides.isEmpty()) return null
            val arr = JSONArray()
            slides.forEachIndexed { idx, s ->
                arr.put(
                    JSONObject().apply {
                        put("index", idx)
                        put("remoteUrl", s.remoteUrl)
                        put("thumbnailUrl", s.thumbnailUrl ?: "")
                        put("isVideo", s.isVideo)
                        put("localPath", s.localPath ?: "")
                        put("fileSizeBytes", s.fileSizeBytes)
                    }
                )
            }
            return arr.toString()
        }
    }
}

enum class PostType(val labelFa: String, val badgeEn: String) {
    REEL("ریلز", "REEL"),
    POST("پست", "POST"),
    STORY("استوری", "STORY"),
    TV("ویدیو", "IGTV"),
    YOUTUBE("یوتیوب", "YOUTUBE"),
    YOUTUBE_SHORT("شورتس یوتیوب", "SHORTS"),
    X_POST("پست X (توییتر)", "X"),
    LINK("لینک", "LINK");

    val isYouTube: Boolean get() = this == YOUTUBE || this == YOUTUBE_SHORT
    val isTwitter: Boolean get() = this == X_POST

    companion object {
        fun fromName(value: String?): PostType =
            entries.firstOrNull { it.name == value } ?: LINK
    }
}

enum class DownloadStatus(val labelFa: String) {
    NONE("آنلاین"),
    QUEUED("در صف دانلود"),
    DOWNLOADING("در حال دانلود"),
    COMPLETED("آفلاین"),
    FAILED("خطای دانلود");

    companion object {
        fun fromName(value: String?): DownloadStatus =
            entries.firstOrNull { it.name == value } ?: NONE
    }
}

@Entity(
    tableName = "collections",
    indices = [Index("syncId")]
)
data class CollectionEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val name: String,
    val colorKey: String = "mint",
    val isDefault: Boolean = false,
    val createdAt: Long = System.currentTimeMillis(),
    val updatedAt: Long = System.currentTimeMillis(),
    val syncId: String = UUID.randomUUID().toString(),
    val deletedAt: Long? = null
)

@Entity(
    tableName = "saved_items",
    foreignKeys = [
        ForeignKey(
            entity = CollectionEntity::class,
            parentColumns = ["id"],
            childColumns = ["collectionId"],
            onDelete = ForeignKey.SET_NULL
        )
    ],
    indices = [Index("collectionId"), Index("savedAt"), Index("downloadStatus"), Index("syncId")]
)
data class SavedItemEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val collectionId: Long? = null,
    val originalUrl: String,
    val canonicalUrl: String,
    val shortcode: String? = null,
    val postType: String = PostType.REEL.name,
    val title: String = "",
    val caption: String = "",
    val authorUsername: String = "",
    val remoteThumbnailUrl: String? = null,
    val remoteMediaUrl: String? = null,
    val isVideo: Boolean = true,
    val downloadStatus: String = DownloadStatus.NONE.name,
    val downloadProgress: Int = 0,
    val localMediaPath: String? = null,
    val localThumbnailPath: String? = null,
    val fileSizeBytes: Long = 0L,
    val downloadError: String? = null,
    val savedAt: Long = System.currentTimeMillis(),
    val syncId: String = UUID.randomUUID().toString(),
    val updatedAt: Long = System.currentTimeMillis(),
    val deletedAt: Long? = null,
    val pinnedAt: Long? = null,
    val mediaSlidesJson: String? = null
) {
    val isPinned: Boolean get() = pinnedAt != null
    val typeEnum: PostType get() = PostType.fromName(postType)
    val statusEnum: DownloadStatus get() = DownloadStatus.fromName(downloadStatus)
    val slides: List<MediaSlide> get() = MediaSlide.parseList(mediaSlidesJson)
    val downloadedSlidesCount: Int get() = slides.count { it.isDownloaded }
    val isOfflineReady: Boolean
        get() = (statusEnum == DownloadStatus.COMPLETED && !localMediaPath.isNullOrBlank()) ||
            slides.any { it.isDownloaded }
    val displayTitle: String
        get() = when {
            title.isNotBlank() -> title
            caption.isNotBlank() -> caption.lineSequence().firstOrNull()?.take(70) ?: caption
            authorUsername.isNotBlank() -> if (typeEnum.isYouTube) authorUsername else "@$authorUsername"
            !shortcode.isNullOrBlank() -> "${typeEnum.labelFa} • $shortcode"
            else -> canonicalUrl
        }
}

data class CollectionSummary(
    val collection: CollectionEntity,
    val itemCount: Int,
    val offlineCount: Int,
    val previewPaths: List<String>
)
