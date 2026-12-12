package ir.khs.save.data

import android.os.Build
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.TimeUnit

data class AuthResult(
    val ok: Boolean,
    val username: String = "",
    val token: String = "",
    val error: String? = null
)

data class RemoteCollectionDto(
    val syncId: String,
    val name: String,
    val colorKey: String,
    val isDefault: Boolean,
    val createdAt: Long,
    val updatedAt: Long,
    val deletedAt: Long?
)

data class RemoteItemDto(
    val syncId: String,
    val collectionSyncId: String?,
    val originalUrl: String,
    val canonicalUrl: String,
    val shortcode: String?,
    val postType: String,
    val title: String,
    val caption: String,
    val authorUsername: String,
    val remoteThumbnailUrl: String?,
    val isVideo: Boolean,
    val savedAt: Long,
    val updatedAt: Long,
    val deletedAt: Long?,
    val pinnedAt: Long? = null
)

data class SyncResponse(
    val ok: Boolean,
    val serverTime: Long = 0L,
    val collections: List<RemoteCollectionDto> = emptyList(),
    val items: List<RemoteItemDto> = emptyList(),
    val unauthorized: Boolean = false,
    val error: String? = null
)

/**
 * REST client for the cPanel PHP sync server (default: https://save.aminkhs.com).
 * Calls `api.php?route=...` directly for maximum shared-hosting compatibility.
 */
class SyncApiClient(
    private val client: OkHttpClient = defaultClient()
) {
    companion object {
        private val JSON_MEDIA = "application/json; charset=utf-8".toMediaType()

        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(20, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .writeTimeout(30, TimeUnit.SECONDS)
            .build()

        internal fun normalizeBaseUrl(raw: String): String {
            val trimmed = raw.trim().trimEnd('/')
            return when {
                trimmed.isEmpty() -> UserPreferences.DEFAULT_SYNC_SERVER_URL
                trimmed.startsWith("http://", true) || trimmed.startsWith("https://", true) -> trimmed
                else -> "https://$trimmed"
            }
        }

        internal fun parseSyncResponse(rawJson: String, httpCode: Int): SyncResponse {
            if (httpCode == 401) {
                return SyncResponse(ok = false, unauthorized = true, error = "نشست کاربری منقضی شده است")
            }
            val root = runCatching { JSONObject(rawJson) }.getOrNull()
                ?: return SyncResponse(ok = false, error = "پاسخ نامعتبر از سرور (کد $httpCode)")
            if (!root.optBoolean("ok", false)) {
                return SyncResponse(
                    ok = false,
                    unauthorized = httpCode == 401,
                    error = root.optString("error", "خطای سرور (کد $httpCode)")
                )
            }
            val serverTime = root.optLong("serverTime", System.currentTimeMillis())

            val cols = mutableListOf<RemoteCollectionDto>()
            val colsArr = root.optJSONArray("collections") ?: JSONArray()
            for (i in 0 until colsArr.length()) {
                val c = colsArr.optJSONObject(i) ?: continue
                val syncId = c.optString("syncId")
                if (syncId.isBlank()) continue
                cols.add(
                    RemoteCollectionDto(
                        syncId = syncId,
                        name = c.optString("name", "کالکشن"),
                        colorKey = c.optString("colorKey", "mint"),
                        isDefault = c.optBoolean("isDefault", false),
                        createdAt = c.optLong("createdAt", serverTime),
                        updatedAt = c.optLong("updatedAt", serverTime),
                        deletedAt = if (c.isNull("deletedAt")) null else c.optLong("deletedAt")
                    )
                )
            }

            val items = mutableListOf<RemoteItemDto>()
            val itemsArr = root.optJSONArray("items") ?: JSONArray()
            for (i in 0 until itemsArr.length()) {
                val obj = itemsArr.optJSONObject(i) ?: continue
                val syncId = obj.optString("syncId")
                val canonical = obj.optString("canonicalUrl")
                if (syncId.isBlank() || canonical.isBlank()) continue
                items.add(
                    RemoteItemDto(
                        syncId = syncId,
                        collectionSyncId = if (obj.isNull("collectionSyncId")) null else obj.optString("collectionSyncId").takeIf { it.isNotBlank() },
                        originalUrl = obj.optString("originalUrl", canonical),
                        canonicalUrl = canonical,
                        shortcode = if (obj.isNull("shortcode")) null else obj.optString("shortcode").takeIf { it.isNotBlank() },
                        postType = obj.optString("postType", PostType.REEL.name),
                        title = obj.optString("title", ""),
                        caption = obj.optString("caption", ""),
                        authorUsername = obj.optString("authorUsername", ""),
                        remoteThumbnailUrl = if (obj.isNull("remoteThumbnailUrl")) null else obj.optString("remoteThumbnailUrl").takeIf { it.isNotBlank() },
                        isVideo = obj.optBoolean("isVideo", true),
                        savedAt = obj.optLong("savedAt", serverTime),
                        updatedAt = obj.optLong("updatedAt", serverTime),
                        deletedAt = if (obj.isNull("deletedAt")) null else obj.optLong("deletedAt"),
                        pinnedAt = if (obj.isNull("pinnedAt")) null else obj.optLong("pinnedAt")
                    )
                )
            }

            return SyncResponse(
                ok = true,
                serverTime = serverTime,
                collections = cols,
                items = items
            )
        }
    }

    private fun endpoint(serverUrl: String, route: String): String =
        "${normalizeBaseUrl(serverUrl)}/api.php?route=$route"

    private fun deviceLabel(): String = "Android ${Build.MANUFACTURER} ${Build.MODEL}".take(80)

    fun login(serverUrl: String, username: String, password: String): AuthResult {
        return authCall(
            serverUrl = serverUrl,
            route = "login",
            payload = JSONObject().apply {
                put("username", username.trim())
                put("password", password)
                put("deviceName", deviceLabel())
            }
        )
    }

    fun register(
        serverUrl: String,
        username: String,
        password: String,
        inviteCode: String = ""
    ): AuthResult {
        return authCall(
            serverUrl = serverUrl,
            route = "register",
            payload = JSONObject().apply {
                put("username", username.trim())
                put("password", password)
                put("inviteCode", inviteCode.trim())
                put("deviceName", deviceLabel())
            }
        )
    }

    fun logout(serverUrl: String, token: String) {
        runCatching {
            val req = Request.Builder()
                .url(endpoint(serverUrl, "logout"))
                .post("{}".toRequestBody(JSON_MEDIA))
                .header("Authorization", "Bearer $token")
                .header("X-Auth-Token", token)
                .build()
            client.newCall(req).execute().close()
        }
    }

    fun sync(
        serverUrl: String,
        token: String,
        lastSyncAt: Long,
        collections: List<RemoteCollectionDto>,
        items: List<RemoteItemDto>
    ): SyncResponse {
        return runCatching {
            val payload = JSONObject().apply {
                put("lastSyncAt", lastSyncAt)
                put("collections", JSONArray().apply {
                    collections.forEach { c ->
                        put(JSONObject().apply {
                            put("syncId", c.syncId)
                            put("name", c.name)
                            put("colorKey", c.colorKey)
                            put("isDefault", c.isDefault)
                            put("createdAt", c.createdAt)
                            put("updatedAt", c.updatedAt)
                            put("deletedAt", c.deletedAt ?: JSONObject.NULL)
                        })
                    }
                })
                put("items", JSONArray().apply {
                    items.forEach { i ->
                        put(JSONObject().apply {
                            put("syncId", i.syncId)
                            put("collectionSyncId", i.collectionSyncId ?: JSONObject.NULL)
                            put("originalUrl", i.originalUrl)
                            put("canonicalUrl", i.canonicalUrl)
                            put("shortcode", i.shortcode ?: JSONObject.NULL)
                            put("postType", i.postType)
                            put("title", i.title)
                            put("caption", i.caption)
                            put("authorUsername", i.authorUsername)
                            put("remoteThumbnailUrl", i.remoteThumbnailUrl ?: JSONObject.NULL)
                            put("isVideo", i.isVideo)
                            put("savedAt", i.savedAt)
                            put("updatedAt", i.updatedAt)
                            put("deletedAt", i.deletedAt ?: JSONObject.NULL)
                            put("pinnedAt", i.pinnedAt ?: JSONObject.NULL)
                        })
                    }
                })
            }

            val req = Request.Builder()
                .url(endpoint(serverUrl, "sync"))
                .post(payload.toString().toRequestBody(JSON_MEDIA))
                .header("Authorization", "Bearer $token")
                .header("X-Auth-Token", token)
                .header("Accept", "application/json")
                .build()

            client.newCall(req).execute().use { resp ->
                parseSyncResponse(resp.body?.string().orEmpty(), resp.code)
            }
        }.getOrElse { err ->
            SyncResponse(ok = false, error = "خطا در اتصال به سرور همگام‌سازی: ${err.localizedMessage ?: "بررسی اینترنت"}")
        }
    }

    private fun authCall(serverUrl: String, route: String, payload: JSONObject): AuthResult {
        return runCatching {
            val req = Request.Builder()
                .url(endpoint(serverUrl, route))
                .post(payload.toString().toRequestBody(JSON_MEDIA))
                .header("Accept", "application/json")
                .build()

            client.newCall(req).execute().use { resp ->
                val raw = resp.body?.string().orEmpty()
                val obj = runCatching { JSONObject(raw) }.getOrNull()
                    ?: return@use AuthResult(ok = false, error = "سرور پاسخ JSON معتبر نداد (کد ${resp.code})")
                if (!resp.isSuccessful || !obj.optBoolean("ok", false)) {
                    return@use AuthResult(
                        ok = false,
                        error = obj.optString("error", "خطا در ورود (کد ${resp.code})")
                    )
                }
                val token = obj.optString("token")
                val userObj = obj.optJSONObject("user")
                val user = userObj?.optString("username").orEmpty()
                if (token.isBlank() || user.isBlank()) {
                    AuthResult(ok = false, error = "اطلاعات نشست از سرور ناقص بود")
                } else {
                    AuthResult(ok = true, username = user, token = token)
                }
            }
        }.getOrElse { err ->
            AuthResult(ok = false, error = "امکان اتصال به سرور نیست: ${err.localizedMessage ?: "اتصال اینترنت را بررسی کنید"}")
        }
    }
}
