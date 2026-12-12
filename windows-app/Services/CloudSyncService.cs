using System.IO;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using KhsSaveWindows.Models;

namespace KhsSaveWindows.Services;

public sealed record CloudAuthResult(bool Ok, string Username = "", string Token = "", string? Error = null);

/// <summary>
/// Two-way delta sync client talking to https://save.aminkhs.com/api.php?route=...
/// 100% compatible with the Android app and Web Vault.
/// </summary>
public sealed class CloudSyncService
{
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(30) };

    private static string NormalizeServer(string raw)
    {
        var t = raw.Trim().TrimEnd('/');
        if (string.IsNullOrWhiteSpace(t)) return "https://save.aminkhs.com";
        if (t.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
            t.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            return t;
        return "https://" + t;
    }

    public async Task<CloudAuthResult> LoginAsync(string serverUrl, string username, string password)
        => await AuthAsync(serverUrl, "login", new { username = username.Trim(), password, deviceName = $"Windows {Environment.MachineName}" });

    public async Task<CloudAuthResult> RegisterAsync(string serverUrl, string username, string password, string inviteCode)
        => await AuthAsync(serverUrl, "register", new { username = username.Trim(), password, inviteCode = inviteCode.Trim(), deviceName = $"Windows {Environment.MachineName}" });

    public async Task LogoutAsync(PortableStore store)
    {
        var s = store.Db.Settings;
        if (s.IsLoggedIn)
        {
            try
            {
                using var req = new HttpRequestMessage(HttpMethod.Post, $"{NormalizeServer(s.SyncServerUrl)}/api.php?route=logout")
                {
                    Content = new StringContent("{}", Encoding.UTF8, "application/json")
                };
                req.Headers.TryAddWithoutValidation("Authorization", "Bearer " + s.AuthToken);
                req.Headers.TryAddWithoutValidation("X-Auth-Token", s.AuthToken);
                await _http.SendAsync(req);
            }
            catch { }
        }
        s.AuthToken = "";
        s.AuthUsername = "";
        s.LastSyncAt = 0;
        s.LastSyncStatus = "";
        store.Save();
    }

    private async Task<CloudAuthResult> AuthAsync(string serverUrl, string route, object payload)
    {
        try
        {
            var url = $"{NormalizeServer(serverUrl)}/api.php?route={route}";
            var json = JsonSerializer.Serialize(payload);
            using var req = new HttpRequestMessage(HttpMethod.Post, url)
            {
                Content = new StringContent(json, Encoding.UTF8, "application/json")
            };
            using var resp = await _http.SendAsync(req);
            var raw = await resp.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(raw);
            var r = doc.RootElement;
            if (!resp.IsSuccessStatusCode || !r.TryGetProperty("ok", out var okEl) || !okEl.GetBoolean())
            {
                var err = r.TryGetProperty("error", out var eEl) ? eEl.GetString() : $"خطا (کد {(int)resp.StatusCode})";
                return new CloudAuthResult(false, Error: err);
            }
            var token = r.GetProperty("token").GetString() ?? "";
            var user = r.GetProperty("user").GetProperty("username").GetString() ?? "";
            return new CloudAuthResult(true, user, token);
        }
        catch (Exception ex)
        {
            return new CloudAuthResult(false, Error: "امکان اتصال به سرور نیست: " + ex.Message);
        }
    }

    public async Task<(bool Ok, string Message)> SyncNowAsync(PortableStore store)
    {
        var s = store.Db.Settings;
        if (!s.IsLoggedIn) return (false, "وارد حساب کاربری نشده‌اید");

        try
        {
            var payload = JsonSerializer.Serialize(new
            {
                lastSyncAt = s.LastSyncAt,
                collections = store.Db.Collections.Select(c => new
                {
                    syncId = c.SyncId,
                    name = c.Name,
                    colorKey = c.ColorKey,
                    isDefault = c.IsDefault,
                    createdAt = c.CreatedAt,
                    updatedAt = c.UpdatedAt,
                    deletedAt = c.DeletedAt
                }),
                items = store.Db.Items.Select(i => new
                {
                    syncId = i.SyncId,
                    collectionSyncId = i.CollectionSyncId,
                    originalUrl = i.OriginalUrl,
                    canonicalUrl = i.CanonicalUrl,
                    shortcode = i.Shortcode,
                    postType = i.PostType,
                    title = i.Title,
                    caption = i.Caption,
                    authorUsername = i.AuthorUsername,
                    remoteThumbnailUrl = i.RemoteThumbnailUrl,
                    isVideo = i.IsVideo,
                    savedAt = i.SavedAt,
                    updatedAt = i.UpdatedAt,
                    deletedAt = i.DeletedAt,
                    pinnedAt = i.PinnedAt
                })
            });

            var url = $"{NormalizeServer(s.SyncServerUrl)}/api.php?route=sync";
            using var req = new HttpRequestMessage(HttpMethod.Post, url)
            {
                Content = new StringContent(payload, Encoding.UTF8, "application/json")
            };
            req.Headers.TryAddWithoutValidation("Authorization", "Bearer " + s.AuthToken);
            req.Headers.TryAddWithoutValidation("X-Auth-Token", s.AuthToken);

            using var resp = await _http.SendAsync(req);
            var raw = await resp.Content.ReadAsStringAsync();

            if ((int)resp.StatusCode == 401)
            {
                s.AuthToken = "";
                s.AuthUsername = "";
                s.LastSyncStatus = "نشست منقضی شد";
                store.Save();
                return (false, "نشست منقضی شد؛ دوباره وارد شوید.");
            }

            using var doc = JsonDocument.Parse(raw);
            var root = doc.RootElement;
            if (!resp.IsSuccessStatusCode || !root.TryGetProperty("ok", out var okEl) || !okEl.GetBoolean())
            {
                var err = root.TryGetProperty("error", out var eEl) ? eEl.GetString() ?? "خطا در همگام‌سازی" : "خطا در همگام‌سازی";
                s.LastSyncStatus = err;
                store.Save();
                return (false, err);
            }

            var serverTime = root.TryGetProperty("serverTime", out var st) ? st.GetInt64() : DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

            // Merge remote collections
            if (root.TryGetProperty("collections", out var cols) && cols.ValueKind == JsonValueKind.Array)
            {
                foreach (var rc in cols.EnumerateArray())
                {
                    var syncId = rc.GetProperty("syncId").GetString() ?? "";
                    if (string.IsNullOrWhiteSpace(syncId)) continue;
                    var name = rc.GetProperty("name").GetString() ?? "کالکشن";
                    var colorKey = rc.TryGetProperty("colorKey", out var ck) ? ck.GetString() ?? "mint" : "mint";
                    var isDef = rc.TryGetProperty("isDefault", out var idf) && idf.GetBoolean();
                    var createdAt = rc.TryGetProperty("createdAt", out var ca) ? ca.GetInt64() : serverTime;
                    var updatedAt = rc.TryGetProperty("updatedAt", out var ua) ? ua.GetInt64() : serverTime;
                    long? deletedAt = rc.TryGetProperty("deletedAt", out var da) && da.ValueKind == JsonValueKind.Number ? da.GetInt64() : null;

                    var local = store.Db.Collections.FirstOrDefault(x => x.SyncId == syncId);
                    if (local == null)
                    {
                        if (deletedAt == null)
                        {
                            var dupDef = isDef ? store.Db.Collections.FirstOrDefault(x => x.DeletedAt == null && x.IsDefault && x.Name == name) : null;
                            if (dupDef != null)
                            {
                                dupDef.SyncId = syncId;
                                dupDef.ColorKey = colorKey;
                                dupDef.UpdatedAt = Math.Max(dupDef.UpdatedAt, updatedAt);
                            }
                            else
                            {
                                store.Db.Collections.Add(new CollectionModel
                                {
                                    SyncId = syncId,
                                    Name = name,
                                    ColorKey = colorKey,
                                    IsDefault = isDef && !store.Db.Collections.Any(x => x.DeletedAt == null && x.IsDefault),
                                    CreatedAt = createdAt,
                                    UpdatedAt = updatedAt
                                });
                            }
                        }
                    }
                    else if (updatedAt >= local.UpdatedAt)
                    {
                        local.Name = name;
                        local.ColorKey = colorKey;
                        local.UpdatedAt = updatedAt;
                        local.DeletedAt = deletedAt;
                    }
                }
            }

            var defaultCol = store.EnsureDefaultCollection();

            // Merge remote items (preserving local offline files!)
            if (root.TryGetProperty("items", out var items) && items.ValueKind == JsonValueKind.Array)
            {
                foreach (var ri in items.EnumerateArray())
                {
                    var syncId = ri.GetProperty("syncId").GetString() ?? "";
                    var canonical = ri.GetProperty("canonicalUrl").GetString() ?? "";
                    if (string.IsNullOrWhiteSpace(syncId) || string.IsNullOrWhiteSpace(canonical)) continue;

                    var colSync = ri.TryGetProperty("collectionSyncId", out var cs) && cs.ValueKind == JsonValueKind.String ? cs.GetString() : defaultCol.SyncId;
                    var orig = ri.TryGetProperty("originalUrl", out var ou) ? ou.GetString() ?? canonical : canonical;
                    var code = ri.TryGetProperty("shortcode", out var sc) && sc.ValueKind == JsonValueKind.String ? sc.GetString() : null;
                    var postType = ri.TryGetProperty("postType", out var pt) ? pt.GetString() ?? "REEL" : "REEL";
                    var title = ri.TryGetProperty("title", out var tt) ? tt.GetString() ?? "" : "";
                    var caption = ri.TryGetProperty("caption", out var cp) ? cp.GetString() ?? "" : "";
                    var author = ri.TryGetProperty("authorUsername", out var au) ? au.GetString() ?? "" : "";
                    var thumb = ri.TryGetProperty("remoteThumbnailUrl", out var th) && th.ValueKind == JsonValueKind.String ? th.GetString() : null;
                    var isVid = !ri.TryGetProperty("isVideo", out var iv) || iv.GetBoolean();
                    var savedAt = ri.TryGetProperty("savedAt", out var sa) ? sa.GetInt64() : serverTime;
                    var updatedAt = ri.TryGetProperty("updatedAt", out var ua) ? ua.GetInt64() : serverTime;
                    long? deletedAt = ri.TryGetProperty("deletedAt", out var da) && da.ValueKind == JsonValueKind.Number ? da.GetInt64() : null;
                    long? pinnedAt = ri.TryGetProperty("pinnedAt", out var pa) && pa.ValueKind == JsonValueKind.Number ? pa.GetInt64() : null;

                    var local = store.Db.Items.FirstOrDefault(x => x.SyncId == syncId);
                    if (local == null)
                    {
                        if (deletedAt == null)
                        {
                            store.Db.Items.Add(new SavedItemModel
                            {
                                SyncId = syncId,
                                CollectionSyncId = colSync ?? defaultCol.SyncId,
                                OriginalUrl = orig,
                                CanonicalUrl = canonical,
                                Shortcode = code,
                                PostType = postType,
                                Title = title,
                                Caption = caption,
                                AuthorUsername = author,
                                RemoteThumbnailUrl = thumb,
                                IsVideo = isVid,
                                SavedAt = savedAt,
                                UpdatedAt = updatedAt,
                                PinnedAt = pinnedAt
                            });
                        }
                    }
                    else if (updatedAt >= local.UpdatedAt)
                    {
                        if (deletedAt != null)
                        {
                            var full = store.ResolvePath(local.LocalMediaRelPath);
                            if (full != null && File.Exists(full)) { try { File.Delete(full); } catch { } }
                            local.LocalMediaRelPath = null;
                            local.DownloadStatus = "NONE";
                        }
                        local.CollectionSyncId = colSync ?? defaultCol.SyncId;
                        local.OriginalUrl = orig;
                        local.CanonicalUrl = canonical;
                        local.Shortcode = code ?? local.Shortcode;
                        local.PostType = postType;
                        if (!string.IsNullOrWhiteSpace(title)) local.Title = title;
                        if (!string.IsNullOrWhiteSpace(caption)) local.Caption = caption;
                        if (!string.IsNullOrWhiteSpace(author)) local.AuthorUsername = author;
                        local.RemoteThumbnailUrl = thumb ?? local.RemoteThumbnailUrl;
                        local.IsVideo = isVid;
                        local.UpdatedAt = updatedAt;
                        local.DeletedAt = deletedAt;
                        local.PinnedAt = deletedAt != null ? null : pinnedAt;
                    }
                }
            }

            s.LastSyncAt = serverTime;
            s.LastSyncStatus = $"همگام‌سازی موفق • {DateTime.Now:HH:mm}";
            store.Save();
            return (true, "همگام‌سازی با موفقیت انجام شد");
        }
        catch (Exception ex)
        {
            s.LastSyncStatus = "خطا در اتصال";
            store.Save();
            return (false, "خطا در همگام‌سازی: " + ex.Message);
        }
    }
}
