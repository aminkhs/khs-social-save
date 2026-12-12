package ir.khs.save.data

import android.content.Context
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

private val Context.dataStore by preferencesDataStore(name = "khs_save_prefs")

enum class AutoDownloadMode(val key: String, val labelFa: String, val subtitleFa: String) {
    OFF("off", "دستی (پیش‌فرض خاموش)", "در پنجره اشتراک‌گذاری خودت انتخاب می‌کنی دانلود شود یا نه"),
    WIFI("wifi", "خودکار روی وای‌فای", "وقتی به وای‌فای وصل هستی، گزینه دانلود آفلاین روشن است"),
    ALWAYS("always", "همیشه خودکار", "همیشه ویدیوها به محض ذخیره، برای تماشای آفلاین دانلود شوند");

    companion object {
        fun fromKey(key: String?): AutoDownloadMode =
            entries.firstOrNull { it.key == key } ?: OFF
    }
}

enum class YouTubeQuality(
    val height: Int,
    val badge: String,
    val labelFa: String,
    val downloadingLabelFa: String
) {
    P360(360, "360p", "360p (کم‌حجم)", "360p"),
    P720(720, "720p", "720p HD (پیش‌فرض)", "720p (پیش‌فرض)"),
    P1080(1080, "1080p", "1080p Full HD", "1080p Full HD");

    companion object {
        fun fromHeight(height: Int?): YouTubeQuality =
            entries.firstOrNull { it.height == height } ?: P720
    }
}

data class UserPreferences(
    val themeMode: String = "system", // system | light | dark
    val autoDownloadMode: AutoDownloadMode = AutoDownloadMode.OFF,
    val youtubeQuality: YouTubeQuality = YouTubeQuality.P720,
    val wifiOnlyDownloads: Boolean = false,
    val loopVideos: Boolean = true,
    val lastUsedCollectionId: Long = 0L,
    val customResolverUrl: String = "",
    val instagramCookie: String = "",
    // Optional Cloud Sync (app works 100% offline/without login when authToken is empty)
    val syncServerUrl: String = DEFAULT_SYNC_SERVER_URL,
    val authToken: String = "",
    val authUsername: String = "",
    val lastSyncAt: Long = 0L,
    val lastSyncStatus: String = ""
) {
    val isLoggedIn: Boolean get() = authToken.isNotBlank() && authUsername.isNotBlank()

    companion object {
        const val DEFAULT_SYNC_SERVER_URL = "https://save.aminkhs.com"
    }
}

class PreferencesStore(private val context: Context) {
    private object Keys {
        val THEME = stringPreferencesKey("theme_mode")
        val AUTO_DOWNLOAD = stringPreferencesKey("auto_download_mode")
        val YOUTUBE_QUALITY = intPreferencesKey("youtube_quality_height")
        val WIFI_ONLY = booleanPreferencesKey("wifi_only_downloads")
        val LOOP_VIDEOS = booleanPreferencesKey("loop_videos")
        val LAST_COLLECTION = longPreferencesKey("last_collection_id")
        val CUSTOM_RESOLVER = stringPreferencesKey("custom_resolver_url")
        val IG_COOKIE = stringPreferencesKey("instagram_cookie")
        val SYNC_SERVER_URL = stringPreferencesKey("sync_server_url")
        val AUTH_TOKEN = stringPreferencesKey("auth_token")
        val AUTH_USERNAME = stringPreferencesKey("auth_username")
        val LAST_SYNC_AT = longPreferencesKey("last_sync_at")
        val LAST_SYNC_STATUS = stringPreferencesKey("last_sync_status")
    }

    val preferences: Flow<UserPreferences> = context.dataStore.data.map { p ->
        UserPreferences(
            themeMode = p[Keys.THEME] ?: "system",
            autoDownloadMode = AutoDownloadMode.fromKey(p[Keys.AUTO_DOWNLOAD]),
            youtubeQuality = YouTubeQuality.fromHeight(p[Keys.YOUTUBE_QUALITY]),
            wifiOnlyDownloads = p[Keys.WIFI_ONLY] ?: false,
            loopVideos = p[Keys.LOOP_VIDEOS] ?: true,
            lastUsedCollectionId = p[Keys.LAST_COLLECTION] ?: 0L,
            customResolverUrl = p[Keys.CUSTOM_RESOLVER] ?: "",
            instagramCookie = p[Keys.IG_COOKIE] ?: "",
            syncServerUrl = (p[Keys.SYNC_SERVER_URL] ?: UserPreferences.DEFAULT_SYNC_SERVER_URL)
                .ifBlank { UserPreferences.DEFAULT_SYNC_SERVER_URL },
            authToken = p[Keys.AUTH_TOKEN] ?: "",
            authUsername = p[Keys.AUTH_USERNAME] ?: "",
            lastSyncAt = p[Keys.LAST_SYNC_AT] ?: 0L,
            lastSyncStatus = p[Keys.LAST_SYNC_STATUS] ?: ""
        )
    }

    suspend fun current(): UserPreferences = preferences.first()

    suspend fun setThemeMode(mode: String) {
        context.dataStore.edit { it[Keys.THEME] = mode }
    }

    suspend fun setAutoDownloadMode(mode: AutoDownloadMode) {
        context.dataStore.edit { it[Keys.AUTO_DOWNLOAD] = mode.key }
    }

    suspend fun setYouTubeQuality(quality: YouTubeQuality) {
        context.dataStore.edit { it[Keys.YOUTUBE_QUALITY] = quality.height }
    }

    suspend fun setWifiOnlyDownloads(enabled: Boolean) {
        context.dataStore.edit { it[Keys.WIFI_ONLY] = enabled }
    }

    suspend fun setLoopVideos(enabled: Boolean) {
        context.dataStore.edit { it[Keys.LOOP_VIDEOS] = enabled }
    }

    suspend fun setLastUsedCollectionId(id: Long) {
        context.dataStore.edit { it[Keys.LAST_COLLECTION] = id }
    }

    suspend fun setCustomResolverUrl(url: String) {
        context.dataStore.edit { it[Keys.CUSTOM_RESOLVER] = url.trim() }
    }

    suspend fun setInstagramCookie(cookie: String) {
        context.dataStore.edit { it[Keys.IG_COOKIE] = cookie.trim() }
    }

    suspend fun setSyncServerUrl(url: String) {
        val normalized = url.trim().trimEnd('/').ifBlank { UserPreferences.DEFAULT_SYNC_SERVER_URL }
        context.dataStore.edit { it[Keys.SYNC_SERVER_URL] = normalized }
    }

    suspend fun setAuthSession(username: String, token: String, serverUrl: String) {
        val normalized = serverUrl.trim().trimEnd('/').ifBlank { UserPreferences.DEFAULT_SYNC_SERVER_URL }
        context.dataStore.edit {
            it[Keys.AUTH_USERNAME] = username.trim()
            it[Keys.AUTH_TOKEN] = token.trim()
            it[Keys.SYNC_SERVER_URL] = normalized
            it[Keys.LAST_SYNC_AT] = 0L
            it[Keys.LAST_SYNC_STATUS] = ""
        }
    }

    suspend fun clearAuthSession() {
        context.dataStore.edit {
            it[Keys.AUTH_USERNAME] = ""
            it[Keys.AUTH_TOKEN] = ""
            it[Keys.LAST_SYNC_AT] = 0L
            it[Keys.LAST_SYNC_STATUS] = ""
        }
    }

    suspend fun setSyncResult(serverTime: Long, statusMessage: String) {
        context.dataStore.edit {
            if (serverTime > 0L) it[Keys.LAST_SYNC_AT] = serverTime
            it[Keys.LAST_SYNC_STATUS] = statusMessage
        }
    }
}
