package ir.khs.save.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Update
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase
import kotlinx.coroutines.flow.Flow

@Dao
interface CollectionDao {
    @Query("SELECT * FROM collections WHERE deletedAt IS NULL ORDER BY isDefault DESC, updatedAt DESC")
    fun observeAll(): Flow<List<CollectionEntity>>

    @Query("SELECT * FROM collections WHERE deletedAt IS NULL ORDER BY isDefault DESC, updatedAt DESC")
    suspend fun getAll(): List<CollectionEntity>

    @Query("SELECT * FROM collections ORDER BY isDefault DESC, updatedAt DESC")
    suspend fun getAllIncludingDeleted(): List<CollectionEntity>

    @Query("SELECT * FROM collections WHERE id = :id AND deletedAt IS NULL")
    fun observeById(id: Long): Flow<CollectionEntity?>

    @Query("SELECT * FROM collections WHERE id = :id")
    suspend fun getById(id: Long): CollectionEntity?

    @Query("SELECT * FROM collections WHERE syncId = :syncId LIMIT 1")
    suspend fun findBySyncId(syncId: String): CollectionEntity?

    @Query("SELECT * FROM collections WHERE isDefault = 1 AND deletedAt IS NULL LIMIT 1")
    suspend fun getDefaultCollection(): CollectionEntity?

    @Query("SELECT * FROM collections WHERE LOWER(name) = LOWER(:name) AND deletedAt IS NULL LIMIT 1")
    suspend fun findByName(name: String): CollectionEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insert(collection: CollectionEntity): Long

    @Update
    suspend fun update(collection: CollectionEntity)

    @Query("UPDATE collections SET updatedAt = :ts WHERE id = :id")
    suspend fun touch(id: Long, ts: Long = System.currentTimeMillis())

    @Query("UPDATE collections SET deletedAt = :ts, updatedAt = :ts WHERE id = :id")
    suspend fun softDelete(id: Long, ts: Long = System.currentTimeMillis())
}

@Dao
interface SavedItemDao {
    @Query("SELECT * FROM saved_items WHERE deletedAt IS NULL ORDER BY savedAt DESC")
    fun observeAll(): Flow<List<SavedItemEntity>>

    @Query("SELECT * FROM saved_items WHERE deletedAt IS NULL ORDER BY savedAt DESC")
    suspend fun getAll(): List<SavedItemEntity>

    @Query("SELECT * FROM saved_items ORDER BY savedAt DESC")
    suspend fun getAllIncludingDeleted(): List<SavedItemEntity>

    @Query("SELECT * FROM saved_items WHERE collectionId = :collectionId AND deletedAt IS NULL ORDER BY savedAt DESC")
    fun observeByCollection(collectionId: Long): Flow<List<SavedItemEntity>>

    @Query(
        "SELECT * FROM saved_items " +
            "WHERE deletedAt IS NULL AND downloadStatus IN ('COMPLETED', 'DOWNLOADING', 'QUEUED', 'FAILED') " +
            "ORDER BY CASE downloadStatus WHEN 'DOWNLOADING' THEN 0 WHEN 'QUEUED' THEN 1 WHEN 'COMPLETED' THEN 2 ELSE 3 END, savedAt DESC"
    )
    fun observeOfflineAndActive(): Flow<List<SavedItemEntity>>

    @Query("SELECT * FROM saved_items WHERE deletedAt IS NULL AND pinnedAt IS NOT NULL ORDER BY pinnedAt DESC LIMIT 3")
    fun observePinned(): Flow<List<SavedItemEntity>>

    @Query("SELECT COUNT(*) FROM saved_items WHERE deletedAt IS NULL AND pinnedAt IS NOT NULL")
    suspend fun countPinned(): Int

    @Query("UPDATE saved_items SET pinnedAt = :pinnedAt, updatedAt = :ts WHERE id = :itemId")
    suspend fun setPinned(itemId: Long, pinnedAt: Long?, ts: Long = System.currentTimeMillis())

    @Query("SELECT * FROM saved_items WHERE id = :id AND deletedAt IS NULL")
    fun observeById(id: Long): Flow<SavedItemEntity?>

    @Query("SELECT * FROM saved_items WHERE id = :id")
    suspend fun getById(id: Long): SavedItemEntity?

    @Query("SELECT * FROM saved_items WHERE syncId = :syncId LIMIT 1")
    suspend fun findBySyncId(syncId: String): SavedItemEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insert(item: SavedItemEntity): Long

    @Update
    suspend fun update(item: SavedItemEntity)

    @Query("UPDATE saved_items SET collectionId = :collectionId, updatedAt = :ts WHERE id = :itemId")
    suspend fun moveToCollection(itemId: Long, collectionId: Long?, ts: Long = System.currentTimeMillis())

    @Query(
        "UPDATE saved_items SET downloadStatus = :status, downloadProgress = :progress, downloadError = :error WHERE id = :itemId"
    )
    suspend fun updateDownloadProgress(
        itemId: Long,
        status: String,
        progress: Int,
        error: String? = null
    )

    @Query(
        "UPDATE saved_items SET " +
            "downloadStatus = 'COMPLETED', downloadProgress = 100, " +
            "localMediaPath = :mediaPath, localThumbnailPath = COALESCE(:thumbPath, localThumbnailPath), " +
            "fileSizeBytes = :sizeBytes, isVideo = :isVideo, " +
            "mediaSlidesJson = COALESCE(:slidesJson, mediaSlidesJson), downloadError = NULL " +
            "WHERE id = :itemId"
    )
    suspend fun markDownloadCompleted(
        itemId: Long,
        mediaPath: String,
        thumbPath: String?,
        sizeBytes: Long,
        isVideo: Boolean,
        slidesJson: String? = null
    )

    @Query(
        "UPDATE saved_items SET " +
            "title = CASE WHEN title = '' THEN :title ELSE title END, " +
            "caption = CASE WHEN caption = '' THEN :caption ELSE caption END, " +
            "authorUsername = CASE WHEN authorUsername = '' THEN :author ELSE authorUsername END, " +
            "remoteThumbnailUrl = COALESCE(:remoteThumb, remoteThumbnailUrl), " +
            "remoteMediaUrl = COALESCE(:remoteMedia, remoteMediaUrl), " +
            "localThumbnailPath = COALESCE(:localThumb, localThumbnailPath), " +
            "mediaSlidesJson = COALESCE(:slidesJson, mediaSlidesJson), " +
            "isVideo = :isVideo, " +
            "updatedAt = :ts " +
            "WHERE id = :itemId"
    )
    suspend fun updateMetadata(
        itemId: Long,
        title: String,
        caption: String,
        author: String,
        remoteThumb: String?,
        remoteMedia: String?,
        localThumb: String?,
        isVideo: Boolean,
        slidesJson: String? = null,
        ts: Long = System.currentTimeMillis()
    )

    @Query("UPDATE saved_items SET mediaSlidesJson = :slidesJson WHERE id = :itemId")
    suspend fun updateSlidesJson(itemId: Long, slidesJson: String?)

    @Query(
        "UPDATE saved_items SET downloadStatus = 'NONE', downloadProgress = 0, " +
            "localMediaPath = NULL, fileSizeBytes = 0, downloadError = NULL WHERE id = :itemId"
    )
    suspend fun clearOfflineFile(itemId: Long)

    @Query(
        "UPDATE saved_items SET deletedAt = :ts, updatedAt = :ts, " +
            "downloadStatus = 'NONE', downloadProgress = 0, localMediaPath = NULL, fileSizeBytes = 0 " +
            "WHERE id = :itemId"
    )
    suspend fun softDeleteById(itemId: Long, ts: Long = System.currentTimeMillis())
}

@Database(
    entities = [CollectionEntity::class, SavedItemEntity::class],
    version = 4,
    exportSchema = true
)
abstract class KhsDatabase : RoomDatabase() {
    abstract fun collectionDao(): CollectionDao
    abstract fun savedItemDao(): SavedItemDao

    companion object {
        @Volatile
        private var INSTANCE: KhsDatabase? = null

        val MIGRATION_1_2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL("ALTER TABLE collections ADD COLUMN syncId TEXT NOT NULL DEFAULT ''")
                db.execSQL("ALTER TABLE collections ADD COLUMN deletedAt INTEGER")
                db.execSQL("UPDATE collections SET syncId = 'col_' || id || '_' || createdAt WHERE syncId = ''")
                db.execSQL("CREATE INDEX IF NOT EXISTS index_collections_syncId ON collections(syncId)")

                db.execSQL("ALTER TABLE saved_items ADD COLUMN syncId TEXT NOT NULL DEFAULT ''")
                db.execSQL("ALTER TABLE saved_items ADD COLUMN updatedAt INTEGER NOT NULL DEFAULT 0")
                db.execSQL("ALTER TABLE saved_items ADD COLUMN deletedAt INTEGER")
                db.execSQL("UPDATE saved_items SET syncId = 'item_' || id || '_' || savedAt WHERE syncId = ''")
                db.execSQL("UPDATE saved_items SET updatedAt = savedAt WHERE updatedAt = 0")
                db.execSQL("CREATE INDEX IF NOT EXISTS index_saved_items_syncId ON saved_items(syncId)")
            }
        }

        val MIGRATION_2_3 = object : Migration(2, 3) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL("ALTER TABLE saved_items ADD COLUMN pinnedAt INTEGER")
            }
        }

        val MIGRATION_3_4 = object : Migration(3, 4) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL("ALTER TABLE saved_items ADD COLUMN mediaSlidesJson TEXT")
            }
        }

        fun getInstance(context: Context): KhsDatabase =
            INSTANCE ?: synchronized(this) {
                INSTANCE ?: Room.databaseBuilder(
                    context.applicationContext,
                    KhsDatabase::class.java,
                    "khs_save.db"
                )
                    .addMigrations(MIGRATION_1_2, MIGRATION_2_3, MIGRATION_3_4)
                    .build()
                    .also { INSTANCE = it }
            }
    }
}
