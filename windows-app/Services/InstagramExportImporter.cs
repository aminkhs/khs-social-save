using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;
using KhsSaveWindows.Models;

namespace KhsSaveWindows.Services;

public sealed record ImportedCollectionData(
    string Name,
    string ColorKey,
    bool IsDefaultBucket,
    List<ImportedItemData> Items
);

public sealed record ImportedItemData(
    string OriginalUrl,
    string CanonicalUrl,
    string? Shortcode,
    string PostType,
    string Caption,
    string AuthorUsername,
    bool IsVideo,
    long SavedAt
);

/// <summary>
/// Parses Muse HTML exports (`var COLLECTIONS = [...]`), official Instagram JSON exports,
/// and generic HTML link lists cleanly with smart deduplication.
/// </summary>
public static class InstagramExportImporter
{
    private static readonly string[] PastelCycle = ["mint", "butter", "sky", "lilac", "neutral", "dark"];

    public static bool IsNativeKhsBackup(string rawText)
    {
        var t = rawText.TrimStart();
        if (!t.StartsWith('{')) return false;
        try
        {
            using var doc = JsonDocument.Parse(t);
            return doc.RootElement.TryGetProperty("app", out var appEl)
                   && (appEl.GetString() ?? "").StartsWith("KhsSave", StringComparison.OrdinalIgnoreCase)
                   && doc.RootElement.TryGetProperty("items", out _);
        }
        catch { return false; }
    }

    public static List<ImportedCollectionData> ParseExport(string rawText)
    {
        var museJson = ExtractJsArrayAfterVar(rawText, "COLLECTIONS");
        if (museJson != null)
        {
            var parsed = ParseMuseCollectionsJson(museJson);
            if (parsed.Count > 0) return parsed;
        }

        var trimmed = rawText.TrimStart();
        if (trimmed.StartsWith('{') || trimmed.StartsWith('['))
        {
            var meta = ParseOfficialInstagramJson(trimmed);
            if (meta.Count > 0) return meta;
        }

        return ParseGenericHtmlLinks(rawText);
    }

    private static string? ExtractJsArrayAfterVar(string html, string varName)
    {
        var m = Regex.Match(html, $@"(?:var|let|const)\s+{Regex.Escape(varName)}\s*=\s*\[");
        if (!m.Success) return null;
        int start = html.IndexOf('[', m.Index);
        if (start < 0) return null;

        int depth = 0;
        bool inString = false;
        bool escape = false;
        for (int i = start; i < html.Length; i++)
        {
            char ch = html[i];
            if (escape) { escape = false; continue; }
            if (ch == '\\' && inString) { escape = true; continue; }
            if (ch == '"') { inString = !inString; continue; }
            if (!inString)
            {
                if (ch == '[') depth++;
                else if (ch == ']')
                {
                    depth--;
                    if (depth == 0) return html.Substring(start, i - start + 1);
                }
            }
        }
        return null;
    }

    private static List<ImportedCollectionData> ParseMuseCollectionsJson(string jsonArray)
    {
        var result = new List<ImportedCollectionData>();
        using var doc = JsonDocument.Parse(jsonArray);
        if (doc.RootElement.ValueKind != JsonValueKind.Array) return result;

        var personal = new List<JsonElement>();
        var autoCols = new List<JsonElement>();

        foreach (var el in doc.RootElement.EnumerateArray())
        {
            if (el.ValueKind != JsonValueKind.Object) continue;
            var id = el.TryGetProperty("id", out var idEl) ? idEl.GetString() ?? "" : "";
            var privacy = el.TryGetProperty("privacy", out var pEl) ? (pEl.GetString() ?? "").ToLowerInvariant() : "";
            if (privacy == "auto" || id.Equals("ALL_MEDIA_AUTO_COLLECTION", StringComparison.OrdinalIgnoreCase))
                autoCols.Add(el);
            else
                personal.Add(el);
        }

        var assignedUrls = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        int colorIdx = 0;

        foreach (var colEl in personal)
        {
            var name = colEl.TryGetProperty("name", out var nEl) ? (nEl.GetString() ?? "").Trim() : "";
            if (string.IsNullOrWhiteSpace(name)) continue;

            var seenInCol = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var list = new List<ImportedItemData>();
            if (colEl.TryGetProperty("items", out var itemsEl) && itemsEl.ValueKind == JsonValueKind.Array)
            {
                foreach (var it in itemsEl.EnumerateArray())
                {
                    var item = ConvertMuseItem(it);
                    if (item != null && seenInCol.Add(item.CanonicalUrl))
                    {
                        list.Add(item);
                        assignedUrls.Add(item.CanonicalUrl);
                    }
                }
            }
            result.Add(new ImportedCollectionData(name, PastelCycle[colorIdx++ % PastelCycle.Length], false, list));
        }

        var uncategorized = new List<ImportedItemData>();
        foreach (var autoEl in autoCols)
        {
            if (!autoEl.TryGetProperty("items", out var itemsEl) || itemsEl.ValueKind != JsonValueKind.Array) continue;
            foreach (var it in itemsEl.EnumerateArray())
            {
                var item = ConvertMuseItem(it);
                if (item != null && assignedUrls.Add(item.CanonicalUrl))
                {
                    uncategorized.Add(item);
                }
            }
        }

        if (uncategorized.Count > 0)
        {
            result.Add(new ImportedCollectionData("ذخیره‌های عمومی", "mint", true, uncategorized));
        }

        return result;
    }

    private static ImportedItemData? ConvertMuseItem(JsonElement el)
    {
        if (el.ValueKind != JsonValueKind.Object) return null;
        var rawUrl = el.TryGetProperty("url", out var uEl) ? (uEl.GetString() ?? "").Trim() : "";
        var parsed = UrlParser.Parse(rawUrl);
        if (parsed == null) return null;

        var t = el.TryGetProperty("t", out var tEl) ? (tEl.GetString() ?? "").ToLowerInvariant() : "";
        var postType = t switch
        {
            "reel" => "REEL",
            "post" => "POST",
            "video" or "tv" or "igtv" => "TV",
            "story" => "STORY",
            _ => parsed.PostType
        };
        var author = el.TryGetProperty("u", out var aEl) ? (aEl.GetString() ?? "").Trim().TrimStart('@') : "";
        var cap = el.TryGetProperty("cap", out var cEl)
            ? (cEl.GetString() ?? "").Replace("\u2068", "").Replace("\u2069", "").Trim()
            : "";
        var dateStr = el.TryGetProperty("date", out var dEl) ? dEl.GetString() ?? "" : "";
        long savedAt = DateTime.TryParseExact(dateStr, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var dt)
            ? new DateTimeOffset(dt).ToUnixTimeMilliseconds()
            : DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        bool isVideo = postType is "REEL" or "TV" or "YOUTUBE" or "YOUTUBE_SHORT";
        return new ImportedItemData(parsed.OriginalUrl, parsed.CanonicalUrl, parsed.Shortcode, postType, cap, author, isVideo, savedAt);
    }

    private static List<ImportedCollectionData> ParseOfficialInstagramJson(string rawJson)
    {
        var cols = new List<ImportedCollectionData>();
        try
        {
            using var doc = JsonDocument.Parse(rawJson);
            var root = doc.RootElement;
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            int colorIdx = 0;

            if (root.TryGetProperty("saved_saved_collections", out var colArr) && colArr.ValueKind == JsonValueKind.Array)
            {
                string currentName = "ذخیره‌های عمومی";
                var currentItems = new List<ImportedItemData>();
                void Flush()
                {
                    if (currentItems.Count > 0)
                    {
                        cols.Add(new ImportedCollectionData(currentName, PastelCycle[colorIdx++ % PastelCycle.Length], currentName == "ذخیره‌های عمومی", currentItems.ToList()));
                        currentItems.Clear();
                    }
                }
                foreach (var entry in colArr.EnumerateArray())
                {
                    var title = entry.TryGetProperty("title", out var tEl) ? tEl.GetString() ?? "" : "";
                    if (!entry.TryGetProperty("string_map_data", out var smd) || smd.ValueKind != JsonValueKind.Object) continue;
                    if (title.Equals("Collection", StringComparison.OrdinalIgnoreCase) && smd.TryGetProperty("Name", out var nEl))
                    {
                        Flush();
                        var n = nEl.TryGetProperty("value", out var vEl) ? (vEl.GetString() ?? "").Trim() : "";
                        currentName = string.IsNullOrWhiteSpace(n) ? "ذخیره‌های عمومی" : n;
                    }
                    else if (smd.TryGetProperty("Name", out var itemNameEl))
                    {
                        var href = itemNameEl.TryGetProperty("href", out var hEl) ? hEl.GetString() ?? "" : "";
                        var parsed = UrlParser.Parse(href);
                        if (parsed == null || !seen.Add(parsed.CanonicalUrl)) continue;
                        var author = itemNameEl.TryGetProperty("value", out var vEl) ? (vEl.GetString() ?? "").Trim().TrimStart('@') : "";
                        long ts = smd.TryGetProperty("Added Time", out var atEl) && atEl.TryGetProperty("timestamp", out var tsEl) && tsEl.TryGetInt64(out var sec)
                            ? sec * 1000L : DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
                        currentItems.Add(new ImportedItemData(parsed.OriginalUrl, parsed.CanonicalUrl, parsed.Shortcode, parsed.PostType, "", author, parsed.PostType is "REEL" or "TV", ts));
                    }
                }
                Flush();
            }

            if (root.TryGetProperty("saved_saved_media", out var mediaArr) && mediaArr.ValueKind == JsonValueKind.Array)
            {
                var items = new List<ImportedItemData>();
                foreach (var entry in mediaArr.EnumerateArray())
                {
                    var author = entry.TryGetProperty("title", out var tEl) ? (tEl.GetString() ?? "").Trim().TrimStart('@') : "";
                    if (!entry.TryGetProperty("string_map_data", out var smd) || !smd.TryGetProperty("Saved on", out var so)) continue;
                    var href = so.TryGetProperty("href", out var hEl) ? hEl.GetString() ?? "" : "";
                    var parsed = UrlParser.Parse(href);
                    if (parsed == null || !seen.Add(parsed.CanonicalUrl)) continue;
                    long ts = so.TryGetProperty("timestamp", out var tsEl) && tsEl.TryGetInt64(out var sec) ? sec * 1000L : DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
                    items.Add(new ImportedItemData(parsed.OriginalUrl, parsed.CanonicalUrl, parsed.Shortcode, parsed.PostType, "", author, parsed.PostType is "REEL" or "TV", ts));
                }
                if (items.Count > 0) cols.Add(new ImportedCollectionData("ذخیره‌های عمومی", "mint", true, items));
            }
        }
        catch { }
        return cols;
    }

    private static List<ImportedCollectionData> ParseGenericHtmlLinks(string html)
    {
        var matches = Regex.Matches(
            html,
            @"https?://(?:www\.|m\.)?(?:instagram\.com/(?:reel|reels|p|tv|stories)/[A-Za-z0-9_\-]+/?|youtu\.be/[A-Za-z0-9_\-]{11}|youtube\.com/(?:watch\?v=|shorts/)[A-Za-z0-9_\-]{11})",
            RegexOptions.IgnoreCase
        );
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var items = new List<ImportedItemData>();
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        foreach (Match m in matches)
        {
            var parsed = UrlParser.Parse(m.Value);
            if (parsed == null || !seen.Add(parsed.CanonicalUrl)) continue;
            items.Add(new ImportedItemData(parsed.OriginalUrl, parsed.CanonicalUrl, parsed.Shortcode, parsed.PostType, "", "", parsed.PostType is "REEL" or "TV" or "YOUTUBE" or "YOUTUBE_SHORT", now));
        }
        return items.Count == 0 ? [] : [new ImportedCollectionData("ذخیره‌های عمومی", "mint", true, items)];
    }
}
