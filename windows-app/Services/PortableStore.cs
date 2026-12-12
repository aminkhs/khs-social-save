using System.IO;
using System.Text.Json;
using KhsSaveWindows.Models;

namespace KhsSaveWindows.Services;

/// <summary>
/// True portable JSON & offline-media storage rooted in `<exe_dir>\data\`.
/// Falls back to `%LocalAppData%\KhsInstagramCollection` only if `<exe_dir>` is read-only.
/// </summary>
public sealed class PortableStore
{
    private static readonly JsonSerializerOptions JsonOpts = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true
    };

    private readonly object _lock = new();

    public string DataDirectory { get; }
    public string OfflineMediaDirectory { get; }
    public string ThumbnailsDirectory { get; }
    public string DbFilePath { get; }
    public bool IsPortableMode { get; }

    public PortableDatabase Db { get; private set; } = new();

    public PortableStore()
    {
        var baseDir = AppContext.BaseDirectory;
        var portableCandidate = Path.Combine(baseDir, "data");
        if (TryEnsureWritable(portableCandidate))
        {
            DataDirectory = portableCandidate;
            IsPortableMode = true;
        }
        else
        {
            DataDirectory = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "KhsInstagramCollection"
            );
            Directory.CreateDirectory(DataDirectory);
            IsPortableMode = false;
        }

        OfflineMediaDirectory = Path.Combine(DataDirectory, "offline_media");
        ThumbnailsDirectory = Path.Combine(DataDirectory, "thumbnails");
        Directory.CreateDirectory(OfflineMediaDirectory);
        Directory.CreateDirectory(ThumbnailsDirectory);
        DbFilePath = Path.Combine(DataDirectory, "khs_save_data.json");

        Load();
        EnsureDefaultCollection();
    }

    private static bool TryEnsureWritable(string dir)
    {
        try
        {
            Directory.CreateDirectory(dir);
            var probe = Path.Combine(dir, ".write_test");
            File.WriteAllText(probe, "ok");
            File.Delete(probe);
            return true;
        }
        catch
        {
            return false;
        }
    }

    public string? ResolvePath(string? relativeOrFull)
    {
        if (string.IsNullOrWhiteSpace(relativeOrFull)) return null;
        if (Path.IsPathRooted(relativeOrFull)) return relativeOrFull;
        return Path.Combine(DataDirectory, relativeOrFull);
    }

    public string ToRelativePath(string fullPath)
    {
        return Path.GetRelativePath(DataDirectory, fullPath);
    }

    public void Load()
    {
        lock (_lock)
        {
            if (!File.Exists(DbFilePath))
            {
                Db = new PortableDatabase();
                return;
            }
            try
            {
                var json = File.ReadAllText(DbFilePath);
                Db = JsonSerializer.Deserialize<PortableDatabase>(json, JsonOpts) ?? new PortableDatabase();
            }
            catch
            {
                Db = new PortableDatabase();
            }
        }
    }

    public void Save()
    {
        lock (_lock)
        {
            var tmp = DbFilePath + ".tmp";
            var json = JsonSerializer.Serialize(Db, JsonOpts);
            File.WriteAllText(tmp, json);
            File.Move(tmp, DbFilePath, overwrite: true);
        }
    }

    public CollectionModel EnsureDefaultCollection()
    {
        lock (_lock)
        {
            var existing = Db.Collections.FirstOrDefault(c => c.DeletedAt == null && c.IsDefault)
                           ?? Db.Collections.FirstOrDefault(c => c.DeletedAt == null);
            if (existing != null) return existing;

            var col = new CollectionModel
            {
                Name = "ذخیره‌های عمومی",
                ColorKey = "mint",
                IsDefault = true
            };
            Db.Collections.Add(col);
            Save();
            return col;
        }
    }

    public List<CollectionModel> ActiveCollections()
    {
        lock (_lock)
        {
            return Db.Collections
                .Where(c => c.DeletedAt == null)
                .OrderByDescending(c => c.IsDefault)
                .ThenByDescending(c => c.UpdatedAt)
                .ToList();
        }
    }

    public List<SavedItemModel> ActiveItems()
    {
        lock (_lock)
        {
            return Db.Items
                .Where(i => i.DeletedAt == null)
                .OrderByDescending(i => i.SavedAt)
                .ToList();
        }
    }

    public List<SavedItemModel> PinnedItems()
    {
        lock (_lock)
        {
            return Db.Items
                .Where(i => i.DeletedAt == null && i.PinnedAt != null)
                .OrderByDescending(i => i.PinnedAt)
                .Take(3)
                .ToList();
        }
    }

    public (bool Ok, string Message) TogglePin(SavedItemModel item)
    {
        lock (_lock)
        {
            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            if (item.PinnedAt != null)
            {
                item.PinnedAt = null;
                item.UpdatedAt = now;
                Save();
                return (true, "از بخش پین‌شده‌ها برداشته شد");
            }
            var currentPinned = Db.Items.Count(i => i.DeletedAt == null && i.PinnedAt != null);
            if (currentPinned >= 3)
            {
                return (false, "حداکثر ۳ پست می‌توانید پین کنید؛ ابتدا یکی از موارد پین‌شده را بردارید");
            }
            item.PinnedAt = now;
            item.UpdatedAt = now;
            Save();
            return (true, "بالای کالکشن‌ها پین شد");
        }
    }

    public CollectionModel CreateCollection(string name, string colorKey)
    {
        var trimmed = name.Trim();
        lock (_lock)
        {
            var dup = Db.Collections.FirstOrDefault(c =>
                c.DeletedAt == null && string.Equals(c.Name, trimmed, StringComparison.OrdinalIgnoreCase));
            if (dup != null) return dup;

            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            var col = new CollectionModel
            {
                Name = trimmed,
                ColorKey = colorKey,
                IsDefault = false,
                CreatedAt = now,
                UpdatedAt = now
            };
            Db.Collections.Add(col);
            Save();
            return col;
        }
    }

    public void UpdateCollection(CollectionModel col, string newName, string newColorKey)
    {
        var trimmed = newName.Trim();
        if (string.IsNullOrWhiteSpace(trimmed)) return;
        lock (_lock)
        {
            col.Name = trimmed;
            col.ColorKey = newColorKey;
            col.UpdatedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            Save();
        }
    }

    public void UpdateItem(SavedItemModel item, string newTitle, string targetColSyncId)
    {
        lock (_lock)
        {
            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            item.Title = newTitle.Trim();
            item.CollectionSyncId = targetColSyncId;
            item.UpdatedAt = now;
            var col = Db.Collections.FirstOrDefault(c => c.SyncId == targetColSyncId);
            if (col != null) col.UpdatedAt = now;
            Save();
        }
    }

    public bool AttachLocalMedia(SavedItemModel item, string sourceFilePath)
    {
        if (!File.Exists(sourceFilePath)) return false;
        lock (_lock)
        {
            var ext = Path.GetExtension(sourceFilePath).ToLowerInvariant();
            if (string.IsNullOrWhiteSpace(ext)) ext = ".mp4";
            var isVideo = ext is ".mp4" or ".mov" or ".mkv" or ".webm" or ".m4v" or ".avi";
            var dest = Path.Combine(OfflineMediaDirectory, $"local_{item.SyncId[..8]}{ext}");
            File.Copy(sourceFilePath, dest, overwrite: true);
            item.LocalMediaRelPath = ToRelativePath(dest);
            item.FileSizeBytes = new FileInfo(dest).Length;
            item.IsVideo = isVideo;
            item.DownloadStatus = "COMPLETED";
            item.DownloadProgress = 100;
            item.DownloadError = null;
            if (!isVideo) item.LocalThumbnailRelPath = item.LocalMediaRelPath;
            Save();
            return true;
        }
    }

    public void DeleteCollection(CollectionModel col)
    {
        if (col.IsDefault) return;
        lock (_lock)
        {
            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            var def = EnsureDefaultCollection();
            foreach (var item in Db.Items.Where(i => i.DeletedAt == null && i.CollectionSyncId == col.SyncId))
            {
                item.CollectionSyncId = def.SyncId;
                item.UpdatedAt = now;
            }
            col.DeletedAt = now;
            col.UpdatedAt = now;
            Save();
        }
    }

    public SavedItemModel AddLink(ParsedLink parsed, string collectionSyncId, string customTitle)
    {
        lock (_lock)
        {
            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            var item = new SavedItemModel
            {
                CollectionSyncId = collectionSyncId,
                OriginalUrl = parsed.OriginalUrl,
                CanonicalUrl = parsed.CanonicalUrl,
                Shortcode = parsed.Shortcode,
                PostType = parsed.PostType,
                Title = customTitle.Trim(),
                IsVideo = parsed.PostType is "REEL" or "TV" or "YOUTUBE" or "YOUTUBE_SHORT" || parsed.IsDirectMedia,
                SavedAt = now,
                UpdatedAt = now
            };
            Db.Items.Insert(0, item);
            var col = Db.Collections.FirstOrDefault(c => c.SyncId == collectionSyncId);
            if (col != null) col.UpdatedAt = now;
            Save();
            return item;
        }
    }

    public void DeleteOfflineFileOnly(SavedItemModel item)
    {
        lock (_lock)
        {
            var full = ResolvePath(item.LocalMediaRelPath);
            if (full != null && File.Exists(full))
            {
                try { File.Delete(full); } catch { }
            }
            foreach (var s in item.Slides)
            {
                var sf = ResolvePath(s.LocalRelPath);
                if (sf != null && File.Exists(sf)) { try { File.Delete(sf); } catch { } }
                s.LocalRelPath = null;
                s.FileSizeBytes = 0;
            }
            item.LocalMediaRelPath = null;
            item.DownloadStatus = "NONE";
            item.DownloadProgress = 0;
            item.FileSizeBytes = 0;
            item.DownloadError = null;
            Save();
        }
    }

    public void DeleteItem(SavedItemModel item)
    {
        lock (_lock)
        {
            var mediaFull = ResolvePath(item.LocalMediaRelPath);
            if (mediaFull != null && File.Exists(mediaFull)) { try { File.Delete(mediaFull); } catch { } }
            var thumbFull = ResolvePath(item.LocalThumbnailRelPath);
            if (thumbFull != null && File.Exists(thumbFull)) { try { File.Delete(thumbFull); } catch { } }
            foreach (var s in item.Slides)
            {
                var sf = ResolvePath(s.LocalRelPath);
                if (sf != null && File.Exists(sf)) { try { File.Delete(sf); } catch { } }
            }

            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            item.DeletedAt = now;
            item.UpdatedAt = now;
            item.LocalMediaRelPath = null;
            item.DownloadStatus = "NONE";
            item.FileSizeBytes = 0;
            Save();
        }
    }

    public long CalculateOfflineStorageBytes()
    {
        long total = 0;
        if (Directory.Exists(OfflineMediaDirectory))
            total += Directory.GetFiles(OfflineMediaDirectory).Sum(f => new FileInfo(f).Length);
        if (Directory.Exists(ThumbnailsDirectory))
            total += Directory.GetFiles(ThumbnailsDirectory).Sum(f => new FileInfo(f).Length);
        return total;
    }

    public void ClearAllOfflineFiles()
    {
        lock (_lock)
        {
            foreach (var item in Db.Items)
            {
                var full = ResolvePath(item.LocalMediaRelPath);
                if (full != null && File.Exists(full)) { try { File.Delete(full); } catch { } }
                item.LocalMediaRelPath = null;
                item.DownloadStatus = "NONE";
                item.DownloadProgress = 0;
                item.FileSizeBytes = 0;
                item.DownloadError = null;
            }
            if (Directory.Exists(OfflineMediaDirectory))
            {
                foreach (var f in Directory.GetFiles(OfflineMediaDirectory))
                    try { File.Delete(f); } catch { }
            }
            Save();
        }
    }

    public string ExportBackupJson()
    {
        lock (_lock)
        {
            return JsonSerializer.Serialize(new
            {
                app = "KhsSaveWindows",
                version = 2,
                exportedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                collections = ActiveCollections(),
                items = ActiveItems()
            }, JsonOpts);
        }
    }

    public (int CollectionsCreated, int ItemsImported) ImportCollectionsFromFile(string rawContent)
    {
        if (InstagramExportImporter.IsNativeKhsBackup(rawContent))
        {
            return (0, ImportBackupJson(rawContent));
        }

        var parsed = InstagramExportImporter.ParseExport(rawContent);
        if (parsed.Count == 0)
            throw new InvalidOperationException("فایل خروجی معتبر نبود یا کالکشنی در آن یافت نشد.");

        int colsCreated = 0;
        int itemsImported = 0;
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        lock (_lock)
        {
            var defCol = EnsureDefaultCollection();
            var existingKeys = Db.Items
                .Where(i => i.DeletedAt == null)
                .Select(i => $"{i.CollectionSyncId}|{i.CanonicalUrl}")
                .ToHashSet(StringComparer.OrdinalIgnoreCase);

            foreach (var col in parsed)
            {
                string targetColSyncId;
                if (col.IsDefaultBucket)
                {
                    targetColSyncId = defCol.SyncId;
                }
                else
                {
                    var existing = Db.Collections.FirstOrDefault(c =>
                        c.DeletedAt == null && string.Equals(c.Name, col.Name, StringComparison.OrdinalIgnoreCase));
                    if (existing != null)
                    {
                        targetColSyncId = existing.SyncId;
                    }
                    else
                    {
                        colsCreated++;
                        targetColSyncId = CreateCollection(col.Name, col.ColorKey).SyncId;
                    }
                }

                foreach (var it in col.Items)
                {
                    if (!existingKeys.Add($"{targetColSyncId}|{it.CanonicalUrl}")) continue;
                    Db.Items.Insert(0, new SavedItemModel
                    {
                        CollectionSyncId = targetColSyncId,
                        OriginalUrl = it.OriginalUrl,
                        CanonicalUrl = it.CanonicalUrl,
                        Shortcode = it.Shortcode,
                        PostType = it.PostType,
                        Title = "",
                        Caption = it.Caption,
                        AuthorUsername = it.AuthorUsername,
                        IsVideo = it.IsVideo,
                        SavedAt = it.SavedAt,
                        UpdatedAt = now
                    });
                    itemsImported++;
                }
            }
            Save();
        }
        return (colsCreated, itemsImported);
    }

    public int ImportBackupJson(string rawJson)
    {
        using var doc = JsonDocument.Parse(rawJson);
        var root = doc.RootElement;
        var colMap = new Dictionary<string, string>();
        int imported = 0;

        lock (_lock)
        {
            if (root.TryGetProperty("collections", out var colsEl) && colsEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var c in colsEl.EnumerateArray())
                {
                    var name = c.TryGetProperty("name", out var n) ? n.GetString()?.Trim() : null;
                    if (string.IsNullOrWhiteSpace(name)) continue;
                    var color = c.TryGetProperty("colorKey", out var ck) ? ck.GetString() ?? "mint" : "mint";
                    var oldSync = c.TryGetProperty("syncId", out var sid) ? sid.GetString() : null;
                    var created = CreateCollection(name, color);
                    if (!string.IsNullOrWhiteSpace(oldSync)) colMap[oldSync] = created.SyncId;
                }
            }

            var defCol = EnsureDefaultCollection();
            if (root.TryGetProperty("items", out var itemsEl) && itemsEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var it in itemsEl.EnumerateArray())
                {
                    var url = it.TryGetProperty("canonicalUrl", out var cu) ? cu.GetString() : null;
                    if (string.IsNullOrWhiteSpace(url)) continue;
                    var parsed = UrlParser.Parse(url);
                    if (parsed == null) continue;
                    var oldCol = it.TryGetProperty("collectionSyncId", out var cs) ? cs.GetString() : null;
                    var targetCol = oldCol != null && colMap.TryGetValue(oldCol, out var mapped) ? mapped : defCol.SyncId;
                    var title = it.TryGetProperty("title", out var t) ? t.GetString() ?? "" : "";
                    AddLink(parsed, targetCol, title);
                    imported++;
                }
            }
        }
        return imported;
    }
}
