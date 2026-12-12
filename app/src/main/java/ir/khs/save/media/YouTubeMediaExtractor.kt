package ir.khs.save.media

import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject

/**
 * Extracts metadata and directly downloadable video/audio streams for YouTube videos & Shorts
 * using YouTube's InnerTube `/youtubei/v1/player` API (no login or external server required).
 *
 * Strategy:
 * 1. Fetch fresh lightweight `visitorData` from `/sw.js_data` (~3 KB)
 * 2. Cascade across InnerTube clients: ANDROID (20.10.38) -> IOS (20.10.4) -> ANDROID_VR (1.65.10)
 * 3. Prefer 720p progressive MP4 if available, otherwise 720p H.264 (avc1) + AAC (mp4a) adaptive pair
 *    for lossless native Android MediaMuxer muxing, with progressive 360p (itag=18) always kept as fallback.
 */
class YouTubeMediaExtractor(
    private val client: OkHttpClient = InstagramMediaExtractor.defaultClient()
) {
    private data class InnerTubeClient(
        val clientName: String,
        val clientIdHeader: String,
        val clientVersion: String,
        val userAgent: String,
        val osName: String,
        val osVersion: String,
        val androidSdkVersion: Int? = null,
        val deviceMake: String? = null,
        val deviceModel: String? = null
    )

    companion object {
        private const val DESKTOP_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        private val CLIENTS = listOf(
            InnerTubeClient(
                clientName = "ANDROID",
                clientIdHeader = "3",
                clientVersion = "20.10.38",
                userAgent = "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
                osName = "Android",
                osVersion = "14",
                androidSdkVersion = 34
            ),
            InnerTubeClient(
                clientName = "IOS",
                clientIdHeader = "5",
                clientVersion = "20.10.4",
                userAgent = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
                osName = "iPhone",
                osVersion = "18.3.2.22D82",
                deviceMake = "Apple",
                deviceModel = "iPhone16,2"
            ),
            InnerTubeClient(
                clientName = "ANDROID_VR",
                clientIdHeader = "28",
                clientVersion = "1.65.10",
                userAgent = "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
                osName = "Android",
                osVersion = "12L",
                androidSdkVersion = 32,
                deviceMake = "Oculus",
                deviceModel = "Quest 3"
            )
        )

        /** Pure parser for InnerTube `/youtubei/v1/player` JSON (unit-testable without network). */
        fun parsePlayerResponse(
            rawJson: String,
            videoId: String,
            clientUserAgent: String,
            maxHeight: Int = 720
        ): ExtractedMedia? {
            val root = runCatching { JSONObject(rawJson) }.getOrNull() ?: return null
            val status = root.optJSONObject("playabilityStatus")?.optString("status").orEmpty()
            if (status != "OK") return null

            val details = root.optJSONObject("videoDetails")
            val title = details?.optString("title", "").orEmpty().trim()
            val author = details?.optString("author", "").orEmpty().trim()
            val shortDesc = details?.optString("shortDescription", "").orEmpty().trim()
            val thumbUrl = pickBestThumbnail(details?.optJSONObject("thumbnail")?.optJSONArray("thumbnails"))
                ?: "https://i.ytimg.com/vi/$videoId/hqdefault.jpg"

            val streamingData = root.optJSONObject("streamingData") ?: return null
            val formats = streamingData.optJSONArray("formats")
            val adaptive = streamingData.optJSONArray("adaptiveFormats")

            // 1. Progressive MP4 streams (already contain both video + audio)
            var bestProgressiveUrl: String? = null
            var bestProgressiveHeight = -1
            if (formats != null) {
                for (i in 0 until formats.length()) {
                    val f = formats.optJSONObject(i) ?: continue
                    val url = f.optString("url").takeIf { it.startsWith("http") } ?: continue
                    val mime = f.optString("mimeType").lowercase()
                    if (!mime.startsWith("video/mp4")) continue
                    val h = f.optInt("height", 0)
                    if (h <= maxHeight && h > bestProgressiveHeight) {
                        bestProgressiveHeight = h
                        bestProgressiveUrl = url
                    }
                }
                // If no progressive stream fits under maxHeight, fall back to lowest available progressive
                if (bestProgressiveUrl == null) {
                    for (i in 0 until formats.length()) {
                        val f = formats.optJSONObject(i) ?: continue
                        val url = f.optString("url").takeIf { it.startsWith("http") } ?: continue
                        val mime = f.optString("mimeType").lowercase()
                        if (!mime.startsWith("video/mp4")) continue
                        val h = f.optInt("height", 0)
                        if (bestProgressiveHeight < 0 || h < bestProgressiveHeight) {
                            bestProgressiveHeight = h
                            bestProgressiveUrl = url
                        }
                    }
                }
            }

            // 2. Adaptive HD/FHD H.264 (avc1, <= maxHeight: 720p or 1080p) + AAC (mp4a) for lossless MediaMuxer output
            var bestAdaptiveVideoUrl: String? = null
            var bestAdaptiveVideoHeight = -1
            var bestAdaptiveVideoScore = -1L
            var bestAdaptiveAudioUrl: String? = null
            var bestAdaptiveAudioBitrate = -1

            if (adaptive != null && maxHeight > 360) {
                for (i in 0 until adaptive.length()) {
                    val f = adaptive.optJSONObject(i) ?: continue
                    val url = f.optString("url").takeIf { it.startsWith("http") } ?: continue
                    val mime = f.optString("mimeType").lowercase()
                    val h = f.optInt("height", 0)
                    val bitrate = f.optInt("bitrate", 0)
                    val itag = f.optInt("itag", 0)

                    if (mime.startsWith("video/mp4") && mime.contains("avc1") && h in 361..maxHeight) {
                        // Prefer exact standard H.264 itags (137=1080p30, 299=1080p60, 136=720p30, 298=720p60)
                        val standardBonus = when (itag) {
                            137, 136 -> 500_000_000L
                            299, 298 -> 400_000_000L
                            else -> 0L
                        }
                        val score = (h.toLong() * 1_000_000_000L) + standardBonus + bitrate.toLong()
                        if (score > bestAdaptiveVideoScore) {
                            bestAdaptiveVideoScore = score
                            bestAdaptiveVideoHeight = h
                            bestAdaptiveVideoUrl = url
                        }
                    } else if (mime.startsWith("audio/mp4") && mime.contains("mp4a")) {
                        // Prefer standard stereo AAC (itag 140) or highest bitrate mp4a up to 256kbps
                        val preferred = (itag == 140)
                        if (preferred || (bestAdaptiveAudioUrl == null && bitrate > bestAdaptiveAudioBitrate) ||
                            (bestAdaptiveAudioBitrate < 128_000 && bitrate > bestAdaptiveAudioBitrate)
                        ) {
                            bestAdaptiveAudioBitrate = if (preferred) 1_000_000 else bitrate
                            bestAdaptiveAudioUrl = url
                        }
                    }
                }
            }

            // Choose progressive directly if it already meets maxHeight (e.g. 360p selected or 720p progressive exists);
            // otherwise use adaptive H.264 + AAC (up to maxHeight: 720p or 1080p) with progressive fallback.
            val useProgressiveDirectly = bestProgressiveUrl != null && bestProgressiveHeight >= maxHeight
            val useAdaptiveHd = !useProgressiveDirectly &&
                bestAdaptiveVideoUrl != null &&
                bestAdaptiveAudioUrl != null &&
                bestAdaptiveVideoHeight > bestProgressiveHeight

            val chosenMediaUrl = when {
                useProgressiveDirectly -> bestProgressiveUrl
                useAdaptiveHd -> bestAdaptiveVideoUrl
                bestProgressiveUrl != null -> bestProgressiveUrl
                else -> null
            } ?: return null

            val chosenAudioUrl = if (useAdaptiveHd) bestAdaptiveAudioUrl else null
            val fallbackProg = if (useAdaptiveHd) bestProgressiveUrl else null
            val chosenHeight = when {
                useProgressiveDirectly -> bestProgressiveHeight
                useAdaptiveHd -> bestAdaptiveVideoHeight
                else -> bestProgressiveHeight
            }

            return ExtractedMedia(
                mediaUrl = chosenMediaUrl,
                audioUrl = chosenAudioUrl,
                fallbackProgressiveUrl = fallbackProg,
                thumbnailUrl = thumbUrl,
                title = title,
                caption = shortDesc.take(400),
                authorUsername = author,
                isVideo = true,
                downloadUserAgent = clientUserAgent,
                downloadReferer = "https://www.youtube.com/",
                videoQualityLabel = if (chosenHeight > 0) "${chosenHeight}p" else "${maxHeight}p"
            )
        }

        private fun pickBestThumbnail(arr: JSONArray?): String? {
            if (arr == null || arr.length() == 0) return null
            var bestUrl: String? = null
            var bestWidth = -1
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val url = obj.optString("url").takeIf { it.startsWith("http") } ?: continue
                val w = obj.optInt("width", 0)
                if (w >= bestWidth) {
                    bestWidth = w
                    bestUrl = url
                }
            }
            return bestUrl
        }
    }

    fun extract(
        videoId: String,
        canonicalUrl: String,
        maxHeight: Int = 720
    ): ExtractedMedia {
        val visitorData = fetchVisitorData()

        for (cfg in CLIENTS) {
            val result = queryInnerTube(cfg, videoId, visitorData, maxHeight)
            if (result != null && !result.mediaUrl.isNullOrBlank()) {
                return result.copy(
                    resolvedCanonicalUrl = canonicalUrl,
                    resolvedShortcode = videoId
                )
            }
        }

        // Metadata fallback via YouTube oEmbed even if stream extraction fails
        val oembed = fetchYouTubeOEmbed(canonicalUrl, videoId)
        return ExtractedMedia(
            mediaUrl = null,
            thumbnailUrl = oembed?.thumbnailUrl ?: "https://i.ytimg.com/vi/$videoId/hqdefault.jpg",
            title = oembed?.title.orEmpty(),
            caption = oembed?.title.orEmpty(),
            authorUsername = oembed?.authorUsername.orEmpty(),
            isVideo = true,
            resolvedCanonicalUrl = canonicalUrl,
            resolvedShortcode = videoId,
            failureHint = "دسترسی به استریم ویدیوی یوتیوب ممکن نشد (ویدیوی محدودشده، فیلترینگ یا قطع بودن VPN). وضعیت اتصال/VPN را بررسی کنید یا دوباره تلاش کنید."
        )
    }

    private fun fetchVisitorData(): String {
        return runCatching {
            val req = Request.Builder()
                .url("https://www.youtube.com/sw.js_data")
                .header("User-Agent", DESKTOP_UA)
                .header("Accept-Language", "en-US,en;q=0.9")
                .build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use ""
                val text = resp.body?.string().orEmpty()
                Regex(""""(Cg[A-Za-z0-9_\-%]{15,})"""").find(text)?.groupValues?.get(1).orEmpty()
            }
        }.getOrDefault("")
    }

    private fun queryInnerTube(
        cfg: InnerTubeClient,
        videoId: String,
        visitorData: String,
        maxHeight: Int
    ): ExtractedMedia? {
        return runCatching {
            val clientObj = JSONObject().apply {
                put("clientName", cfg.clientName)
                put("clientVersion", cfg.clientVersion)
                put("hl", "en")
                put("gl", "US")
                put("osName", cfg.osName)
                put("osVersion", cfg.osVersion)
                if (visitorData.isNotBlank()) put("visitorData", visitorData)
                cfg.androidSdkVersion?.let { put("androidSdkVersion", it) }
                cfg.deviceMake?.let { put("deviceMake", it) }
                cfg.deviceModel?.let { put("deviceModel", it) }
            }
            val payload = JSONObject().apply {
                put("videoId", videoId)
                put("context", JSONObject().put("client", clientObj))
                put("contentCheckOk", true)
                put("racyCheckOk", true)
            }.toString()

            val reqBuilder = Request.Builder()
                .url("https://www.youtube.com/youtubei/v1/player?prettyPrint=false")
                .post(payload.toRequestBody("application/json".toMediaType()))
                .header("User-Agent", cfg.userAgent)
                .header("X-YouTube-Client-Name", cfg.clientIdHeader)
                .header("X-YouTube-Client-Version", cfg.clientVersion)
                .header("Origin", "https://www.youtube.com")
            if (visitorData.isNotBlank()) {
                reqBuilder.header("X-Goog-Visitor-Id", visitorData)
            }

            client.newCall(reqBuilder.build()).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                val raw = resp.body?.string().orEmpty()
                parsePlayerResponse(raw, videoId, cfg.userAgent, maxHeight)
            }
        }.getOrNull()
    }

    private fun fetchYouTubeOEmbed(canonicalUrl: String, videoId: String): ExtractedMedia? {
        return runCatching {
            val encoded = java.net.URLEncoder.encode(canonicalUrl, "UTF-8")
            val req = Request.Builder()
                .url("https://www.youtube.com/oembed?url=$encoded&format=json")
                .header("User-Agent", DESKTOP_UA)
                .build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                val obj = JSONObject(resp.body?.string().orEmpty())
                ExtractedMedia(
                    thumbnailUrl = obj.optString("thumbnail_url").takeIf { it.startsWith("http") }
                        ?: "https://i.ytimg.com/vi/$videoId/hqdefault.jpg",
                    title = obj.optString("title", "").trim(),
                    authorUsername = obj.optString("author_name", "").trim()
                )
            }
        }.getOrNull()
    }
}
