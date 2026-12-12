package ir.khs.save.media

import ir.khs.save.data.PostType
import java.net.URI

data class ParsedShareUrl(
    val originalUrl: String,
    val canonicalUrl: String,
    val shortcode: String?,
    val postType: PostType,
    val isInstagram: Boolean,
    val isYouTube: Boolean = false,
    val isTwitter: Boolean = false,
    val isDirectMedia: Boolean = false
)

object InstagramUrlParser {
    private val urlRegex = Regex("""https?://[^\s<>"')\]}]+""", RegexOption.IGNORE_CASE)
    private val igShareTypedRegex = Regex(
        """^/share/(reel|p|tv)/([A-Za-z0-9_\-]+)""",
        RegexOption.IGNORE_CASE
    )
    private val igShareGenericRegex = Regex(
        """^/share/([A-Za-z0-9_\-]+)""",
        RegexOption.IGNORE_CASE
    )
    private val igPathRegex = Regex(
        """^/(?:[^/]+/)?(reel|reels|p|tv|stories)/([A-Za-z0-9_\-]+)""",
        RegexOption.IGNORE_CASE
    )
    private val ytShortsRegex = Regex("""^/shorts/([A-Za-z0-9_\-]{11})""", RegexOption.IGNORE_CASE)
    private val ytEmbedOrLiveRegex = Regex("""^/(?:embed|live|v)/([A-Za-z0-9_\-]{11})""", RegexOption.IGNORE_CASE)
    private val ytIdRegex = Regex("""^[A-Za-z0-9_\-]{11}$""")
    private val xStatusRegex = Regex("""^/(?:([^/]+)/)?(?:web/)?status(?:es)?/(\d{5,22})""", RegexOption.IGNORE_CASE)
    private val directMediaRegex = Regex(
        """\.(mp4|mov|webm|m4v|jpg|jpeg|png|webp)(\?.*)?$""",
        RegexOption.IGNORE_CASE
    )

    /** Extract the first URL from shared text (e.g., Instagram or YouTube share sheet text). */
    fun extractUrl(rawText: String?): String? {
        if (rawText.isNullOrBlank()) return null
        val match = urlRegex.find(rawText) ?: return null
        return match.value.trimEnd('.', ',', ';', '!', '?', ')', ']', '"', '\'')
    }

    /** Parse and normalize an Instagram, YouTube, or generic link. */
    fun parse(rawInput: String): ParsedShareUrl? {
        val extracted = extractUrl(rawInput) ?: rawInput.trim().takeIf {
            it.startsWith("http://", ignoreCase = true) || it.startsWith("https://", ignoreCase = true)
        } ?: return null

        val uri = runCatching { URI(extracted) }.getOrNull() ?: return null
        val host = uri.host?.lowercase().orEmpty()
        val path = uri.path.orEmpty()

        // 1. YouTube links (youtube.com, youtu.be, m.youtube.com, music.youtube.com)
        val isYtHost = host == "youtube.com" ||
            host.endsWith(".youtube.com") ||
            host == "youtu.be" ||
            host.endsWith(".youtu.be")
        if (isYtHost) {
            val ytParsed = parseYouTubeUri(extracted, host, path, uri.rawQuery)
            if (ytParsed != null) return ytParsed
        }

        // 1.5. X / Twitter links (x.com, twitter.com, mobile.twitter.com, vxtwitter.com, fxtwitter.com, fixupx.com)
        val isXHost = host == "x.com" || host.endsWith(".x.com") ||
            host == "twitter.com" || host.endsWith(".twitter.com") ||
            host == "vxtwitter.com" || host.endsWith(".vxtwitter.com") ||
            host == "fxtwitter.com" || host.endsWith(".fxtwitter.com") ||
            host == "fixupx.com" || host.endsWith(".fixupx.com")
        if (isXHost) {
            val m = xStatusRegex.find(path)
            if (m != null) {
                val userPart = m.groupValues[1].takeIf { it.isNotBlank() && !it.equals("i", true) }
                val tweetId = m.groupValues[2]
                val canonical = if (userPart != null) {
                    "https://x.com/$userPart/status/$tweetId"
                } else {
                    "https://x.com/i/status/$tweetId"
                }
                return ParsedShareUrl(
                    originalUrl = extracted,
                    canonicalUrl = canonical,
                    shortcode = tweetId,
                    postType = PostType.X_POST,
                    isInstagram = false,
                    isTwitter = true
                )
            }
            return ParsedShareUrl(
                originalUrl = extracted,
                canonicalUrl = extracted.substringBefore("?"),
                shortcode = null,
                postType = PostType.X_POST,
                isInstagram = false,
                isTwitter = true
            )
        }

        // 2. Instagram links
        val isIg = host == "instagram.com" ||
            host.endsWith(".instagram.com") ||
            host == "instagr.am" ||
            host.endsWith(".instagr.am")

        if (isIg) {
            val shareTyped = igShareTypedRegex.find(path)
            if (shareTyped != null) {
                val sub = shareTyped.groupValues[1].lowercase()
                val code = shareTyped.groupValues[2]
                val type = when (sub) {
                    "reel" -> PostType.REEL
                    "tv" -> PostType.TV
                    else -> PostType.POST
                }
                return ParsedShareUrl(
                    originalUrl = extracted,
                    canonicalUrl = "https://www.instagram.com/share/$sub/$code/",
                    shortcode = null,
                    postType = type,
                    isInstagram = true
                )
            }
            val shareGeneric = igShareGenericRegex.find(path)
            if (shareGeneric != null) {
                val code = shareGeneric.groupValues[1]
                return ParsedShareUrl(
                    originalUrl = extracted,
                    canonicalUrl = "https://www.instagram.com/share/$code/",
                    shortcode = null,
                    postType = PostType.REEL,
                    isInstagram = true
                )
            }
            val pathMatch = igPathRegex.find(path)
            if (pathMatch != null) {
                val kind = pathMatch.groupValues[1].lowercase()
                val code = pathMatch.groupValues[2]
                val (type, normKind) = when (kind) {
                    "reel", "reels" -> PostType.REEL to "reel"
                    "p" -> PostType.POST to "p"
                    "tv" -> PostType.TV to "tv"
                    "stories" -> PostType.STORY to "stories"
                    else -> PostType.POST to "p"
                }
                val canonical = if (normKind == "stories") {
                    "https://www.instagram.com${path.trimEnd('/')}/"
                } else {
                    "https://www.instagram.com/$normKind/$code/"
                }
                return ParsedShareUrl(
                    originalUrl = extracted,
                    canonicalUrl = canonical,
                    shortcode = code,
                    postType = type,
                    isInstagram = true
                )
            }
            return ParsedShareUrl(
                originalUrl = extracted,
                canonicalUrl = extracted.substringBefore("?"),
                shortcode = null,
                postType = PostType.LINK,
                isInstagram = true
            )
        }

        // 3. Direct media or generic URL
        val isDirect = directMediaRegex.containsMatchIn(extracted)
        return ParsedShareUrl(
            originalUrl = extracted,
            canonicalUrl = extracted,
            shortcode = null,
            postType = if (isDirect) PostType.REEL else PostType.LINK,
            isInstagram = false,
            isDirectMedia = isDirect
        )
    }

    private fun parseYouTubeUri(
        originalUrl: String,
        host: String,
        path: String,
        rawQuery: String?
    ): ParsedShareUrl? {
        // youtu.be/<VIDEO_ID>
        if (host == "youtu.be" || host.endsWith(".youtu.be")) {
            val id = path.trim('/').substringBefore('/')
            if (ytIdRegex.matches(id)) {
                return ParsedShareUrl(
                    originalUrl = originalUrl,
                    canonicalUrl = "https://www.youtube.com/watch?v=$id",
                    shortcode = id,
                    postType = PostType.YOUTUBE,
                    isInstagram = false,
                    isYouTube = true
                )
            }
            return null
        }

        // youtube.com/shorts/<VIDEO_ID>
        val shortsMatch = ytShortsRegex.find(path)
        if (shortsMatch != null) {
            val id = shortsMatch.groupValues[1]
            return ParsedShareUrl(
                originalUrl = originalUrl,
                canonicalUrl = "https://www.youtube.com/shorts/$id",
                shortcode = id,
                postType = PostType.YOUTUBE_SHORT,
                isInstagram = false,
                isYouTube = true
            )
        }

        // youtube.com/embed/<VIDEO_ID> or /live/<VIDEO_ID>
        val embedMatch = ytEmbedOrLiveRegex.find(path)
        if (embedMatch != null) {
            val id = embedMatch.groupValues[1]
            return ParsedShareUrl(
                originalUrl = originalUrl,
                canonicalUrl = "https://www.youtube.com/watch?v=$id",
                shortcode = id,
                postType = PostType.YOUTUBE,
                isInstagram = false,
                isYouTube = true
            )
        }

        // youtube.com/watch?v=<VIDEO_ID>
        if (!rawQuery.isNullOrBlank()) {
            val vParam = rawQuery.split('&')
                .mapNotNull { part ->
                    val idx = part.indexOf('=')
                    if (idx > 0) part.substring(0, idx) to part.substring(idx + 1) else null
                }
                .firstOrNull { it.first == "v" }
                ?.second
                ?.take(11)
            if (vParam != null && ytIdRegex.matches(vParam)) {
                return ParsedShareUrl(
                    originalUrl = originalUrl,
                    canonicalUrl = "https://www.youtube.com/watch?v=$vParam",
                    shortcode = vParam,
                    postType = PostType.YOUTUBE,
                    isInstagram = false,
                    isYouTube = true
                )
            }
        }

        return ParsedShareUrl(
            originalUrl = originalUrl,
            canonicalUrl = originalUrl,
            shortcode = null,
            postType = PostType.YOUTUBE,
            isInstagram = false,
            isYouTube = true
        )
    }

    fun isDirectVideoUrl(url: String): Boolean =
        Regex("""\.(mp4|mov|webm|m4v)(\?.*)?$""", RegexOption.IGNORE_CASE).containsMatchIn(url)
}
