package ir.khs.save.media

import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.PI

/**
 * Extracts videos (highest bitrate MP4 with audio), GIFs, photos, caption text, and author
 * for X (Twitter) posts without requiring login or cookies.
 *
 * Strategy:
 * 1. Twitter official Syndication API (`cdn.syndication.twimg.com/tweet-result`)
 * 2. FxTwitter API fallback (`api.fxtwitter.com/.../status/<id>`)
 */
class XMediaExtractor(
    private val client: OkHttpClient = InstagramMediaExtractor.defaultClient()
) {
    companion object {
        private const val DESKTOP_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        fun computeSyndicationToken(tweetId: String): String {
            val idDouble = tweetId.toDoubleOrNull() ?: return "a"
            val value = (idDouble / 1e15) * PI
            val intPart = value.toLong()
            val base36 = intPart.toString(36).replace("0", "").trim()
            return base36.ifBlank { "a" }
        }

        /** Pure parser for `cdn.syndication.twimg.com/tweet-result` JSON (unit-testable). */
        fun parseSyndicationJson(rawJson: String): ExtractedMedia? {
            val root = runCatching { JSONObject(rawJson) }.getOrNull() ?: return null
            val author = root.optJSONObject("user")?.optString("screen_name", "").orEmpty().trim()
            val rawText = root.optString("text", "").trim()
            val cleanText = cleanTweetText(rawText)

            val slides = extractSlidesFromSyndication(root.optJSONArray("mediaDetails"))
                .ifEmpty { extractSlidesFromSyndication(root.optJSONObject("quoted_tweet")?.optJSONArray("mediaDetails")) }

            val first = slides.firstOrNull()
            if (first != null) {
                return ExtractedMedia(
                    mediaUrl = first.mediaUrl,
                    thumbnailUrl = first.thumbnailUrl ?: if (!first.isVideo) first.mediaUrl else null,
                    title = cleanText.lineSequence().firstOrNull()?.take(90).orEmpty(),
                    caption = cleanText,
                    authorUsername = author,
                    isVideo = first.isVideo,
                    downloadUserAgent = DESKTOP_UA,
                    downloadReferer = "https://x.com/",
                    slides = slides
                )
            }

            if (author.isNotBlank() || cleanText.isNotBlank()) {
                return ExtractedMedia(
                    mediaUrl = null,
                    thumbnailUrl = null,
                    title = cleanText.lineSequence().firstOrNull()?.take(90).orEmpty(),
                    caption = cleanText,
                    authorUsername = author,
                    isVideo = false,
                    downloadUserAgent = DESKTOP_UA,
                    downloadReferer = "https://x.com/",
                    failureHint = "این پست X/توییتر فاقد ویدیو یا تصویر قابل دانلود است."
                )
            }
            return null
        }

        /** Pure parser for `api.fxtwitter.com` JSON (unit-testable). */
        fun parseFxTwitterJson(rawJson: String): ExtractedMedia? {
            val root = runCatching { JSONObject(rawJson) }.getOrNull() ?: return null
            val tweet = root.optJSONObject("tweet") ?: return null
            val author = tweet.optJSONObject("author")?.optString("screen_name", "").orEmpty().trim()
            val cleanText = cleanTweetText(tweet.optString("text", "").trim())

            val mediaObj = tweet.optJSONObject("media")
                ?: tweet.optJSONObject("quote")?.optJSONObject("media")

            if (mediaObj != null) {
                val slides = mutableListOf<ExtractedSlide>()
                val allArr = mediaObj.optJSONArray("all")
                if (allArr != null && allArr.length() > 0) {
                    for (i in 0 until allArr.length()) {
                        val m = allArr.optJSONObject(i) ?: continue
                        val mType = m.optString("type", "").lowercase()
                        if (mType == "video" || mType == "gif") {
                            val vUrl = pickBestFxVideoUrl(m)
                            val thumb = m.optString("thumbnail_url").takeIf { it.startsWith("http") }
                            if (!vUrl.isNullOrBlank()) slides.add(ExtractedSlide(vUrl, thumb, isVideo = true))
                        } else {
                            val pUrl = m.optString("url").takeIf { it.startsWith("http") }
                            if (!pUrl.isNullOrBlank()) slides.add(ExtractedSlide(pUrl, pUrl, isVideo = false))
                        }
                    }
                }
                if (slides.isEmpty()) {
                    val videos = mediaObj.optJSONArray("videos")
                    if (videos != null) {
                        for (i in 0 until videos.length()) {
                            val v = videos.optJSONObject(i)
                            val vUrl = pickBestFxVideoUrl(v)
                            val thumb = v?.optString("thumbnail_url")?.takeIf { it.startsWith("http") }
                            if (!vUrl.isNullOrBlank()) slides.add(ExtractedSlide(vUrl, thumb, isVideo = true))
                        }
                    }
                    val photos = mediaObj.optJSONArray("photos")
                    if (photos != null) {
                        for (i in 0 until photos.length()) {
                            val pUrl = photos.optJSONObject(i)?.optString("url")?.takeIf { it.startsWith("http") }
                            if (!pUrl.isNullOrBlank()) slides.add(ExtractedSlide(pUrl, pUrl, isVideo = false))
                        }
                    }
                }

                val first = slides.firstOrNull()
                if (first != null) {
                    return ExtractedMedia(
                        mediaUrl = first.mediaUrl,
                        thumbnailUrl = first.thumbnailUrl ?: if (!first.isVideo) first.mediaUrl else null,
                        title = cleanText.lineSequence().firstOrNull()?.take(90).orEmpty(),
                        caption = cleanText,
                        authorUsername = author,
                        isVideo = first.isVideo,
                        downloadUserAgent = DESKTOP_UA,
                        downloadReferer = "https://x.com/",
                        slides = slides
                    )
                }
            }

            if (author.isNotBlank() || cleanText.isNotBlank()) {
                return ExtractedMedia(
                    mediaUrl = null,
                    title = cleanText.lineSequence().firstOrNull()?.take(90).orEmpty(),
                    caption = cleanText,
                    authorUsername = author,
                    isVideo = false,
                    failureHint = "این پست X/توییتر فاقد ویدیو یا تصویر قابل دانلود است."
                )
            }
            return null
        }

        private fun extractSlidesFromSyndication(details: JSONArray?): List<ExtractedSlide> {
            if (details == null || details.length() == 0) return emptyList()
            val out = mutableListOf<ExtractedSlide>()

            for (i in 0 until details.length()) {
                val m = details.optJSONObject(i) ?: continue
                val type = m.optString("type", "").lowercase()
                val thumb = m.optString("media_url_https").takeIf { it.startsWith("http") }

                if (type == "video" || type == "animated_gif") {
                    val variants = m.optJSONObject("video_info")?.optJSONArray("variants")
                    var bestUrl: String? = null
                    var bestBitrate = -1L
                    if (variants != null) {
                        for (j in 0 until variants.length()) {
                            val v = variants.optJSONObject(j) ?: continue
                            val ct = v.optString("content_type", "").lowercase()
                            val url = v.optString("url").takeIf { it.startsWith("http") } ?: continue
                            if (ct == "video/mp4") {
                                val br = v.optLong("bitrate", 0L)
                                if (br >= bestBitrate) {
                                    bestBitrate = br
                                    bestUrl = url
                                }
                            }
                        }
                    }
                    if (!bestUrl.isNullOrBlank()) {
                        out.add(ExtractedSlide(mediaUrl = bestUrl, thumbnailUrl = thumb, isVideo = true))
                    }
                } else if (!thumb.isNullOrBlank()) {
                    // Request full-size original photo from Twitter CDN when available
                    val highRes = if (thumb.contains("pbs.twimg.com/media/") && !thumb.contains("name=")) {
                        val sep = if (thumb.contains("?")) "&" else "?"
                        "${thumb}${sep}name=large"
                    } else thumb
                    out.add(ExtractedSlide(mediaUrl = highRes, thumbnailUrl = thumb, isVideo = false))
                }
            }
            return out
        }

        private fun pickBestFxVideoUrl(videoObj: JSONObject?): String? {
            if (videoObj == null) return null
            val formats = videoObj.optJSONArray("formats")
            var bestUrl: String? = null
            var bestBitrate = -1L
            if (formats != null) {
                for (i in 0 until formats.length()) {
                    val f = formats.optJSONObject(i) ?: continue
                    val container = f.optString("container", "").lowercase()
                    val url = f.optString("url").takeIf { it.startsWith("http") } ?: continue
                    if (container == "mp4" || url.contains(".mp4", ignoreCase = true)) {
                        val br = f.optLong("bitrate", 0L)
                        if (br >= bestBitrate) {
                            bestBitrate = br
                            bestUrl = url
                        }
                    }
                }
            }
            return bestUrl ?: videoObj.optString("url").takeIf { it.startsWith("http") }
        }

        private fun cleanTweetText(raw: String): String {
            return raw.replace(Regex("""\s*https://t\.co/[A-Za-z0-9]+$"""), "").trim()
        }
    }

    fun extract(tweetId: String, canonicalUrl: String): ExtractedMedia {
        // 1. Official Twitter Syndication API
        val syndication = fetchSyndication(tweetId)
        if (syndication != null && !syndication.mediaUrl.isNullOrBlank()) {
            return syndication.copy(
                resolvedCanonicalUrl = canonicalUrl,
                resolvedShortcode = tweetId
            )
        }

        // 2. FxTwitter public API fallback
        val fx = fetchFxTwitter(tweetId, canonicalUrl)
        if (fx != null && !fx.mediaUrl.isNullOrBlank()) {
            return fx.copy(
                resolvedCanonicalUrl = canonicalUrl,
                resolvedShortcode = tweetId
            )
        }

        val meta = syndication ?: fx
        return ExtractedMedia(
            mediaUrl = null,
            thumbnailUrl = meta?.thumbnailUrl,
            title = meta?.title.orEmpty(),
            caption = meta?.caption.orEmpty(),
            authorUsername = meta?.authorUsername.orEmpty(),
            isVideo = meta?.isVideo ?: true,
            resolvedCanonicalUrl = canonicalUrl,
            resolvedShortcode = tweetId,
            failureHint = meta?.failureHint
                ?: "دسترسی به ویدیوی X (توییتر) ممکن نشد. اتصال اینترنت یا VPN را بررسی کنید و دوباره تلاش کنید."
        )
    }

    private fun fetchSyndication(tweetId: String): ExtractedMedia? {
        return runCatching {
            val token = computeSyndicationToken(tweetId)
            val req = Request.Builder()
                .url("https://cdn.syndication.twimg.com/tweet-result?id=$tweetId&lang=en&token=$token")
                .header("User-Agent", DESKTOP_UA)
                .header("Accept", "application/json")
                .build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                parseSyndicationJson(resp.body?.string().orEmpty())
            }
        }.getOrNull()
    }

    private fun fetchFxTwitter(tweetId: String, canonicalUrl: String): ExtractedMedia? {
        return runCatching {
            val user = Regex("""x\.com/([^/]+)/status/""", RegexOption.IGNORE_CASE)
                .find(canonicalUrl)?.groupValues?.get(1)
                ?.takeIf { it.isNotBlank() } ?: "i"
            val req = Request.Builder()
                .url("https://api.fxtwitter.com/$user/status/$tweetId")
                .header("User-Agent", DESKTOP_UA)
                .header("Accept", "application/json")
                .build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                parseFxTwitterJson(resp.body?.string().orEmpty())
            }
        }.getOrNull()
    }
}
