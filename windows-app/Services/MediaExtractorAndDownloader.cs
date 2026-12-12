using System.IO;
using System.Net.Http;
using System.Numerics;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using KhsSaveWindows.Models;

namespace KhsSaveWindows.Services;

public sealed record ExtractedSlideInfo(
    string MediaUrl,
    string? ThumbnailUrl = null,
    bool IsVideo = false
);

public sealed record ExtractedMediaResult(
    string? MediaUrl = null,
    string? AudioUrl = null,
    string? FallbackProgressiveUrl = null,
    string? ThumbnailUrl = null,
    string Title = "",
    string Caption = "",
    string AuthorUsername = "",
    bool IsVideo = true,
    string? DownloadUserAgent = null,
    string? DownloadReferer = null,
    string? VideoQualityLabel = null,
    List<ExtractedSlideInfo>? Slides = null,
    string? FailureHint = null
);

/// <summary>
/// Extracts and downloads Instagram Reels/Posts (via Polaris Relay GraphQL + oEmbed)
/// and YouTube Videos/Shorts (via InnerTube ANDROID progressive MP4) directly in C#.
/// </summary>
public sealed class MediaExtractorAndDownloader
{
    private const string DesktopUa =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
    private const string IgAppId = "936619743392459";
    private const string IgAsbdId = "129477";
    private const string DefaultLsd = "AVqbxe3J_YA";
    private const string PolarisDocId = "27130156389949648";
    private const string PolarisFriendly = "PolarisLoggedOutDesktopWWWPostRootContentQuery";
    private const string ShortcodeAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

    private readonly HttpClient _http;

    public MediaExtractorAndDownloader()
    {
        var handler = new HttpClientHandler { AllowAutoRedirect = true };
        _http = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(120) };
    }

    public static string? ShortcodeToMediaId(string shortcode)
    {
        var clean = shortcode.Trim();
        if (clean.Length == 0) return null;
        BigInteger pk = BigInteger.Zero;
        BigInteger b = new(64);
        foreach (var ch in clean)
        {
            var idx = ShortcodeAlphabet.IndexOf(ch);
            if (idx < 0) return null;
            pk = pk * b + idx;
        }
        return pk.ToString();
    }

    public async Task<ExtractedMediaResult> ExtractAsync(
        SavedItemModel item,
        AppSettings settings,
        CancellationToken ct = default)
    {
        var parsed = UrlParser.Parse(item.CanonicalUrl);
        if (parsed?.IsDirectMedia == true)
        {
            var isVid = Regex.IsMatch(item.CanonicalUrl, @"\.(mp4|mov|webm|m4v)(\?.*)?$", RegexOptions.IgnoreCase);
            return new ExtractedMediaResult(MediaUrl: item.CanonicalUrl, ThumbnailUrl: isVid ? null : item.CanonicalUrl, IsVideo: isVid);
        }

        // Optional custom Cobalt resolver configured in Settings
        if (!string.IsNullOrWhiteSpace(settings.CustomResolverUrl))
        {
            var custom = await TryCustomResolverAsync(settings.CustomResolverUrl, item.CanonicalUrl, ct);
            if (custom?.MediaUrl != null) return custom;
        }

        if (parsed?.IsYouTube == true || item.IsYouTube)
        {
            var videoId = item.Shortcode ?? parsed?.Shortcode;
            if (!string.IsNullOrWhiteSpace(videoId))
                return await ExtractYouTubeAsync(videoId, item.CanonicalUrl, settings.NormalizedYouTubeQuality, ct);
        }

        if (parsed?.IsTwitter == true || item.IsTwitter)
        {
            var tweetId = item.Shortcode ?? parsed?.Shortcode;
            if (!string.IsNullOrWhiteSpace(tweetId))
                return await ExtractXAsync(tweetId, item.CanonicalUrl, ct);
        }

        return await ExtractInstagramAsync(item.CanonicalUrl, item.Shortcode ?? parsed?.Shortcode, settings.InstagramCookie, ct);
    }

    private async Task<ExtractedMediaResult> ExtractInstagramAsync(
        string canonicalUrl,
        string? shortcode,
        string cookie,
        CancellationToken ct)
    {
        var workingUrl = canonicalUrl;
        if (workingUrl.Contains("/share/", StringComparison.OrdinalIgnoreCase))
        {
            try
            {
                using var req = new HttpRequestMessage(HttpMethod.Get, workingUrl);
                req.Headers.TryAddWithoutValidation("User-Agent", DesktopUa);
                using var resp = await _http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
                var finalUrl = resp.RequestMessage?.RequestUri?.ToString();
                if (!string.IsNullOrWhiteSpace(finalUrl))
                {
                    var reParsed = UrlParser.Parse(finalUrl);
                    if (reParsed != null)
                    {
                        workingUrl = reParsed.CanonicalUrl;
                        shortcode = reParsed.Shortcode ?? shortcode;
                    }
                }
            }
            catch { }
        }

        string? mediaPk = !string.IsNullOrWhiteSpace(shortcode) ? ShortcodeToMediaId(shortcode) : null;
        string? bestThumb = null;
        string bestCaption = "";
        string bestAuthor = "";

        // oEmbed metadata enrichment
        try
        {
            var oembedUrl = $"https://www.instagram.com/api/v1/oembed/?url={Uri.EscapeDataString(workingUrl)}";
            using var oReq = new HttpRequestMessage(HttpMethod.Get, oembedUrl);
            oReq.Headers.TryAddWithoutValidation("User-Agent", DesktopUa);
            oReq.Headers.TryAddWithoutValidation("X-IG-App-ID", IgAppId);
            using var oResp = await _http.SendAsync(oReq, ct);
            if (oResp.IsSuccessStatusCode)
            {
                var raw = await oResp.Content.ReadAsStringAsync(ct);
                using var doc = JsonDocument.Parse(raw);
                var r = doc.RootElement;
                if (r.TryGetProperty("media_id", out var mid))
                {
                    var pkPart = (mid.GetString() ?? "").Split('_')[0];
                    if (pkPart.Length > 0 && pkPart.All(char.IsDigit)) mediaPk = pkPart;
                }
                if (r.TryGetProperty("thumbnail_url", out var th)) bestThumb = th.GetString();
                if (r.TryGetProperty("title", out var tt)) bestCaption = tt.GetString() ?? "";
                if (r.TryGetProperty("author_name", out var au)) bestAuthor = au.GetString() ?? "";
            }
        }
        catch { }

        if (!string.IsNullOrWhiteSpace(mediaPk))
        {
            var gql = await QueryPolarisGraphQlAsync(mediaPk, workingUrl, DefaultLsd, cookie, ct);
            if (gql?.MediaUrl != null)
            {
                return gql with
                {
                    ThumbnailUrl = gql.ThumbnailUrl ?? bestThumb,
                    Caption = string.IsNullOrWhiteSpace(gql.Caption) ? bestCaption : gql.Caption,
                    AuthorUsername = string.IsNullOrWhiteSpace(gql.AuthorUsername) ? bestAuthor : gql.AuthorUsername,
                    DownloadUserAgent = DesktopUa,
                    DownloadReferer = "https://www.instagram.com/"
                };
            }
        }

        return new ExtractedMediaResult(
            ThumbnailUrl: bestThumb,
            Caption: bestCaption,
            AuthorUsername: bestAuthor,
            FailureHint: "دسترسی به فایل ویدیو از اینستاگرام ممکن نشد (پست خصوصی یا قطع بودن VPN)."
        );
    }

    private async Task<ExtractedMediaResult?> QueryPolarisGraphQlAsync(
        string mediaPk,
        string refererUrl,
        string lsd,
        string cookie,
        CancellationToken ct)
    {
        try
        {
            var varsJson = JsonSerializer.Serialize(new { media_id = mediaPk });
            var form = new FormUrlEncodedContent(new Dictionary<string, string>
            {
                ["av"] = "0",
                ["__d"] = "www",
                ["__user"] = "0",
                ["__a"] = "1",
                ["lsd"] = lsd,
                ["fb_api_caller_class"] = "RelayModern",
                ["fb_api_req_friendly_name"] = PolarisFriendly,
                ["server_timestamps"] = "true",
                ["variables"] = varsJson,
                ["doc_id"] = PolarisDocId
            });

            using var req = new HttpRequestMessage(HttpMethod.Post, "https://www.instagram.com/api/graphql")
            {
                Content = form
            };
            req.Headers.TryAddWithoutValidation("User-Agent", DesktopUa);
            req.Headers.TryAddWithoutValidation("Accept", "*/*");
            req.Headers.TryAddWithoutValidation("X-IG-App-ID", IgAppId);
            req.Headers.TryAddWithoutValidation("X-FB-LSD", lsd);
            req.Headers.TryAddWithoutValidation("X-ASBD-ID", IgAsbdId);
            req.Headers.TryAddWithoutValidation("X-FB-Friendly-Name", PolarisFriendly);
            req.Headers.TryAddWithoutValidation("Sec-Fetch-Site", "same-origin");
            req.Headers.TryAddWithoutValidation("Sec-Fetch-Mode", "cors");
            req.Headers.TryAddWithoutValidation("Sec-Fetch-Dest", "empty");
            req.Headers.TryAddWithoutValidation("Origin", "https://www.instagram.com");
            req.Headers.TryAddWithoutValidation("Referer", refererUrl);
            if (!string.IsNullOrWhiteSpace(cookie))
                req.Headers.TryAddWithoutValidation("Cookie", cookie);

            using var resp = await _http.SendAsync(req, ct);
            if (!resp.IsSuccessStatusCode) return null;
            var raw = (await resp.Content.ReadAsStringAsync(ct)).Trim();
            if (raw.StartsWith("for (;;);")) raw = raw[9..].Trim();

            using var doc = JsonDocument.Parse(raw);
            if (!doc.RootElement.TryGetProperty("data", out var data)) return null;
            if (!data.TryGetProperty("xig_polaris_media", out var polaris)) return null;
            var node = polaris.TryGetProperty("if_not_gated_logged_out", out var inner) && inner.ValueKind == JsonValueKind.Object
                ? inner
                : polaris;

            string author = "";
            if (node.TryGetProperty("user", out var u) && u.TryGetProperty("username", out var un))
                author = un.GetString() ?? "";
            string caption = "";
            if (node.TryGetProperty("caption", out var cap) && cap.ValueKind == JsonValueKind.Object && cap.TryGetProperty("text", out var txt))
                caption = txt.GetString() ?? "";

            var slides = new List<ExtractedSlideInfo>();
            if (node.TryGetProperty("carousel_media", out var car) && car.ValueKind == JsonValueKind.Array)
            {
                foreach (var slide in car.EnumerateArray())
                {
                    var sv = PickBestIgVideo(slide);
                    var si = PickBestIgImage(slide);
                    var sm = sv ?? si;
                    if (!string.IsNullOrWhiteSpace(sm))
                        slides.Add(new ExtractedSlideInfo(sm, si, sv != null));
                }
            }

            if (slides.Count == 0)
            {
                string? videoUrl = PickBestIgVideo(node);
                string? thumbUrl = PickBestIgImage(node);
                var single = videoUrl ?? thumbUrl;
                if (!string.IsNullOrWhiteSpace(single))
                    slides.Add(new ExtractedSlideInfo(single, thumbUrl, videoUrl != null));
            }

            var first = slides.FirstOrDefault();
            if (first == null) return null;
            return new ExtractedMediaResult(
                MediaUrl: first.MediaUrl,
                ThumbnailUrl: first.ThumbnailUrl ?? PickBestIgImage(node),
                Caption: caption.Trim(),
                AuthorUsername: author.Trim(),
                IsVideo: first.IsVideo,
                Slides: slides
            );
        }
        catch
        {
            return null;
        }
    }

    private static string? PickBestIgVideo(JsonElement node)
    {
        if (node.TryGetProperty("video_versions", out var vv) && vv.ValueKind == JsonValueKind.Array)
        {
            string? best = null;
            long bestScore = -1;
            int idx = 0;
            foreach (var v in vv.EnumerateArray())
            {
                idx++;
                if (!v.TryGetProperty("url", out var uEl)) continue;
                var url = uEl.GetString();
                if (string.IsNullOrWhiteSpace(url) || !url.StartsWith("http")) continue;
                var type = v.TryGetProperty("type", out var tEl) && tEl.TryGetInt32(out var tv) ? tv : 0;
                var score = type == 101 ? 10_000_000L : (1000L - idx);
                if (score > bestScore) { bestScore = score; best = url; }
            }
            if (best != null) return best;
        }
        return node.TryGetProperty("video_url", out var vu) ? vu.GetString() : null;
    }

    private static string? PickBestIgImage(JsonElement node)
    {
        if (node.TryGetProperty("image_versions2", out var iv) &&
            iv.TryGetProperty("candidates", out var cands) &&
            cands.ValueKind == JsonValueKind.Array)
        {
            foreach (var c in cands.EnumerateArray())
            {
                if (c.TryGetProperty("url", out var uEl))
                {
                    var url = uEl.GetString();
                    if (!string.IsNullOrWhiteSpace(url) && url.StartsWith("http")) return url;
                }
            }
        }
        return node.TryGetProperty("display_uri", out var du) ? du.GetString() : null;
    }

    private sealed record InnerTubeClientCfg(
        string ClientName,
        string ClientIdHeader,
        string ClientVersion,
        string UserAgent,
        string OsName,
        string OsVersion,
        int? AndroidSdkVersion = null,
        string? DeviceMake = null,
        string? DeviceModel = null
    );

    private static readonly InnerTubeClientCfg[] YouTubeClients =
    {
        new("ANDROID", "3", "20.10.38", "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip", "Android", "14", 34),
        new("IOS", "5", "20.10.4", "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)", "iPhone", "18.3.2.22D82", null, "Apple", "iPhone16,2"),
        new("ANDROID_VR", "28", "1.65.10", "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip", "Android", "12L", 32, "Oculus", "Quest 3")
    };

    private async Task<ExtractedMediaResult> ExtractYouTubeAsync(string videoId, string canonicalUrl, int maxHeight, CancellationToken ct)
    {
        string visitorData = "";
        try
        {
            using var swReq = new HttpRequestMessage(HttpMethod.Get, "https://www.youtube.com/sw.js_data");
            swReq.Headers.TryAddWithoutValidation("User-Agent", DesktopUa);
            using var swResp = await _http.SendAsync(swReq, ct);
            if (swResp.IsSuccessStatusCode)
            {
                var swText = await swResp.Content.ReadAsStringAsync(ct);
                var m = Regex.Match(swText, @"""(Cg[A-Za-z0-9_\-%]{15,})""");
                if (m.Success) visitorData = m.Groups[1].Value;
            }
        }
        catch { }

        foreach (var cfg in YouTubeClients)
        {
            try
            {
                var clientDict = new Dictionary<string, object>
                {
                    ["clientName"] = cfg.ClientName,
                    ["clientVersion"] = cfg.ClientVersion,
                    ["hl"] = "en",
                    ["gl"] = "US",
                    ["osName"] = cfg.OsName,
                    ["osVersion"] = cfg.OsVersion
                };
                if (!string.IsNullOrWhiteSpace(visitorData)) clientDict["visitorData"] = visitorData;
                if (cfg.AndroidSdkVersion.HasValue) clientDict["androidSdkVersion"] = cfg.AndroidSdkVersion.Value;
                if (!string.IsNullOrWhiteSpace(cfg.DeviceMake)) clientDict["deviceMake"] = cfg.DeviceMake;
                if (!string.IsNullOrWhiteSpace(cfg.DeviceModel)) clientDict["deviceModel"] = cfg.DeviceModel;

                var payload = JsonSerializer.Serialize(new
                {
                    videoId,
                    context = new { client = clientDict },
                    contentCheckOk = true,
                    racyCheckOk = true
                });

                using var req = new HttpRequestMessage(HttpMethod.Post, "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")
                {
                    Content = new StringContent(payload, Encoding.UTF8, "application/json")
                };
                req.Headers.TryAddWithoutValidation("User-Agent", cfg.UserAgent);
                req.Headers.TryAddWithoutValidation("X-YouTube-Client-Name", cfg.ClientIdHeader);
                req.Headers.TryAddWithoutValidation("X-YouTube-Client-Version", cfg.ClientVersion);
                if (!string.IsNullOrWhiteSpace(visitorData))
                    req.Headers.TryAddWithoutValidation("X-Goog-Visitor-Id", visitorData);
                req.Headers.TryAddWithoutValidation("Origin", "https://www.youtube.com");

                using var resp = await _http.SendAsync(req, ct);
                if (!resp.IsSuccessStatusCode) continue;

                var raw = await resp.Content.ReadAsStringAsync(ct);
                using var doc = JsonDocument.Parse(raw);
                var root = doc.RootElement;
                var status = root.TryGetProperty("playabilityStatus", out var ps) && ps.TryGetProperty("status", out var st)
                    ? st.GetString() : "";
                if (status != "OK") continue;

                var title = root.TryGetProperty("videoDetails", out var vd) && vd.TryGetProperty("title", out var t) ? t.GetString() ?? "" : "";
                var author = vd.ValueKind == JsonValueKind.Object && vd.TryGetProperty("author", out var a) ? a.GetString() ?? "" : "";
                var desc = vd.ValueKind == JsonValueKind.Object && vd.TryGetProperty("shortDescription", out var d) ? (d.GetString() ?? "") : "";
                var thumb = $"https://i.ytimg.com/vi/{videoId}/hqdefault.jpg";

                if (!root.TryGetProperty("streamingData", out var sd)) continue;

                // 1. Progressive MP4 streams
                string? bestProg = null;
                int bestProgH = -1;
                if (sd.TryGetProperty("formats", out var fmts) && fmts.ValueKind == JsonValueKind.Array)
                {
                    foreach (var f in fmts.EnumerateArray())
                    {
                        var url = f.TryGetProperty("url", out var u) ? u.GetString() : null;
                        var mime = f.TryGetProperty("mimeType", out var mi) ? (mi.GetString() ?? "").ToLowerInvariant() : "";
                        if (string.IsNullOrWhiteSpace(url) || !url.StartsWith("http") || !mime.StartsWith("video/mp4")) continue;
                        var h = f.TryGetProperty("height", out var he) && he.TryGetInt32(out var hv) ? hv : 0;
                        if (h <= maxHeight && h > bestProgH) { bestProgH = h; bestProg = url; }
                    }
                    if (bestProg == null)
                    {
                        foreach (var f in fmts.EnumerateArray())
                        {
                            var url = f.TryGetProperty("url", out var u) ? u.GetString() : null;
                            var mime = f.TryGetProperty("mimeType", out var mi) ? (mi.GetString() ?? "").ToLowerInvariant() : "";
                            if (string.IsNullOrWhiteSpace(url) || !url.StartsWith("http") || !mime.StartsWith("video/mp4")) continue;
                            var h = f.TryGetProperty("height", out var he) && he.TryGetInt32(out var hv) ? hv : 0;
                            if (bestProgH < 0 || h < bestProgH) { bestProgH = h; bestProg = url; }
                        }
                    }
                }

                // 2. Adaptive H.264 (avc1, up to maxHeight: 720p or 1080p) + AAC (mp4a)
                string? bestAdaptVid = null;
                int bestAdaptH = -1;
                long bestAdaptScore = -1;
                string? bestAdaptAud = null;
                int bestAudBitrate = -1;

                if (maxHeight > 360 && sd.TryGetProperty("adaptiveFormats", out var afmts) && afmts.ValueKind == JsonValueKind.Array)
                {
                    foreach (var f in afmts.EnumerateArray())
                    {
                        var url = f.TryGetProperty("url", out var u) ? u.GetString() : null;
                        if (string.IsNullOrWhiteSpace(url) || !url.StartsWith("http")) continue;
                        var mime = f.TryGetProperty("mimeType", out var mi) ? (mi.GetString() ?? "").ToLowerInvariant() : "";
                        var h = f.TryGetProperty("height", out var he) && he.TryGetInt32(out var hv) ? hv : 0;
                        var bitrate = f.TryGetProperty("bitrate", out var br) && br.TryGetInt32(out var brv) ? brv : 0;
                        var itag = f.TryGetProperty("itag", out var it) && it.TryGetInt32(out var itv) ? itv : 0;

                        if (mime.StartsWith("video/mp4") && mime.Contains("avc1") && h > 360 && h <= maxHeight)
                        {
                            long stdBonus = itag is 137 or 136 ? 500_000_000L : itag is 299 or 298 ? 400_000_000L : 0L;
                            long score = (h * 1_000_000_000L) + stdBonus + bitrate;
                            if (score > bestAdaptScore)
                            {
                                bestAdaptScore = score;
                                bestAdaptH = h;
                                bestAdaptVid = url;
                            }
                        }
                        else if (mime.StartsWith("audio/mp4") && mime.Contains("mp4a"))
                        {
                            bool preferred = itag == 140;
                            if (preferred || (bestAdaptAud == null && bitrate > bestAudBitrate) || (bestAudBitrate < 128_000 && bitrate > bestAudBitrate))
                            {
                                bestAudBitrate = preferred ? 1_000_000 : bitrate;
                                bestAdaptAud = url;
                            }
                        }
                    }
                }

                bool useProgDirect = !string.IsNullOrWhiteSpace(bestProg) && bestProgH >= maxHeight;
                bool useAdaptive = !useProgDirect &&
                                   !string.IsNullOrWhiteSpace(bestAdaptVid) &&
                                   !string.IsNullOrWhiteSpace(bestAdaptAud) &&
                                   bestAdaptH > bestProgH;

                var chosenUrl = useProgDirect ? bestProg : useAdaptive ? bestAdaptVid : bestProg;
                if (string.IsNullOrWhiteSpace(chosenUrl)) continue;

                int chosenH = useProgDirect ? bestProgH : useAdaptive ? bestAdaptH : bestProgH;
                return new ExtractedMediaResult(
                    MediaUrl: chosenUrl,
                    AudioUrl: useAdaptive ? bestAdaptAud : null,
                    FallbackProgressiveUrl: useAdaptive ? bestProg : null,
                    ThumbnailUrl: thumb,
                    Title: title.Trim(),
                    Caption: desc.Length > 350 ? desc[..350] : desc,
                    AuthorUsername: author.Trim(),
                    IsVideo: true,
                    DownloadUserAgent: cfg.UserAgent,
                    DownloadReferer: "https://www.youtube.com/",
                    VideoQualityLabel: chosenH > 0 ? $"{chosenH}p" : $"{maxHeight}p"
                );
            }
            catch { }
        }

        return new ExtractedMediaResult(
            ThumbnailUrl: $"https://i.ytimg.com/vi/{videoId}/hqdefault.jpg",
            FailureHint: "دسترسی به استریم ویدیوی یوتیوب ممکن نشد. اتصال اینترنت یا VPN را بررسی کنید."
        );
    }

    private async Task<ExtractedMediaResult> ExtractXAsync(string tweetId, string canonicalUrl, CancellationToken ct)
    {
        // Strategy 1: Official Twitter Syndication API
        ExtractedMediaResult? metaFallback = null;
        try
        {
            string token = "a";
            if (double.TryParse(tweetId, System.Globalization.CultureInfo.InvariantCulture, out var idNum))
            {
                long v = (long)((idNum / 1e15) * Math.PI);
                if (v > 0) token = ToBase36(v).Replace("0", "");
                if (string.IsNullOrWhiteSpace(token)) token = "a";
            }

            using var req = new HttpRequestMessage(HttpMethod.Get, $"https://cdn.syndication.twimg.com/tweet-result?id={tweetId}&lang=en&token={token}");
            req.Headers.TryAddWithoutValidation("User-Agent", DesktopUa);
            req.Headers.TryAddWithoutValidation("Accept", "application/json");
            using var resp = await _http.SendAsync(req, ct);
            if (resp.IsSuccessStatusCode)
            {
                using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync(ct));
                var root = doc.RootElement;
                var author = root.TryGetProperty("user", out var u) && u.TryGetProperty("screen_name", out var sn) ? (sn.GetString() ?? "").Trim() : "";
                var rawText = root.TryGetProperty("text", out var tx) ? (tx.GetString() ?? "").Trim() : "";
                var cleanText = Regex.Replace(rawText, @"\s*https://t\.co/[A-Za-z0-9]+$", "").Trim();
                var title = cleanText.Split('\n')[0];
                if (title.Length > 90) title = title[..90];

                var slides = ExtractXSlidesFromSyndication(root);
                if (slides.Count == 0 && root.TryGetProperty("quoted_tweet", out var qt) && qt.ValueKind == JsonValueKind.Object)
                    slides = ExtractXSlidesFromSyndication(qt);

                if (slides.Count > 0)
                {
                    var first = slides[0];
                    return new ExtractedMediaResult(
                        MediaUrl: first.MediaUrl,
                        ThumbnailUrl: first.ThumbnailUrl ?? (!first.IsVideo ? first.MediaUrl : null),
                        Title: title,
                        Caption: cleanText,
                        AuthorUsername: author,
                        IsVideo: first.IsVideo,
                        DownloadUserAgent: DesktopUa,
                        DownloadReferer: "https://x.com/",
                        Slides: slides
                    );
                }
                if (!string.IsNullOrWhiteSpace(author) || !string.IsNullOrWhiteSpace(cleanText))
                {
                    metaFallback = new ExtractedMediaResult(
                        Title: title,
                        Caption: cleanText,
                        AuthorUsername: author,
                        IsVideo: false,
                        FailureHint: "این پست X/توییتر فاقد ویدیو یا تصویر قابل دانلود است."
                    );
                }
            }
        }
        catch { }

        // Strategy 2: FxTwitter public API fallback
        try
        {
            var mUser = Regex.Match(canonicalUrl, @"x\.com/([^/]+)/status/", RegexOptions.IgnoreCase);
            var user = mUser.Success && !string.IsNullOrWhiteSpace(mUser.Groups[1].Value) ? mUser.Groups[1].Value : "i";
            using var req = new HttpRequestMessage(HttpMethod.Get, $"https://api.fxtwitter.com/{user}/status/{tweetId}");
            req.Headers.TryAddWithoutValidation("User-Agent", DesktopUa);
            req.Headers.TryAddWithoutValidation("Accept", "application/json");
            using var resp = await _http.SendAsync(req, ct);
            if (resp.IsSuccessStatusCode)
            {
                using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync(ct));
                if (doc.RootElement.TryGetProperty("tweet", out var tweet))
                {
                    var author = tweet.TryGetProperty("author", out var a) && a.TryGetProperty("screen_name", out var sn) ? (sn.GetString() ?? "").Trim() : "";
                    var rawText = tweet.TryGetProperty("text", out var tx) ? (tx.GetString() ?? "").Trim() : "";
                    var cleanText = Regex.Replace(rawText, @"\s*https://t\.co/[A-Za-z0-9]+$", "").Trim();
                    var title = cleanText.Split('\n')[0];
                    if (title.Length > 90) title = title[..90];

                    JsonElement mediaEl = default;
                    bool hasMedia = tweet.TryGetProperty("media", out mediaEl) && mediaEl.ValueKind == JsonValueKind.Object;
                    if (!hasMedia && tweet.TryGetProperty("quote", out var q) && q.ValueKind == JsonValueKind.Object)
                        hasMedia = q.TryGetProperty("media", out mediaEl) && mediaEl.ValueKind == JsonValueKind.Object;

                    if (hasMedia)
                    {
                        var slides = new List<ExtractedSlideInfo>();
                        if (mediaEl.TryGetProperty("all", out var allArr) && allArr.ValueKind == JsonValueKind.Array)
                        {
                            foreach (var m in allArr.EnumerateArray())
                            {
                                var mt = m.TryGetProperty("type", out var te) ? (te.GetString() ?? "").ToLowerInvariant() : "";
                                if (mt is "video" or "gif")
                                {
                                    var vu = PickBestFxVideoUrl(m);
                                    var tu = m.TryGetProperty("thumbnail_url", out var tue) ? tue.GetString() : null;
                                    if (!string.IsNullOrWhiteSpace(vu)) slides.Add(new ExtractedSlideInfo(vu, tu, true));
                                }
                                else
                                {
                                    var pu = m.TryGetProperty("url", out var pue) ? pue.GetString() : null;
                                    if (!string.IsNullOrWhiteSpace(pu)) slides.Add(new ExtractedSlideInfo(pu, pu, false));
                                }
                            }
                        }
                        if (slides.Count == 0)
                        {
                            if (mediaEl.TryGetProperty("videos", out var vids) && vids.ValueKind == JsonValueKind.Array)
                            {
                                foreach (var v in vids.EnumerateArray())
                                {
                                    var vu = PickBestFxVideoUrl(v);
                                    var tu = v.TryGetProperty("thumbnail_url", out var tue) ? tue.GetString() : null;
                                    if (!string.IsNullOrWhiteSpace(vu)) slides.Add(new ExtractedSlideInfo(vu, tu, true));
                                }
                            }
                            if (mediaEl.TryGetProperty("photos", out var photos) && photos.ValueKind == JsonValueKind.Array)
                            {
                                foreach (var p in photos.EnumerateArray())
                                {
                                    var pu = p.TryGetProperty("url", out var pue) ? pue.GetString() : null;
                                    if (!string.IsNullOrWhiteSpace(pu)) slides.Add(new ExtractedSlideInfo(pu, pu, false));
                                }
                            }
                        }
                        if (slides.Count > 0)
                        {
                            var first = slides[0];
                            return new ExtractedMediaResult(
                                MediaUrl: first.MediaUrl,
                                ThumbnailUrl: first.ThumbnailUrl ?? (!first.IsVideo ? first.MediaUrl : null),
                                Title: title,
                                Caption: cleanText,
                                AuthorUsername: author,
                                IsVideo: first.IsVideo,
                                DownloadUserAgent: DesktopUa,
                                DownloadReferer: "https://x.com/",
                                Slides: slides
                            );
                        }
                    }
                    metaFallback ??= new ExtractedMediaResult(Title: title, Caption: cleanText, AuthorUsername: author, IsVideo: false, FailureHint: "این پست X/توییتر فاقد ویدیو یا تصویر قابل دانلود است.");
                }
            }
        }
        catch { }

        return metaFallback ?? new ExtractedMediaResult(
            FailureHint: "دسترسی به ویدیوی X (توییتر) ممکن نشد. اتصال اینترنت یا VPN را بررسی کنید."
        );
    }

    private static string? PickBestFxVideoUrl(JsonElement v)
    {
        string? bestUrl = null;
        long bestBr = -1;
        if (v.TryGetProperty("formats", out var fmts) && fmts.ValueKind == JsonValueKind.Array)
        {
            foreach (var f in fmts.EnumerateArray())
            {
                var u = f.TryGetProperty("url", out var ue) ? ue.GetString() : null;
                var c = f.TryGetProperty("container", out var ce) ? (ce.GetString() ?? "").ToLowerInvariant() : "";
                if (string.IsNullOrWhiteSpace(u) || !u.StartsWith("http")) continue;
                if (c == "mp4" || u.Contains(".mp4", StringComparison.OrdinalIgnoreCase))
                {
                    long br = f.TryGetProperty("bitrate", out var be) && be.TryGetInt64(out var bv) ? bv : 0;
                    if (br >= bestBr) { bestBr = br; bestUrl = u; }
                }
            }
        }
        return bestUrl ?? (v.TryGetProperty("url", out var vu) ? vu.GetString() : null);
    }

    private static List<ExtractedSlideInfo> ExtractXSlidesFromSyndication(JsonElement node)
    {
        var outList = new List<ExtractedSlideInfo>();
        if (!node.TryGetProperty("mediaDetails", out var details) || details.ValueKind != JsonValueKind.Array)
            return outList;

        foreach (var m in details.EnumerateArray())
        {
            var type = m.TryGetProperty("type", out var te) ? (te.GetString() ?? "").ToLowerInvariant() : "";
            var thumb = m.TryGetProperty("media_url_https", out var mu) ? mu.GetString() : null;

            if (type is "video" or "animated_gif" &&
                m.TryGetProperty("video_info", out var vi) &&
                vi.TryGetProperty("variants", out var vars) &&
                vars.ValueKind == JsonValueKind.Array)
            {
                string? bestUrl = null;
                long bestBr = -1;
                foreach (var v in vars.EnumerateArray())
                {
                    var ct = v.TryGetProperty("content_type", out var cte) ? (cte.GetString() ?? "").ToLowerInvariant() : "";
                    var url = v.TryGetProperty("url", out var ue) ? ue.GetString() : null;
                    if (ct != "video/mp4" || string.IsNullOrWhiteSpace(url) || !url.StartsWith("http")) continue;
                    long br = v.TryGetProperty("bitrate", out var be) && be.TryGetInt64(out var bv) ? bv : 0;
                    if (br >= bestBr) { bestBr = br; bestUrl = url; }
                }
                if (!string.IsNullOrWhiteSpace(bestUrl))
                    outList.Add(new ExtractedSlideInfo(bestUrl, thumb, true));
            }
            else if (!string.IsNullOrWhiteSpace(thumb) && thumb.StartsWith("http"))
            {
                var highRes = thumb.Contains("pbs.twimg.com/media/", StringComparison.OrdinalIgnoreCase) && !thumb.Contains("name=")
                    ? thumb + (thumb.Contains('?') ? "&" : "?") + "name=large"
                    : thumb;
                outList.Add(new ExtractedSlideInfo(highRes, thumb, false));
            }
        }
        return outList;
    }

    private static string ToBase36(long value)
    {
        const string chars = "0123456789abcdefghijklmnopqrstuvwxyz";
        if (value <= 0) return "0";
        var sb = new StringBuilder();
        while (value > 0)
        {
            sb.Insert(0, chars[(int)(value % 36)]);
            value /= 36;
        }
        return sb.ToString();
    }

    private async Task<ExtractedMediaResult?> TryCustomResolverAsync(string endpoint, string targetUrl, CancellationToken ct)
    {
        try
        {
            var body = JsonSerializer.Serialize(new { url = targetUrl, videoQuality = "1080" });
            using var req = new HttpRequestMessage(HttpMethod.Post, endpoint)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json")
            };
            req.Headers.TryAddWithoutValidation("Accept", "application/json");
            using var resp = await _http.SendAsync(req, ct);
            if (!resp.IsSuccessStatusCode) return null;
            using var doc = JsonDocument.Parse(await resp.Content.ReadAsStringAsync(ct));
            var r = doc.RootElement;
            var url = (r.TryGetProperty("url", out var u1) ? u1.GetString() : null)
                      ?? (r.TryGetProperty("video_url", out var u2) ? u2.GetString() : null);
            if (string.IsNullOrWhiteSpace(url) || !url.StartsWith("http")) return null;
            return new ExtractedMediaResult(MediaUrl: url, IsVideo: true, DownloadUserAgent: DesktopUa);
        }
        catch { return null; }
    }

    private static void MergeSlidesIntoItem(SavedItemModel item, ExtractedMediaResult extracted, PortableStore store)
    {
        var fresh = extracted.Slides;
        if ((fresh == null || fresh.Count == 0) && !string.IsNullOrWhiteSpace(extracted.MediaUrl))
        {
            fresh = new List<ExtractedSlideInfo> { new(extracted.MediaUrl, extracted.ThumbnailUrl, extracted.IsVideo) };
        }
        if (fresh == null || fresh.Count == 0) return;

        var merged = new List<MediaSlideModel>(fresh.Count);
        for (int i = 0; i < fresh.Count; i++)
        {
            var prev = i < item.Slides.Count ? item.Slides[i] : null;
            var prevPath = prev != null ? store.ResolvePath(prev.LocalRelPath) : null;
            var keepRel = prevPath != null && File.Exists(prevPath) ? prev!.LocalRelPath : null;
            merged.Add(new MediaSlideModel
            {
                Index = i,
                RemoteUrl = fresh[i].MediaUrl,
                ThumbnailUrl = fresh[i].ThumbnailUrl ?? prev?.ThumbnailUrl,
                IsVideo = fresh[i].IsVideo,
                LocalRelPath = keepRel,
                FileSizeBytes = keepRel != null && prevPath != null ? new FileInfo(prevPath).Length : 0
            });
        }
        item.Slides = merged;
    }

    public async Task<byte[]?> FetchImageBytesAsync(string url, CancellationToken ct = default)
    {
        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, url);
            req.Headers.TryAddWithoutValidation("User-Agent", DesktopUa);
            req.Headers.TryAddWithoutValidation("Accept", "image/avif,image/webp,image/apng,image/*,*/*;q=0.8");
            var referer = ResolveRefererForUrl(url);
            if (!string.IsNullOrWhiteSpace(referer))
                req.Headers.TryAddWithoutValidation("Referer", referer);
            using var resp = await _http.SendAsync(req, ct);
            if (!resp.IsSuccessStatusCode) return null;
            var bytes = await resp.Content.ReadAsByteArrayAsync(ct);
            return bytes.Length > 0 ? bytes : null;
        }
        catch { return null; }
    }

    private static string ResolveRefererForUrl(string url)
    {
        var lower = url.ToLowerInvariant();
        if (lower.Contains("cdninstagram.com") || lower.Contains("fbcdn.net") || lower.Contains("instagram.com"))
            return "https://www.instagram.com/";
        if (lower.Contains("twimg.com") || lower.Contains("x.com") || lower.Contains("twitter.com"))
            return "https://x.com/";
        if (lower.Contains("ytimg.com") || lower.Contains("youtube.com"))
            return "https://www.youtube.com/";
        return "";
    }

    public async Task FetchMetadataOnlyAsync(SavedItemModel item, PortableStore store, CancellationToken ct = default)
    {
        try
        {
            var extracted = await ExtractAsync(item, store.Db.Settings, ct);
            if (string.IsNullOrWhiteSpace(item.Title) && !string.IsNullOrWhiteSpace(extracted.Title))
                item.Title = extracted.Title;
            if (string.IsNullOrWhiteSpace(item.Caption) && !string.IsNullOrWhiteSpace(extracted.Caption))
                item.Caption = extracted.Caption;
            if (string.IsNullOrWhiteSpace(item.AuthorUsername) && !string.IsNullOrWhiteSpace(extracted.AuthorUsername))
                item.AuthorUsername = extracted.AuthorUsername;
            MergeSlidesIntoItem(item, extracted, store);
            item.IsVideo = extracted.IsVideo;

            var thumbCandidate = extracted.ThumbnailUrl
                ?? item.Slides.FirstOrDefault()?.ThumbnailUrl
                ?? item.Slides.FirstOrDefault(s => !s.IsVideo)?.RemoteUrl;
            if (!string.IsNullOrWhiteSpace(thumbCandidate))
            {
                item.RemoteThumbnailUrl = thumbCandidate;
                var thumbPath = await DownloadThumbnailAsync(thumbCandidate, item.SyncId, store, ct);
                if (thumbPath != null) item.LocalThumbnailRelPath = store.ToRelativePath(thumbPath);
            }
            item.UpdatedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            store.Save();
        }
        catch { }
    }

    public async Task<(bool Ok, string Message)> DownloadItemAsync(
        SavedItemModel item,
        PortableStore store,
        Action<int>? onProgress = null,
        string? directUrlOverride = null,
        int slideIndex = -1,
        CancellationToken ct = default)
    {
        item.DownloadStatus = "DOWNLOADING";
        item.DownloadProgress = 5;
        item.DownloadError = null;
        store.Save();
        onProgress?.Invoke(5);

        bool canReuseSingleSlide = slideIndex >= 0 &&
                                   slideIndex < item.Slides.Count &&
                                   !string.IsNullOrWhiteSpace(item.Slides[slideIndex].RemoteUrl);

        var extracted = !string.IsNullOrWhiteSpace(directUrlOverride)
            ? new ExtractedMediaResult(MediaUrl: directUrlOverride.Trim(), IsVideo: !directUrlOverride.EndsWith(".jpg", StringComparison.OrdinalIgnoreCase), DownloadUserAgent: DesktopUa)
            : canReuseSingleSlide
                ? new ExtractedMediaResult(
                    MediaUrl: item.Slides[slideIndex].RemoteUrl,
                    ThumbnailUrl: item.RemoteThumbnailUrl ?? item.Slides[slideIndex].ThumbnailUrl,
                    Title: item.Title,
                    Caption: item.Caption,
                    AuthorUsername: item.AuthorUsername,
                    IsVideo: item.IsVideo,
                    DownloadUserAgent: DesktopUa,
                    DownloadReferer: item.IsTwitter ? "https://x.com/" : "https://www.instagram.com/",
                    Slides: item.Slides.Select(s => new ExtractedSlideInfo(s.RemoteUrl, s.ThumbnailUrl, s.IsVideo)).ToList())
                : await ExtractAsync(item, store.Db.Settings, ct);

        if (string.IsNullOrWhiteSpace(item.Title) && !string.IsNullOrWhiteSpace(extracted.Title))
            item.Title = extracted.Title;
        if (string.IsNullOrWhiteSpace(item.Caption) && !string.IsNullOrWhiteSpace(extracted.Caption))
            item.Caption = extracted.Caption;
        if (string.IsNullOrWhiteSpace(item.AuthorUsername) && !string.IsNullOrWhiteSpace(extracted.AuthorUsername))
            item.AuthorUsername = extracted.AuthorUsername;
        MergeSlidesIntoItem(item, extracted, store);

        var bestThumb = extracted.ThumbnailUrl
            ?? item.Slides.FirstOrDefault()?.ThumbnailUrl
            ?? item.Slides.FirstOrDefault(s => !s.IsVideo)?.RemoteUrl;
        if (!string.IsNullOrWhiteSpace(bestThumb))
        {
            item.RemoteThumbnailUrl = bestThumb;
            var thumbPath = await DownloadThumbnailAsync(bestThumb, item.SyncId, store, ct);
            if (thumbPath != null) item.LocalThumbnailRelPath = store.ToRelativePath(thumbPath);
        }
        item.IsVideo = extracted.IsVideo;
        item.UpdatedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        var prefix = item.IsYouTube ? "yt" : item.IsTwitter ? "x" : "ig";
        var safeCode = Regex.Replace(item.Shortcode ?? item.SyncId[..8], @"[^A-Za-z0-9_\-]", "");
        var referer = extracted.DownloadReferer ?? (item.IsYouTube ? "https://www.youtube.com/" : item.IsTwitter ? "https://x.com/" : "https://www.instagram.com/");

        // Multi-slide carousel or single-slide download path
        bool isMultiOrSingleSlide = (item.Slides.Count > 1 || (slideIndex >= 0 && slideIndex < item.Slides.Count)) &&
                                    string.IsNullOrWhiteSpace(directUrlOverride) &&
                                    string.IsNullOrWhiteSpace(extracted.AudioUrl);
        if (isMultiOrSingleSlide)
        {
            try
            {
                var targets = slideIndex >= 0 && slideIndex < item.Slides.Count
                    ? new List<int> { slideIndex }
                    : Enumerable.Range(0, item.Slides.Count).ToList();
                int totalCount = Math.Max(1, targets.Count);
                int successCount = 0;
                string? lastErr = null;

                for (int step = 0; step < targets.Count; step++)
                {
                    int idx = targets[step];
                    var slide = item.Slides[idx];
                    int startPct = 5 + (step * 90) / totalCount;
                    int endPct = 5 + ((step + 1) * 90) / totalCount;

                    var existingFull = store.ResolvePath(slide.LocalRelPath);
                    if (existingFull != null && File.Exists(existingFull))
                    {
                        successCount++;
                        item.DownloadProgress = endPct;
                        onProgress?.Invoke(endPct);
                        continue;
                    }
                    if (string.IsNullOrWhiteSpace(slide.RemoteUrl)) continue;

                    var sExt = slide.IsVideo ? "mp4" : "jpg";
                    var sDest = Path.Combine(store.OfflineMediaDirectory, $"{prefix}_{safeCode}_{item.SyncId[..6]}_s{idx}.{sExt}");
                    var sTemp = sDest + ".part";
                    try
                    {
                        var ctType = await StreamToFileAsync(slide.RemoteUrl, sTemp, extracted.DownloadUserAgent ?? DesktopUa, referer, startPct, endPct, item, onProgress, ct);
                        bool actualVid = ctType.StartsWith("video/", StringComparison.OrdinalIgnoreCase)
                            ? true
                            : ctType.StartsWith("image/", StringComparison.OrdinalIgnoreCase) ? false : slide.IsVideo;
                        if (actualVid != slide.IsVideo)
                            sDest = Path.Combine(store.OfflineMediaDirectory, $"{prefix}_{safeCode}_{item.SyncId[..6]}_s{idx}.{(actualVid ? "mp4" : "jpg")}");
                        if (File.Exists(sDest)) File.Delete(sDest);
                        File.Move(sTemp, sDest);
                        slide.IsVideo = actualVid;
                        slide.LocalRelPath = store.ToRelativePath(sDest);
                        slide.FileSizeBytes = new FileInfo(sDest).Length;
                        successCount++;
                        store.Save();
                    }
                    catch (Exception ex)
                    {
                        TryDelete(sTemp);
                        lastErr = ex.Message;
                    }
                }

                if (successCount == 0)
                    throw new InvalidOperationException(lastErr ?? "دانلود اسلایدها موفق نبود");

                var firstReady = item.Slides.FirstOrDefault(s => s.IsDownloaded);
                if (firstReady != null)
                {
                    item.LocalMediaRelPath = firstReady.LocalRelPath;
                    item.IsVideo = firstReady.IsVideo;
                    if (!firstReady.IsVideo && string.IsNullOrWhiteSpace(item.LocalThumbnailRelPath))
                        item.LocalThumbnailRelPath = firstReady.LocalRelPath;
                }
                item.FileSizeBytes = item.Slides.Where(s => s.IsDownloaded).Sum(s => s.FileSizeBytes);
                item.DownloadStatus = "COMPLETED";
                item.DownloadProgress = 100;
                item.DownloadError = null;
                store.Save();
                onProgress?.Invoke(100);
                var msg = slideIndex >= 0
                    ? $"اسلاید {slideIndex + 1} با موفقیت آفلاین ذخیره شد"
                    : $"همه {item.DownloadedSlidesCount} اسلاید با موفقیت آفلاین ذخیره شدند";
                return (true, msg);
            }
            catch (Exception ex)
            {
                if (item.Slides.Any(s => s.IsDownloaded))
                {
                    item.DownloadStatus = "COMPLETED";
                    item.DownloadProgress = 100;
                    store.Save();
                    return (false, ex.Message);
                }
                item.DownloadStatus = "FAILED";
                item.DownloadProgress = 0;
                item.DownloadError = ex.Message;
                store.Save();
                return (false, ex.Message);
            }
        }

        if (string.IsNullOrWhiteSpace(extracted.MediaUrl))
        {
            item.DownloadStatus = "FAILED";
            item.DownloadProgress = 0;
            item.DownloadError = extracted.FailureHint ?? "لینک مستقیم دانلود پیدا نشد";
            store.Save();
            return (false, item.DownloadError);
        }

        var ext = extracted.IsVideo ? "mp4" : "jpg";
        var destPath = Path.Combine(store.OfflineMediaDirectory, $"{prefix}_{safeCode}_{item.SyncId[..6]}.{ext}");
        var tempPath = destPath + ".part";
        var vidTemp = destPath + ".vid.mp4";
        var audTemp = destPath + ".aud.m4a";
        string? finalQualityUsed = extracted.VideoQualityLabel;

        try
        {
            bool actualIsVideo = extracted.IsVideo;
            if (!string.IsNullOrWhiteSpace(extracted.AudioUrl) && extracted.IsVideo)
            {
                await StreamToFileAsync(extracted.MediaUrl, vidTemp, extracted.DownloadUserAgent ?? DesktopUa, referer, 5, 65, item, onProgress, ct);
                await StreamToFileAsync(extracted.AudioUrl, audTemp, extracted.DownloadUserAgent ?? DesktopUa, referer, 65, 90, item, onProgress, ct);

                item.DownloadProgress = 93;
                onProgress?.Invoke(93);

                bool muxed = await Task.Run(() => WindowsMp4Muxer.TryMux(vidTemp, audTemp, destPath, store.DataDirectory), ct);
                TryDelete(vidTemp);
                TryDelete(audTemp);

                if (!muxed)
                {
                    if (!string.IsNullOrWhiteSpace(extracted.FallbackProgressiveUrl))
                    {
                        finalQualityUsed = "360p";
                        await StreamToFileAsync(extracted.FallbackProgressiveUrl, tempPath, extracted.DownloadUserAgent ?? DesktopUa, referer, 20, 95, item, onProgress, ct);
                        if (File.Exists(destPath)) File.Delete(destPath);
                        File.Move(tempPath, destPath);
                    }
                    else
                    {
                        throw new InvalidOperationException("خطا در ترکیب صدا و تصویر ویدیوی HD");
                    }
                }
            }
            else
            {
                var ctType = await StreamToFileAsync(extracted.MediaUrl, tempPath, extracted.DownloadUserAgent ?? DesktopUa, referer, 5, 95, item, onProgress, ct);
                if (ctType.StartsWith("image/", StringComparison.OrdinalIgnoreCase)) actualIsVideo = false;
                else if (ctType.StartsWith("video/", StringComparison.OrdinalIgnoreCase)) actualIsVideo = true;
                if (actualIsVideo != extracted.IsVideo)
                    destPath = Path.Combine(store.OfflineMediaDirectory, $"{prefix}_{safeCode}_{item.SyncId[..6]}.{(actualIsVideo ? "mp4" : "jpg")}");
                if (File.Exists(destPath)) File.Delete(destPath);
                File.Move(tempPath, destPath);
            }

            item.IsVideo = actualIsVideo;
            item.LocalMediaRelPath = store.ToRelativePath(destPath);
            item.FileSizeBytes = new FileInfo(destPath).Length;
            if (!actualIsVideo && string.IsNullOrWhiteSpace(item.LocalThumbnailRelPath))
                item.LocalThumbnailRelPath = item.LocalMediaRelPath;
            if (item.Slides.Count > 0)
            {
                item.Slides[0].IsVideo = actualIsVideo;
                item.Slides[0].LocalRelPath = item.LocalMediaRelPath;
                item.Slides[0].FileSizeBytes = item.FileSizeBytes;
            }
            item.DownloadStatus = "COMPLETED";
            item.DownloadProgress = 100;
            item.DownloadError = null;
            store.Save();
            onProgress?.Invoke(100);
            var doneMsg = item.IsYouTube && !string.IsNullOrWhiteSpace(finalQualityUsed)
                ? $"ویدیو یوتیوب با کیفیت {finalQualityUsed} آفلاین ذخیره شد"
                : actualIsVideo ? "ویدیو با موفقیت آفلاین ذخیره شد" : "عکس با موفقیت آفلاین ذخیره شد";
            return (true, doneMsg);
        }
        catch (Exception ex)
        {
            TryDelete(tempPath);
            TryDelete(vidTemp);
            TryDelete(audTemp);
            item.DownloadStatus = "FAILED";
            item.DownloadProgress = 0;
            item.DownloadError = ex.Message;
            store.Save();
            return (false, ex.Message);
        }
    }

    private async Task<string> StreamToFileAsync(
        string url,
        string destFile,
        string userAgent,
        string? referer,
        int progressStart,
        int progressEnd,
        SavedItemModel item,
        Action<int>? onProgress,
        CancellationToken ct)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.TryAddWithoutValidation("User-Agent", userAgent);
        req.Headers.TryAddWithoutValidation("Accept", "*/*");
        if (!string.IsNullOrWhiteSpace(referer))
            req.Headers.TryAddWithoutValidation("Referer", referer);

        using var resp = await _http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException($"خطای سرور هنگام دانلود (کد {(int)resp.StatusCode})");

        var ctHeader = resp.Content.Headers.ContentType?.MediaType ?? "";
        if (ctHeader.Contains("text/html", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("سرور به جای فایل رسانه صفحه وب برگرداند");

        var total = resp.Content.Headers.ContentLength ?? -1L;
        int span = Math.Max(1, progressEnd - progressStart);
        await using var input = await resp.Content.ReadAsStreamAsync(ct);
        await using var output = File.Create(destFile);

        var buffer = new byte[32 * 1024];
        long downloaded = 0;
        int lastPct = progressStart;
        while (true)
        {
            var read = await input.ReadAsync(buffer, ct);
            if (read <= 0) break;
            await output.WriteAsync(buffer.AsMemory(0, read), ct);
            downloaded += read;
            int pct = total > 0
                ? Math.Clamp((int)(progressStart + (downloaded * span) / total), progressStart, progressEnd)
                : Math.Clamp((int)(progressStart + downloaded / (256 * 1024)), progressStart, Math.Max(progressStart, progressEnd - 2));
            if (pct - lastPct >= 4)
            {
                lastPct = pct;
                item.DownloadProgress = pct;
                onProgress?.Invoke(pct);
            }
        }
        return ctHeader;
    }

    private static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch { }
    }

    private async Task<string?> DownloadThumbnailAsync(string url, string syncId, PortableStore store, CancellationToken ct)
    {
        var bytes = await FetchImageBytesAsync(url, ct);
        if (bytes == null || bytes.Length == 0) return null;
        try
        {
            var path = Path.Combine(store.ThumbnailsDirectory, $"thumb_{syncId[..Math.Min(12, syncId.Length)]}.jpg");
            await File.WriteAllBytesAsync(path, bytes, ct);
            return path;
        }
        catch { return null; }
    }
}
