using System.Text.Json.Serialization;

namespace KhsSaveWindows.Models;

public sealed class CollectionModel
{
    public string SyncId { get; set; } = Guid.NewGuid().ToString();
    public string Name { get; set; } = string.Empty;
    public string ColorKey { get; set; } = "mint";
    public bool IsDefault { get; set; }
    public long CreatedAt { get; set; } = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    public long UpdatedAt { get; set; } = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    public long? DeletedAt { get; set; }
}

public sealed class MediaSlideModel
{
    public int Index { get; set; }
    public string RemoteUrl { get; set; } = string.Empty;
    public string? ThumbnailUrl { get; set; }
    public bool IsVideo { get; set; }
    public string? LocalRelPath { get; set; }
    public long FileSizeBytes { get; set; }

    [JsonIgnore]
    public bool IsDownloaded => !string.IsNullOrWhiteSpace(LocalRelPath);
}

public sealed class SavedItemModel
{
    public string SyncId { get; set; } = Guid.NewGuid().ToString();
    public string? CollectionSyncId { get; set; }
    public string OriginalUrl { get; set; } = string.Empty;
    public string CanonicalUrl { get; set; } = string.Empty;
    public string? Shortcode { get; set; }
    public string PostType { get; set; } = "REEL"; // REEL, POST, STORY, TV, YOUTUBE, YOUTUBE_SHORT, LINK
    public string Title { get; set; } = string.Empty;
    public string Caption { get; set; } = string.Empty;
    public string AuthorUsername { get; set; } = string.Empty;
    public string? RemoteThumbnailUrl { get; set; }
    public bool IsVideo { get; set; } = true;
    public long SavedAt { get; set; } = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    public long UpdatedAt { get; set; } = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    public long? DeletedAt { get; set; }
    public long? PinnedAt { get; set; }

    [JsonIgnore]
    public bool IsPinned => PinnedAt != null;

    // Local portable offline file state (relative to portable data/ folder for true portability!)
    public string DownloadStatus { get; set; } = "NONE"; // NONE, DOWNLOADING, COMPLETED, FAILED
    public int DownloadProgress { get; set; }
    public string? LocalMediaRelPath { get; set; }
    public string? LocalThumbnailRelPath { get; set; }
    public long FileSizeBytes { get; set; }
    public string? DownloadError { get; set; }
    public List<MediaSlideModel> Slides { get; set; } = new();

    [JsonIgnore]
    public bool IsYouTube => PostType is "YOUTUBE" or "YOUTUBE_SHORT";

    [JsonIgnore]
    public bool IsTwitter => PostType == "X_POST";

    [JsonIgnore]
    public int DownloadedSlidesCount => Slides.Count(s => s.IsDownloaded);

    [JsonIgnore]
    public bool IsOfflineReady => (DownloadStatus == "COMPLETED" && !string.IsNullOrWhiteSpace(LocalMediaRelPath)) ||
                                  Slides.Any(s => s.IsDownloaded);

    [JsonIgnore]
    public string DisplayTitle
    {
        get
        {
            if (!string.IsNullOrWhiteSpace(Title)) return Title;
            if (!string.IsNullOrWhiteSpace(Caption))
            {
                var first = Caption.Split('\n')[0].Trim();
                return first.Length > 72 ? first[..72] + "…" : first;
            }
            if (!string.IsNullOrWhiteSpace(AuthorUsername))
                return IsYouTube ? AuthorUsername : "@" + AuthorUsername;
            if (!string.IsNullOrWhiteSpace(Shortcode))
                return $"{PostTypeLabelFa} • {Shortcode}";
            return CanonicalUrl;
        }
    }

    [JsonIgnore]
    public string PostTypeLabelFa => PostType switch
    {
        "REEL" => "ریلز",
        "POST" => "پست",
        "STORY" => "استوری",
        "TV" => "ویدیو",
        "YOUTUBE" => "یوتیوب",
        "YOUTUBE_SHORT" => "شورتس یوتیوب",
        "X_POST" => "پست X (توییتر)",
        _ => "لینک"
    };
}

public sealed class AppSettings
{
    public bool DarkTheme { get; set; }
    public int YouTubeQualityHeight { get; set; } = 720; // 360, 720 (default), 1080
    public string SyncServerUrl { get; set; } = "https://save.aminkhs.com";
    public string AuthToken { get; set; } = string.Empty;
    public string AuthUsername { get; set; } = string.Empty;
    public long LastSyncAt { get; set; }
    public string LastSyncStatus { get; set; } = string.Empty;
    public string CustomResolverUrl { get; set; } = string.Empty;
    public string InstagramCookie { get; set; } = string.Empty;

    [JsonIgnore]
    public bool IsLoggedIn => !string.IsNullOrWhiteSpace(AuthToken) && !string.IsNullOrWhiteSpace(AuthUsername);

    [JsonIgnore]
    public int NormalizedYouTubeQuality => YouTubeQualityHeight is 360 or 720 or 1080 ? YouTubeQualityHeight : 720;

    [JsonIgnore]
    public string YouTubeDownloadingLabelFa => NormalizedYouTubeQuality switch
    {
        360 => "360p",
        1080 => "1080p Full HD",
        _ => "720p (پیش‌فرض)"
    };
}

public sealed class PortableDatabase
{
    public int Version { get; set; } = 1;
    public AppSettings Settings { get; set; } = new();
    public List<CollectionModel> Collections { get; set; } = new();
    public List<SavedItemModel> Items { get; set; } = new();
}

public static class FormatHelpers
{
    public static string FormatBytes(long bytes)
    {
        if (bytes <= 0) return "0 B";
        double kb = bytes / 1024.0;
        double mb = kb / 1024.0;
        double gb = mb / 1024.0;
        if (gb >= 1.0) return $"{gb:0.00} GB";
        if (mb >= 1.0) return $"{mb:0.0} MB";
        if (kb >= 1.0) return $"{kb:0} KB";
        return $"{bytes} B";
    }
}
