package ir.khs.save.data

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import ir.khs.save.KhsSaveApplication

/**
 * Background WorkManager worker that performs two-way cloud sync whenever the user
 * has optionally signed into their sync account (does nothing if using the app offline/without account).
 */
class SyncWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result {
        val app = applicationContext as? KhsSaveApplication ?: return Result.success()
        val prefs = app.preferencesStore.current()
        if (!prefs.isLoggedIn) return Result.success()

        app.repository.syncWithCloud()
        return Result.success()
    }
}
