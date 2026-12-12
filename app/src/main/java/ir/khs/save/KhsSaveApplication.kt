package ir.khs.save

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.decode.VideoFrameDecoder
import ir.khs.save.data.KhsDatabase
import ir.khs.save.data.KhsRepository
import ir.khs.save.data.PreferencesStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit

class KhsSaveApplication : Application(), ImageLoaderFactory {
    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    lateinit var database: KhsDatabase
        private set
    lateinit var preferencesStore: PreferencesStore
        private set
    lateinit var repository: KhsRepository
        private set

    override fun onCreate() {
        super.onCreate()
        database = KhsDatabase.getInstance(this)
        preferencesStore = PreferencesStore(this)
        repository = KhsRepository(this, database, preferencesStore)

        // Ensure default collection exists on first launch, and sync if optionally signed in
        appScope.launch {
            repository.ensureDefaultCollection()
            repository.scheduleBackgroundSync()
        }
    }

    override fun newImageLoader(): ImageLoader {
        val imageHttpClient = OkHttpClient.Builder()
            .connectTimeout(20, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)
            .addInterceptor { chain ->
                val orig = chain.request()
                val host = orig.url.host.lowercase()
                val builder = orig.newBuilder()
                    .header(
                        "User-Agent",
                        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
                    )
                    .header("Accept", "image/avif,image/webp,image/apng,image/*,*/*;q=0.8")
                when {
                    host.contains("cdninstagram.com") || host.contains("fbcdn.net") || host.contains("instagram.com") -> {
                        builder.header("Referer", "https://www.instagram.com/")
                    }
                    host.contains("twimg.com") || host.contains("x.com") || host.contains("twitter.com") -> {
                        builder.header("Referer", "https://x.com/")
                    }
                    host.contains("ytimg.com") || host.contains("youtube.com") -> {
                        builder.header("Referer", "https://www.youtube.com/")
                    }
                }
                chain.proceed(builder.build())
            }
            .build()

        return ImageLoader.Builder(this)
            .okHttpClient(imageHttpClient)
            .components {
                add(VideoFrameDecoder.Factory())
            }
            .crossfade(true)
            .build()
    }
}
