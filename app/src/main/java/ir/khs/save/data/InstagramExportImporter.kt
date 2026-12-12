package ir.khs.save.data

import ir.khs.save.media.InstagramUrlParser
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

data class ImportedCollection(
    val name: String,
    val colorKey: String,
    val isDefaultBucket: Boolean = false,
    val items: List<ImportedItem>
)

data class ImportedItem(
    val originalUrl: String,
    val canonicalUrl: String,
    val shortcode: String?,
    val postType: PostType,
    val title: String,
    val caption: String,
    val authorUsername: String,
    val isVideo: Boolean,
    val savedAt: Long
)

data class ImportParseResult(
    val collections: List<ImportedCollection>,
    val totalItems: Int
)

/**
 * Parses Instagram saved collections exports from:
 * 1. Muse / custom HTML exports containing `var COLLECTIONS = [...]`
 * 2. Official Meta/Instagram Data Export JSON (`saved_collections.json` / `saved_posts.json`)
 * 3. Generic HTML files containing Instagram/YouTube `<a href="...">` links
 */
object InstagramExportImporter {

    private val pastelCycle = listOf("mint", "butter", "sky", "lilac", "neutral", "dark")

    fun isNativeKhsBackup(rawText: String): Boolean {
        val trimmed = rawText.trimStart()
        if (!trimmed.startsWith("{")) return false
        return runCatching {
            val obj = JSONObject(trimmed)
            obj.optString("app").startsWith("KhsSave", ignoreCase = true) && obj.has("items")
        }.getOrDefault(false)
    }

    fun parseExport(rawText: String): ImportParseResult {
        // Strategy 1: Muse HTML export with `var COLLECTIONS = [...]`
        val museJson = extractJsArrayAfterVar(rawText, "COLLECTIONS")
        if (museJson != null) {
            val parsed = parseMuseCollectionsJson(museJson)
            if (parsed.collections.isNotEmpty() || parsed.totalItems > 0) return parsed
        }

        // Strategy 2: Official Instagram JSON export (`saved_saved_media` / `saved_saved_collections`)
        val trimmed = rawText.trimStart()
        if (trimmed.startsWith("{") || trimmed.startsWith("[")) {
            val metaParsed = parseOfficialInstagramJson(trimmed)
            if (metaParsed != null && metaParsed.totalItems > 0) return metaParsed
        }

        // Strategy 3: Fallback generic HTML link extractor (Instagram / YouTube links)
        return parseGenericHtmlLinks(rawText)
    }

    internal fun extractJsArrayAfterVar(html: String, varName: String): String? {
        val regex = Regex("""(?:var|let|const)\s+$varName\s*=\s*\[""")
        val m = regex.find(html) ?: return null
        val startBracket = html.indexOf('[', m.range.first)
        if (startBracket < 0) return null

        var depth = 0
        var inString = false
        var escape = false
        for (i in startBracket until html.length) {
            val ch = html[i]
            if (escape) {
                escape = false
                continue
            }
            if (ch == '\\' && inString) {
                escape = true
                continue
            }
            if (ch == '"') {
                inString = !inString
                continue
            }
            if (!inString) {
                if (ch == '[') depth++
                else if (ch == ']') {
                    depth--
                    if (depth == 0) {
                        return html.substring(startBracket, i + 1)
                    }
                }
            }
        }
        return null
    }

    private fun parseMuseCollectionsJson(jsonArrayStr: String): ImportParseResult {
        val arr = JSONArray(jsonArrayStr)
        val personalRaw = mutableListOf<JSONObject>()
        val autoRaw = mutableListOf<JSONObject>()

        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val id = obj.optString("id", "")
            val privacy = obj.optString("privacy", "").lowercase()
            if (privacy == "auto" || id.equals("ALL_MEDIA_AUTO_COLLECTION", ignoreCase = true)) {
                autoRaw.add(obj)
            } else {
                personalRaw.add(obj)
            }
        }

        val assignedCanonicalUrls = mutableSetOf<String>()
        val outCollections = mutableListOf<ImportedCollection>()
        var colorIdx = 0

        // 1. Import all personal/collaborative collections first
        for (colObj in personalRaw) {
            val name = colObj.optString("name", "").trim()
            if (name.isEmpty()) continue
            val itemsArr = colObj.optJSONArray("items") ?: JSONArray()
            val seenInThisCol = mutableSetOf<String>()
            val importedItems = mutableListOf<ImportedItem>()

            for (j in 0 until itemsArr.length()) {
                val itemObj = itemsArr.optJSONObject(j) ?: continue
                val converted = convertMuseItem(itemObj) ?: continue
                if (seenInThisCol.add(converted.canonicalUrl)) {
                    importedItems.add(converted)
                    assignedCanonicalUrls.add(converted.canonicalUrl)
                }
            }

            outCollections.add(
                ImportedCollection(
                    name = name,
                    colorKey = pastelCycle[colorIdx % pastelCycle.size],
                    isDefaultBucket = false,
                    items = importedItems
                )
            )
            colorIdx++
        }

        // 2. Import remaining uncategorized items from "همه سیوها" (ALL_MEDIA_AUTO_COLLECTION)
        //    into the default bucket WITHOUT duplicating items already inside personal collections
        val uncategorized = mutableListOf<ImportedItem>()
        for (autoObj in autoRaw) {
            val itemsArr = autoObj.optJSONArray("items") ?: JSONArray()
            for (j in 0 until itemsArr.length()) {
                val itemObj = itemsArr.optJSONObject(j) ?: continue
                val converted = convertMuseItem(itemObj) ?: continue
                if (assignedCanonicalUrls.add(converted.canonicalUrl)) {
                    uncategorized.add(converted)
                }
            }
        }

        if (uncategorized.isNotEmpty()) {
            outCollections.add(
                ImportedCollection(
                    name = "ذخیره‌های عمومی",
                    colorKey = "mint",
                    isDefaultBucket = true,
                    items = uncategorized
                )
            )
        }

        val total = outCollections.sumOf { it.items.size }
        return ImportParseResult(collections = outCollections, totalItems = total)
    }

    private fun convertMuseItem(obj: JSONObject): ImportedItem? {
        val rawUrl = obj.optString("url", "").trim()
        if (rawUrl.isEmpty()) return null
        val parsed = InstagramUrlParser.parse(rawUrl) ?: return null

        val typeHint = obj.optString("t", "").lowercase()
        val postType = when (typeHint) {
            "reel" -> PostType.REEL
            "post" -> PostType.POST
            "video", "tv", "igtv" -> PostType.TV
            "story" -> PostType.STORY
            else -> parsed.postType
        }
        val author = obj.optString("u", "").trim().removePrefix("@")
        val caption = cleanBiDiMarkers(obj.optString("cap", "").trim())
        val savedAt = parseIsoDateMs(obj.optString("date", "")) ?: System.currentTimeMillis()
        val isVideo = postType == PostType.REEL || postType == PostType.TV || postType.isYouTube

        return ImportedItem(
            originalUrl = parsed.originalUrl,
            canonicalUrl = parsed.canonicalUrl,
            shortcode = parsed.shortcode,
            postType = postType,
            title = "",
            caption = caption,
            authorUsername = author,
            isVideo = isVideo,
            savedAt = savedAt
        )
    }

    private fun parseOfficialInstagramJson(rawJson: String): ImportParseResult? {
        return runCatching {
            val root = JSONObject(rawJson)
            val cols = mutableListOf<ImportedCollection>()
            val seenUrls = mutableSetOf<String>()
            var colorIdx = 0

            // Format A: saved_collections.json (`saved_saved_collections`)
            val colArr = root.optJSONArray("saved_saved_collections")
            if (colArr != null) {
                var currentName = "ذخیره‌های عمومی"
                var currentItems = mutableListOf<ImportedItem>()
                fun flush() {
                    if (currentItems.isNotEmpty()) {
                        cols.add(
                            ImportedCollection(
                                name = currentName,
                                colorKey = pastelCycle[colorIdx++ % pastelCycle.size],
                                isDefaultBucket = currentName == "ذخیره‌های عمومی",
                                items = currentItems.toList()
                            )
                        )
                        currentItems = mutableListOf()
                    }
                }
                for (i in 0 until colArr.length()) {
                    val entry = colArr.optJSONObject(i) ?: continue
                    val title = entry.optString("title", "")
                    val smd = entry.optJSONObject("string_map_data") ?: continue
                    if (title.equals("Collection", ignoreCase = true) && smd.has("Name")) {
                        flush()
                        currentName = smd.optJSONObject("Name")?.optString("value")?.trim()
                            ?.ifBlank { "ذخیره‌های عمومی" } ?: "ذخیره‌های عمومی"
                    } else if (smd.has("Name")) {
                        val nameObj = smd.optJSONObject("Name") ?: continue
                        val href = nameObj.optString("href", "")
                        val parsed = InstagramUrlParser.parse(href) ?: continue
                        if (!seenUrls.add(parsed.canonicalUrl)) continue
                        val tsSec = smd.optJSONObject("Added Time")?.optLong("timestamp", 0L) ?: 0L
                        val author = nameObj.optString("value", "").trim().removePrefix("@")
                        currentItems.add(
                            ImportedItem(
                                originalUrl = parsed.originalUrl,
                                canonicalUrl = parsed.canonicalUrl,
                                shortcode = parsed.shortcode,
                                postType = parsed.postType,
                                title = "",
                                caption = "",
                                authorUsername = author,
                                isVideo = parsed.postType == PostType.REEL || parsed.postType == PostType.TV,
                                savedAt = if (tsSec > 0L) tsSec * 1000L else System.currentTimeMillis()
                            )
                        )
                    }
                }
                flush()
            }

            // Format B: saved_posts.json (`saved_saved_media`)
            val mediaArr = root.optJSONArray("saved_saved_media")
            if (mediaArr != null) {
                val items = mutableListOf<ImportedItem>()
                for (i in 0 until mediaArr.length()) {
                    val entry = mediaArr.optJSONObject(i) ?: continue
                    val author = entry.optString("title", "").trim().removePrefix("@")
                    val savedOn = entry.optJSONObject("string_map_data")?.optJSONObject("Saved on") ?: continue
                    val href = savedOn.optString("href", "")
                    val parsed = InstagramUrlParser.parse(href) ?: continue
                    if (!seenUrls.add(parsed.canonicalUrl)) continue
                    val tsSec = savedOn.optLong("timestamp", 0L)
                    items.add(
                        ImportedItem(
                            originalUrl = parsed.originalUrl,
                            canonicalUrl = parsed.canonicalUrl,
                            shortcode = parsed.shortcode,
                            postType = parsed.postType,
                            title = "",
                            caption = "",
                            authorUsername = author,
                            isVideo = parsed.postType == PostType.REEL || parsed.postType == PostType.TV,
                            savedAt = if (tsSec > 0L) tsSec * 1000L else System.currentTimeMillis()
                        )
                    )
                }
                if (items.isNotEmpty()) {
                    cols.add(
                        ImportedCollection(
                            name = "ذخیره‌های عمومی",
                            colorKey = "mint",
                            isDefaultBucket = true,
                            items = items
                        )
                    )
                }
            }

            if (cols.isEmpty()) null else ImportParseResult(cols, cols.sumOf { it.items.size })
        }.getOrNull()
    }

    private fun parseGenericHtmlLinks(html: String): ImportParseResult {
        val linkRegex = Regex(
            """https?://(?:www\.|m\.)?(?:instagram\.com/(?:reel|reels|p|tv|stories)/[A-Za-z0-9_\-]+/?|youtu\.be/[A-Za-z0-9_\-]{11}|youtube\.com/(?:watch\?v=|shorts/)[A-Za-z0-9_\-]{11})""",
            RegexOption.IGNORE_CASE
        )
        val seen = mutableSetOf<String>()
        val items = mutableListOf<ImportedItem>()
        for (m in linkRegex.findAll(html)) {
            val parsed = InstagramUrlParser.parse(m.value) ?: continue
            if (!seen.add(parsed.canonicalUrl)) continue
            items.add(
                ImportedItem(
                    originalUrl = parsed.originalUrl,
                    canonicalUrl = parsed.canonicalUrl,
                    shortcode = parsed.shortcode,
                    postType = parsed.postType,
                    title = "",
                    caption = "",
                    authorUsername = "",
                    isVideo = parsed.postType == PostType.REEL || parsed.postType == PostType.TV || parsed.postType.isYouTube,
                    savedAt = System.currentTimeMillis()
                )
            )
        }
        val cols = if (items.isEmpty()) emptyList() else listOf(
            ImportedCollection("ذخیره‌های عمومی", "mint", true, items)
        )
        return ImportParseResult(cols, items.size)
    }

    private fun parseIsoDateMs(raw: String): Long? {
        if (raw.isBlank()) return null
        return runCatching {
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            fmt.parse(raw.trim())?.time
        }.getOrNull()
    }

    private fun cleanBiDiMarkers(text: String): String =
        text.replace("\u2068", "").replace("\u2069", "").trim()
}
