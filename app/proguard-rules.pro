# Keep WorkManager worker constructors intact under R8
-keep class ir.khs.save.media.MediaDownloadWorker { *; }
-keep class ir.khs.save.data.SyncWorker { *; }
-keep class * extends androidx.work.CoroutineWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

# Keep Room entities & database implementation
-keep class ir.khs.save.data.** { *; }

# Silence benign optional platform warnings from OkHttp / Okio
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
