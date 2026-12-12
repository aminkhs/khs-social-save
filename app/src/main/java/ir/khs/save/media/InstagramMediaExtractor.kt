package ir.khs.save.media

import okhttp3.FormBody
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.math.BigInteger
import java.util.concurrent.TimeUnit

data class ExtractedSlide(
    val mediaUrl: String,
    val thumbnailUrl: String? = null,
    val isVideo: Boolean = false
)

data class ExtractedMedia(
    val mediaUrl: String? = null,
    val audioUrl: String? = null,
    val fallbackProgressiveUrl: String? = null,
    val thumbnailUrl: String? = null,
    val title: String = "",
    val caption: String = "",
    val authorUsername: String = "",
    val isVideo: Boolean = true,
    val downloadUserAgent: String? = null,
    val downloadReferer: String? = null,
    val resolvedCanonicalUrl: String? = null,
    val resolvedShortcode: String? = null,
    val videoQualityLabel: String? = null,
    val slides: List<ExtractedSlide> = emptyList(),
    val failureHint: String? = null
)

/**
 * Multi-strategy metadata & media URL extractor for Instagram posts/reels.
 *
 * Order of strategies:
 * 1. Direct media URL passthrough (if user shared/pasted an .mp4/.jpg URL)
 * 2. Optional user-configured resolver API (e.g. self-hosted Cobalt instance in Settings)
 * 3. Instagram Relay GraphQL API (`PolarisLoggedOutDesktopWWWPostRootContentQuery` via `/api/graphql`)
 *    using mathematical shortcode -> numeric media_id conversion + oEmbed metadata fallback
 * 4. Instagram Embed / Web JSON / OpenGraph HTML fallback
 */
class InstagramMediaExtractor(
    private val client: OkHttpClient = defaultClient()
) {
    companion object {
        private const val DESKTOP_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        private const val MOBILE_UA =
            "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
        private const val IG_APP_ID = "936619743392459"
        private const val IG_ASBD_ID = "129477"
        private const val DEFAULT_LSD = "AVqbxe3J_YA"
        private const val POLARIS_LOGGED_OUT_DOC_ID = "27130156389949648"
        private const val POLARIS_LOGGED_OUT_FRIENDLY = "PolarisLoggedOutDesktopWWWPostRootContentQuery"
        private const val SHORTCODE_ALPHABET =
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(25, TimeUnit.SECONDS)
            .readTimeout(90, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)
            .build()

        /**
         * Converts an Instagram post/reel shortcode (e.g. "DghJ9QfMuTH")
         * into its numeric Instagram media PK (e.g. "4044557732365395143").
         */
        fun shortcodeToMediaId(shortcode: String): String? {
            val clean = shortcode.trim()
            if (clean.isEmpty()) return null
            // Standard public Instagram shortcodes encode the numeric PK in base64 (<= 11 chars).
            // Longer codes can carry extra private suffix; take base64 chars cleanly.
            var pk = BigInteger.ZERO
            val base = BigInteger.valueOf(64)
            for (ch in clean) {
                val idx = SHORTCODE_ALPHABET.indexOf(ch)
                if (idx < 0) return null
                pk = pk.multiply(base).add(BigInteger.valueOf(idx.toLong()))
            }
            return pk.toString()
        }

        internal fun unescapeJsonUrl(raw: String): String {
            return raw
                .replace("\\u0026", "&")
                .replace("\\u002F", "/")
                .replace("\\/", "/")
                .replace("&amp;", "&")
                .trim()
        }

        internal fun decodeHtmlEntities(raw: String): String {
            return raw
                .replace("&amp;", "&")
                .replace("&quot;", "\"")
                .replace("&#39;", "'")
                .replace("&lt;", "<")
                .replace("&gt;", ">")
                .replace("&#x27;", "'")
                .replace("&#x2F;", "/")
                .trim()
        }

        /**
         * Pure parser for Instagram `/api/graphql` (`xig_polaris_media` & `xdt_shortcode_media`)
         * and v1 JSON responses (unit-testable without network).
         */
        fun parsePolarisGraphQlJson(rawResponse: String): ExtractedMedia? {
            val cleaned = rawResponse.trim().removePrefix("for (;;);").trim()
            if (cleaned.isEmpty()) return null

            // First try parsing the entire payload as a single JSON object
            if (cleaned.startsWith("{")) {
                val whole = runCatching { parseSingleGraphQlObject(JSONObject(cleaned)) }.getOrNull()
                if (whole != null && (!whole.mediaUrl.isNullOrBlank() || !whole.thumbnailUrl.isNullOrBlank())) {
                    return whole
                }
            }

            // Fallback: Meta occasionally returns newline-delimited JSON chunks (NDJSON)
            for (line in cleaned.lineSequence()) {
                val trimmed = line.trim()
                if (!trimmed.startsWith("{")) continue
                val parsed = runCatching { parseSingleGraphQlObject(JSONObject(trimmed)) }.getOrNull()
                if (parsed != null && (!parsed.mediaUrl.isNullOrBlank() || !parsed.thumbnailUrl.isNullOrBlank())) {
                    return parsed
                }
            }
            return null
        }

        private fun parseSingleGraphQlObject(root: JSONObject): ExtractedMedia? {
            val data = root.optJSONObject("data")

            // 1. Polaris Logged-Out / Modern Relay format: data.xig_polaris_media
            val polaris = data?.optJSONObject("xig_polaris_media")
            if (polaris != null) {
                val mediaNode = polaris.optJSONObject("if_not_gated_logged_out") ?: polaris
                val extracted = extractFromMediaNode(mediaNode)
                if (extracted != null) return extracted
            }

            // 2. Classic xdt_shortcode_media / graphql.shortcode_media format
            val xdt = data?.optJSONObject("xdt_shortcode_media")
                ?: root.optJSONObject("graphql")?.optJSONObject("shortcode_media")
            if (xdt != null) {
                val caption = xdt.optJSONObject("edge_media_to_caption")
                    ?.optJSONArray("edges")?.optJSONObject(0)
                    ?.optJSONObject("node")?.optString("text").orEmpty()
                val author = xdt.optJSONObject("owner")?.optString("username").orEmpty()

                val sidecarEdges = xdt.optJSONObject("edge_sidecar_to_children")?.optJSONArray("edges")
                val extractedSlides = mutableListOf<ExtractedSlide>()
                if (sidecarEdges != null && sidecarEdges.length() > 0) {
                    for (i in 0 until sidecarEdges.length()) {
                        val sNode = sidecarEdges.optJSONObject(i)?.optJSONObject("node") ?: continue
                        val sv = sNode.optString("video_url").takeIf { it.startsWith("http") }
                        val si = sNode.optString("display_url").takeIf { it.startsWith("http") }
                        val sm = sv ?: si ?: continue
                        extractedSlides.add(ExtractedSlide(mediaUrl = sm, thumbnailUrl = si, isVideo = sv != null))
                    }
                }

                val videoUrl = xdt.optString("video_url").takeIf { it.startsWith("http") }
                val imageUrl = xdt.optString("display_url").takeIf { it.startsWith("http") }
                if (extractedSlides.isEmpty() && (videoUrl != null || imageUrl != null)) {
                    extractedSlides.add(
                        ExtractedSlide(
                            mediaUrl = videoUrl ?: imageUrl!!,
                            thumbnailUrl = imageUrl,
                            isVideo = videoUrl != null
                        )
                    )
                }

                val primary = extractedSlides.firstOrNull()
                if (primary != null) {
                    return ExtractedMedia(
                        mediaUrl = primary.mediaUrl,
                        thumbnailUrl = primary.thumbnailUrl ?: imageUrl,
                        caption = caption.trim(),
                        authorUsername = author.trim(),
                        isVideo = primary.isVideo,
                        slides = extractedSlides
                    )
                }
            }

            // 3. v1 items[] format
            val item = root.optJSONArray("items")?.optJSONObject(0)
            if (item != null) {
                return extractFromMediaNode(item)
            }

            return null
        }

        private fun extractFromMediaNode(node: JSONObject): ExtractedMedia? {
            val author = node.optJSONObject("user")?.optString("username").orEmpty()
                .ifBlank { node.optJSONObject("owner")?.optString("username").orEmpty() }
            val caption = node.optJSONObject("caption")?.optString("text").orEmpty()

            val slides = mutableListOf<ExtractedSlide>()
            val carousel = node.optJSONArray("carousel_media")
            if (carousel != null && carousel.length() > 0) {
                for (i in 0 until carousel.length()) {
                    val slide = carousel.optJSONObject(i) ?: continue
                    val slideVideo = pickBestVideoVersion(slide)
                    val slideImg = pickBestImageCandidate(slide)
                    val slideMedia = slideVideo ?: slideImg ?: continue
                    slides.add(
                        ExtractedSlide(
                            mediaUrl = slideMedia,
                            thumbnailUrl = slideImg,
                            isVideo = slideVideo != null
                        )
                    )
                }
            }

            if (slides.isEmpty()) {
                val videoUrl = pickBestVideoVersion(node)
                val imgUrl = pickBestImageCandidate(node)
                val singleMedia = videoUrl ?: imgUrl
                if (singleMedia != null) {
                    slides.add(
                        ExtractedSlide(
                            mediaUrl = singleMedia,
                            thumbnailUrl = imgUrl,
                            isVideo = videoUrl != null
                        )
                    )
                }
            }

            val firstSlide = slides.firstOrNull()
            val finalMedia = firstSlide?.mediaUrl
            val thumbUrl = firstSlide?.thumbnailUrl ?: pickBestImageCandidate(node)
            if (finalMedia == null && caption.isBlank() && author.isBlank()) return null

            return ExtractedMedia(
                mediaUrl = finalMedia,
                thumbnailUrl = thumbUrl,
                caption = caption.trim(),
                authorUsername = author.trim(),
                isVideo = firstSlide?.isVideo == true,
                slides = slides
            )
        }

        private fun pickBestVideoVersion(node: JSONObject): String? {
            val versions = node.optJSONArray("video_versions") ?: return node.optString("video_url")
                .takeIf { it.startsWith("http") }
            if (versions.length() == 0) return null

            // Prefer progressive HD mp4 (type 101) or largest pixel area, falling back to index 0
            var bestUrl: String? = null
            var bestScore = -1L
            for (i in 0 until versions.length()) {
                val v = versions.optJSONObject(i) ?: continue
                val url = v.optString("url").takeIf { it.startsWith("http") } ?: continue
                val type = v.optInt("type", 0)
                val w = v.optLong("width", 0L)
                val h = v.optLong("height", 0L)
                val score = when {
                    type == 101 -> 10_000_000_000L + (w * h)
                    w > 0 && h > 0 -> w * h
                    else -> (versions.length() - i).toLong()
                }
                if (score > bestScore) {
                    bestScore = score
                    bestUrl = url
                }
            }
            return bestUrl
        }

        private fun pickBestImageCandidate(node: JSONObject): String? {
            val candidates = node.optJSONObject("image_versions2")?.optJSONArray("candidates")
            if (candidates != null && candidates.length() > 0) {
                var bestUrl: String? = null
                var bestArea = -1L
                for (i in 0 until candidates.length()) {
                    val c = candidates.optJSONObject(i) ?: continue
                    val url = c.optString("url").takeIf { it.startsWith("http") } ?: continue
                    val area = c.optLong("width", 0L) * c.optLong("height", 0L)
                    if (bestUrl == null || area > bestArea) {
                        bestArea = area
                        bestUrl = url
                    }
                }
                if (bestUrl != null) return bestUrl
            }
            return node.optString("display_uri").takeIf { it.startsWith("http") }
                ?: node.optString("display_url").takeIf { it.startsWith("http") }
        }

        /** Pure parser for Instagram embed/canonical HTML (unit-testable without network). */
        fun parseHtmlForMedia(html: String): ExtractedMedia {
            var videoUrl: String? = null
            var imageUrl: String? = null
            var caption = ""
            var author = ""

            val videoJsonMatch = Regex(""""video_url"\s*:\s*"(https?:[^"]+)"""").find(html)
            if (videoJsonMatch != null) {
                videoUrl = unescapeJsonUrl(videoJsonMatch.groupValues[1])
            }
            if (videoUrl == null) {
                val playbackMatch =
                    Regex(""""video_versions"\s*:\s*\[\s*\{[^}]*"url"\s*:\s*"(https?:[^"]+)"""").find(html)
                if (playbackMatch != null) {
                    videoUrl = unescapeJsonUrl(playbackMatch.groupValues[1])
                }
            }
            if (videoUrl == null) {
                val videoTag =
                    Regex("""<video[^>]+src=["'](https?://[^"']+)["']""", RegexOption.IGNORE_CASE).find(html)
                        ?: Regex("""<source[^>]+src=["'](https?://[^"']+)["']""", RegexOption.IGNORE_CASE).find(html)
                if (videoTag != null) {
                    videoUrl = decodeHtmlEntities(videoTag.groupValues[1])
                }
            }
            if (videoUrl == null) {
                videoUrl = findMetaContent(html, "og:video")
                    ?: findMetaContent(html, "og:video:secure_url")
            }

            val displayJsonMatch = Regex(""""display_url"\s*:\s*"(https?:[^"]+)"""").find(html)
            if (displayJsonMatch != null) {
                imageUrl = unescapeJsonUrl(displayJsonMatch.groupValues[1])
            }
            if (imageUrl == null) {
                val embedImg = Regex(
                    """<img[^>]+class=["'][^"']*EmbeddedMediaImage[^"']*["'][^>]+src=["'](https?://[^"']+)["']""",
                    RegexOption.IGNORE_CASE
                ).find(html)
                if (embedImg != null) {
                    imageUrl = decodeHtmlEntities(embedImg.groupValues[1])
                }
            }
            if (imageUrl == null) {
                imageUrl = findMetaContent(html, "og:image")
            }

            val ownerMatch = Regex(""""username"\s*:\s*"([A-Za-z0-9._]+)"""").find(html)
                ?: Regex("""class=["']UsernameText["'][^>]*>([^<]+)<""").find(html)
            if (ownerMatch != null) {
                author = ownerMatch.groupValues[1].trim().removePrefix("@")
            }

            val captionJson =
                Regex(""""edge_media_to_caption"\s*:\s*\{"edges"\s*:\s*\[\s*\{"node"\s*:\s*\{"text"\s*:\s*"((?:[^"\\]|\\.)*)"""").find(
                    html
                )
            if (captionJson != null) {
                caption = runCatching {
                    JSONObject("""{"t":"${captionJson.groupValues[1]}"}""").getString("t")
                }.getOrDefault(captionJson.groupValues[1])
            }
            if (caption.isBlank()) {
                val ogDesc = findMetaContent(html, "og:description")
                    ?: findMetaContent(html, "og:title")
                if (!ogDesc.isNullOrBlank()) {
                    caption = ogDesc
                }
            }

            val finalMedia = videoUrl ?: imageUrl
            return ExtractedMedia(
                mediaUrl = finalMedia,
                thumbnailUrl = imageUrl,
                caption = caption.trim(),
                authorUsername = author,
                isVideo = videoUrl != null
            )
        }

        private fun findMetaContent(html: String, property: String): String? {
            val escaped = Regex.escape(property)
            val pattern1 = Regex(
                """<meta[^>]+(?:property|name)=["']$escaped["'][^>]+content=["']([^"']+)["']""",
                RegexOption.IGNORE_CASE
            )
            val pattern2 = Regex(
                """<meta[^>]+content=["']([^"']+)["'][^>]+(?:property|name)=["']$escaped["']""",
                RegexOption.IGNORE_CASE
            )
            val raw = pattern1.find(html)?.groupValues?.get(1)
                ?: pattern2.find(html)?.groupValues?.get(1)
            return raw?.let { decodeHtmlEntities(it) }?.takeIf { it.isNotBlank() }
        }
    }

    private data class OEmbedMeta(
        val mediaPk: String? = null,
        val thumbnailUrl: String? = null,
        val caption: String = "",
        val authorUsername: String = ""
    )

    fun extract(
        url: String,
        shortcodeHint: String? = null,
        customResolverUrl: String = "",
        instagramCookie: String = "",
        youtubeMaxHeight: Int = 720
    ): ExtractedMedia {
        val parsed = InstagramUrlParser.parse(url)

        // Strategy 1: Direct media URL
        if (parsed?.isDirectMedia == true) {
            val isVid = InstagramUrlParser.isDirectVideoUrl(url)
            return ExtractedMedia(
                mediaUrl = url,
                thumbnailUrl = if (!isVid) url else null,
                isVideo = isVid,
                resolvedCanonicalUrl = url
            )
        }

        // Resolve Instagram /share/... shortlinks by following HTTP redirect
        var workingUrl = parsed?.canonicalUrl ?: url
        var shortcode = shortcodeHint ?: parsed?.shortcode
        if (workingUrl.contains("/share/")) {
            val redirected = resolveRedirect(workingUrl)
            if (redirected != null) {
                val reParsed = InstagramUrlParser.parse(redirected)
                if (reParsed != null) {
                    workingUrl = reParsed.canonicalUrl
                    shortcode = reParsed.shortcode ?: shortcode
                }
            }
        }

        var bestThumb: String? = null
        var bestCaption = ""
        var bestAuthor = ""

        // Strategy 2: Optional custom Cobalt / Resolver endpoint configured in Settings
        if (customResolverUrl.isNotBlank()) {
            val resolved = tryCustomResolver(customResolverUrl, workingUrl)
            if (resolved != null && !resolved.mediaUrl.isNullOrBlank()) {
                return resolved.copy(
                    resolvedCanonicalUrl = workingUrl,
                    resolvedShortcode = shortcode
                )
            }
        }

        // Strategy 2.5: YouTube videos & Shorts (via YouTube InnerTube API)
        if (parsed?.isYouTube == true) {
            val ytId = shortcode ?: parsed.shortcode
            if (!ytId.isNullOrBlank()) {
                return YouTubeMediaExtractor(client).extract(ytId, workingUrl, youtubeMaxHeight)
            }
        }

        // Strategy 2.6: X / Twitter videos, GIFs & photos (Syndication + FxTwitter fallback)
        if (parsed?.isTwitter == true) {
            val tweetId = shortcode ?: parsed.shortcode
            if (!tweetId.isNullOrBlank()) {
                return XMediaExtractor(client).extract(tweetId, workingUrl)
            }
        }

        // Strategy 3: Instagram Relay GraphQL API (`PolarisLoggedOutDesktopWWWPostRootContentQuery`)
        // Works directly without login for public Reels, videos, photos & carousels!
        var mediaPk = shortcode?.let { shortcodeToMediaId(it) }
        val oembedMeta = fetchOEmbed(workingUrl)
        if (oembedMeta != null) {
            if (!oembedMeta.mediaPk.isNullOrBlank()) mediaPk = oembedMeta.mediaPk
            if (!oembedMeta.thumbnailUrl.isNullOrBlank()) bestThumb = oembedMeta.thumbnailUrl
            if (oembedMeta.caption.isNotBlank()) bestCaption = oembedMeta.caption
            if (oembedMeta.authorUsername.isNotBlank()) bestAuthor = oembedMeta.authorUsername
        }

        if (!mediaPk.isNullOrBlank()) {
            val gqlResult = queryPolarisLoggedOutGraphQl(
                mediaPk = mediaPk,
                refererUrl = workingUrl,
                lsd = DEFAULT_LSD,
                cookie = instagramCookie
            )
            if (gqlResult != null && !gqlResult.mediaUrl.isNullOrBlank()) {
                return gqlResult.copy(
                    thumbnailUrl = gqlResult.thumbnailUrl ?: bestThumb,
                    caption = gqlResult.caption.ifBlank { bestCaption },
                    authorUsername = gqlResult.authorUsername.ifBlank { bestAuthor },
                    resolvedCanonicalUrl = workingUrl,
                    resolvedShortcode = shortcode
                )
            }

            // Retry once with fresh LSD token scraped from the canonical page if static LSD was rejected
            val pageHtml = fetchText(workingUrl, DESKTOP_UA, instagramCookie)
            val freshLsd = pageHtml?.let {
                Regex(""""LSD",\[\],\{"token":"([^"]+)"\}""").find(it)?.groupValues?.get(1)
            }
            if (!freshLsd.isNullOrBlank() && freshLsd != DEFAULT_LSD) {
                val retryResult = queryPolarisLoggedOutGraphQl(
                    mediaPk = mediaPk,
                    refererUrl = workingUrl,
                    lsd = freshLsd,
                    cookie = instagramCookie
                )
                if (retryResult != null && !retryResult.mediaUrl.isNullOrBlank()) {
                    return retryResult.copy(
                        thumbnailUrl = retryResult.thumbnailUrl ?: bestThumb,
                        caption = retryResult.caption.ifBlank { bestCaption },
                        authorUsername = retryResult.authorUsername.ifBlank { bestAuthor },
                        resolvedCanonicalUrl = workingUrl,
                        resolvedShortcode = shortcode
                    )
                }
            }
        }

        // Strategy 4: Instagram web JSON endpoint (especially useful if user provided session cookie)
        if (!shortcode.isNullOrBlank()) {
            val jsonUrl = "https://www.instagram.com/p/$shortcode/?__a=1&__d=dis"
            val jsonText = fetchText(
                url = jsonUrl,
                userAgent = MOBILE_UA,
                cookie = instagramCookie,
                extraHeaders = mapOf(
                    "X-IG-App-ID" to IG_APP_ID,
                    "Accept" to "application/json"
                )
            )
            if (!jsonText.isNullOrBlank() && jsonText.trimStart().startsWith("{")) {
                val parsedJson = parsePolarisGraphQlJson(jsonText)
                if (parsedJson != null && !parsedJson.mediaUrl.isNullOrBlank()) {
                    return parsedJson.copy(
                        thumbnailUrl = parsedJson.thumbnailUrl ?: bestThumb,
                        caption = parsedJson.caption.ifBlank { bestCaption },
                        authorUsername = parsedJson.authorUsername.ifBlank { bestAuthor },
                        resolvedCanonicalUrl = workingUrl,
                        resolvedShortcode = shortcode
                    )
                }
            }
        }

        // Strategy 5: Embed & canonical HTML OpenGraph fallback
        val candidatePages = buildList {
            if (!shortcode.isNullOrBlank()) {
                add("https://www.instagram.com/reel/$shortcode/embed/captioned/")
                add("https://www.instagram.com/p/$shortcode/embed/captioned/")
            }
            add(workingUrl)
        }
        var bestImageFallback: ExtractedMedia? = null
        for (pageUrl in candidatePages) {
            val html = fetchText(pageUrl, MOBILE_UA, instagramCookie) ?: continue
            val extracted = parseHtmlForMedia(html)
            if (bestThumb == null && !extracted.thumbnailUrl.isNullOrBlank()) bestThumb = extracted.thumbnailUrl
            if (bestCaption.isBlank() && extracted.caption.isNotBlank()) bestCaption = extracted.caption
            if (bestAuthor.isBlank() && extracted.authorUsername.isNotBlank()) bestAuthor = extracted.authorUsername
            if (!extracted.mediaUrl.isNullOrBlank()) {
                val withSlide = extracted.copy(
                    thumbnailUrl = extracted.thumbnailUrl ?: bestThumb,
                    caption = extracted.caption.ifBlank { bestCaption },
                    authorUsername = extracted.authorUsername.ifBlank { bestAuthor },
                    resolvedCanonicalUrl = workingUrl,
                    resolvedShortcode = shortcode,
                    slides = extracted.slides.ifEmpty {
                        listOf(ExtractedSlide(extracted.mediaUrl, extracted.thumbnailUrl ?: bestThumb, extracted.isVideo))
                    }
                )
                if (extracted.isVideo) {
                    return withSlide
                } else if (bestImageFallback == null) {
                    bestImageFallback = withSlide
                }
            }
        }

        if (bestImageFallback != null) {
            return bestImageFallback
        }

        if (!bestThumb.isNullOrBlank() && parsed?.postType == ir.khs.save.data.PostType.POST) {
            return ExtractedMedia(
                mediaUrl = bestThumb,
                thumbnailUrl = bestThumb,
                caption = bestCaption,
                authorUsername = bestAuthor,
                isVideo = false,
                resolvedCanonicalUrl = workingUrl,
                resolvedShortcode = shortcode,
                slides = listOf(ExtractedSlide(bestThumb, bestThumb, isVideo = false))
            )
        }

        return ExtractedMedia(
            mediaUrl = null,
            thumbnailUrl = bestThumb,
            caption = bestCaption,
            authorUsername = bestAuthor,
            resolvedCanonicalUrl = workingUrl,
            resolvedShortcode = shortcode,
            failureHint = "دسترسی به فایل رسانه از اینستاگرام ممکن نشد (پست خصوصی، قطع بودن VPN یا محدودیت موقت). وضعیت اینترنت/VPN را بررسی کرده و دوباره تلاش کنید."
        )
    }

    private fun queryPolarisLoggedOutGraphQl(
        mediaPk: String,
        refererUrl: String,
        lsd: String,
        cookie: String
    ): ExtractedMedia? {
        return runCatching {
            val variables = JSONObject().put("media_id", mediaPk).toString()
            val formBody = FormBody.Builder()
                .add("av", "0")
                .add("__d", "www")
                .add("__user", "0")
                .add("__a", "1")
                .add("lsd", lsd)
                .add("fb_api_caller_class", "RelayModern")
                .add("fb_api_req_friendly_name", POLARIS_LOGGED_OUT_FRIENDLY)
                .add("server_timestamps", "true")
                .add("variables", variables)
                .add("doc_id", POLARIS_LOGGED_OUT_DOC_ID)
                .build()

            val reqBuilder = Request.Builder()
                .url("https://www.instagram.com/api/graphql")
                .post(formBody)
                .header("User-Agent", DESKTOP_UA)
                .header("Accept", "*/*")
                .header("Accept-Language", "en-US,en;q=0.9")
                .header("X-IG-App-ID", IG_APP_ID)
                .header("X-FB-LSD", lsd)
                .header("X-ASBD-ID", IG_ASBD_ID)
                .header("X-FB-Friendly-Name", POLARIS_LOGGED_OUT_FRIENDLY)
                .header("Sec-Fetch-Site", "same-origin")
                .header("Sec-Fetch-Mode", "cors")
                .header("Sec-Fetch-Dest", "empty")
                .header("Origin", "https://www.instagram.com")
                .header("Referer", refererUrl)

            if (cookie.isNotBlank()) {
                reqBuilder.header("Cookie", cookie)
                val csrf = Regex("""csrftoken=([^;\s]+)""").find(cookie)?.groupValues?.get(1)
                if (!csrf.isNullOrBlank()) {
                    reqBuilder.header("X-CSRFToken", csrf)
                }
            }

            client.newCall(reqBuilder.build()).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                val raw = resp.body?.string().orEmpty()
                parsePolarisGraphQlJson(raw)
            }
        }.getOrNull()
    }

    private fun fetchOEmbed(canonicalUrl: String): OEmbedMeta? {
        return runCatching {
            val encoded = java.net.URLEncoder.encode(canonicalUrl, "UTF-8")
            val req = Request.Builder()
                .url("https://www.instagram.com/api/v1/oembed/?url=$encoded")
                .header("User-Agent", DESKTOP_UA)
                .header("X-IG-App-ID", IG_APP_ID)
                .header("Accept", "application/json")
                .build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                val raw = resp.body?.string().orEmpty()
                if (!raw.trimStart().startsWith("{")) return@use null
                val obj = JSONObject(raw)
                val mediaIdFull = obj.optString("media_id", "")
                val pk = mediaIdFull.substringBefore("_").takeIf { it.all(Char::isDigit) && it.isNotEmpty() }
                OEmbedMeta(
                    mediaPk = pk,
                    thumbnailUrl = obj.optString("thumbnail_url").takeIf { it.startsWith("http") },
                    caption = obj.optString("title", "").trim(),
                    authorUsername = obj.optString("author_name", "").trim()
                )
            }
        }.getOrNull()
    }

    private fun tryCustomResolver(endpoint: String, targetUrl: String): ExtractedMedia? {
        return runCatching {
            val bodyJson = JSONObject().apply {
                put("url", targetUrl)
                put("videoQuality", "1080")
            }.toString()
            val req = Request.Builder()
                .url(endpoint)
                .header("Accept", "application/json")
                .header("Content-Type", "application/json")
                .header("User-Agent", "KhsSave/1.0")
                .post(bodyJson.toRequestBody("application/json".toMediaType()))
                .build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                val raw = resp.body?.string().orEmpty()
                val obj = JSONObject(raw)
                val direct = obj.optString("url").ifBlank {
                    obj.optString("video_url").ifBlank {
                        obj.optString("media_url")
                    }
                }
                val pickerUrl = if (direct.isBlank() && obj.has("picker")) {
                    obj.optJSONArray("picker")?.optJSONObject(0)?.optString("url").orEmpty()
                } else {
                    ""
                }
                val mediaUrl = direct.ifBlank { pickerUrl }.takeIf { it.startsWith("http") }
                val thumb = obj.optString("thumbnail").takeIf { it.startsWith("http") }
                val title = obj.optString("title", "")
                if (mediaUrl != null) {
                    ExtractedMedia(
                        mediaUrl = mediaUrl,
                        thumbnailUrl = thumb,
                        caption = title,
                        isVideo = !mediaUrl.endsWith(".jpg", true) && !mediaUrl.endsWith(".webp", true)
                    )
                } else null
            }
        }.getOrNull()
    }

    private fun resolveRedirect(url: String): String? = runCatching {
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", DESKTOP_UA)
            .header("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
            .build()
        client.newCall(req).execute().use { resp ->
            resp.request.url.toString()
        }
    }.getOrNull()

    private fun fetchText(
        url: String,
        userAgent: String,
        cookie: String,
        extraHeaders: Map<String, String> = emptyMap()
    ): String? = runCatching {
        val builder = Request.Builder()
            .url(url)
            .header("User-Agent", userAgent)
            .header("Accept-Language", "en-US,en;q=0.9,fa;q=0.8")
        if (cookie.isNotBlank()) {
            builder.header("Cookie", cookie)
        }
        extraHeaders.forEach { (k, v) -> builder.header(k, v) }
        client.newCall(builder.build()).execute().use { resp ->
            if (!resp.isSuccessful) return@use null
            resp.body?.string()
        }
    }.getOrNull()
}
