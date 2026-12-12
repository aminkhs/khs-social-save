using System.Text.RegularExpressions;

namespace KhsSaveWindows.Services;

public sealed record ParsedLink(
    string OriginalUrl,
    string CanonicalUrl,
    string? Shortcode,
    string PostType,
    bool IsInstagram,
    bool IsYouTube,
    bool IsTwitter,
    bool IsDirectMedia
);

public static partial class UrlParser
{
    [GeneratedRegex(@"https?://[^\s<>""')\]}]+", RegexOptions.IgnoreCase)]
    private static partial Regex UrlRegex();

    [GeneratedRegex(@"^/share/(reel|p|tv)/([A-Za-z0-9_\-]+)", RegexOptions.IgnoreCase)]
    private static partial Regex IgShareTypedRegex();

    [GeneratedRegex(@"^/share/([A-Za-z0-9_\-]+)", RegexOptions.IgnoreCase)]
    private static partial Regex IgShareGenericRegex();

    [GeneratedRegex(@"^/(?:[^/]+/)?(reel|reels|p|tv|stories)/([A-Za-z0-9_\-]+)", RegexOptions.IgnoreCase)]
    private static partial Regex IgPathRegex();

    [GeneratedRegex(@"^/shorts/([A-Za-z0-9_\-]{11})", RegexOptions.IgnoreCase)]
    private static partial Regex YtShortsRegex();

    [GeneratedRegex(@"^/(?:embed|live|v)/([A-Za-z0-9_\-]{11})", RegexOptions.IgnoreCase)]
    private static partial Regex YtEmbedRegex();

    [GeneratedRegex(@"^[A-Za-z0-9_\-]{11}$")]
    private static partial Regex YtIdRegex();

    [GeneratedRegex(@"^/(?:([^/]+)/)?(?:web/)?status(?:es)?/(\d{5,22})", RegexOptions.IgnoreCase)]
    private static partial Regex XStatusRegex();

    [GeneratedRegex(@"\.(mp4|mov|webm|m4v|jpg|jpeg|png|webp)(\?.*)?$", RegexOptions.IgnoreCase)]
    private static partial Regex DirectMediaRegex();

    public static ParsedLink? Parse(string? rawInput)
    {
        if (string.IsNullOrWhiteSpace(rawInput)) return null;
        var match = UrlRegex().Match(rawInput);
        var extracted = match.Success
            ? match.Value.TrimEnd('.', ',', ';', '!', '?', ')', ']', '"', '\'')
            : rawInput.Trim();

        if (!Uri.TryCreate(extracted, UriKind.Absolute, out var uri)) return null;
        if (uri.Scheme is not ("http" or "https")) return null;

        var host = uri.Host.ToLowerInvariant();
        var path = uri.AbsolutePath;

        // YouTube
        if (host is "youtube.com" or "youtu.be" || host.EndsWith(".youtube.com") || host.EndsWith(".youtu.be"))
        {
            if (host is "youtu.be" || host.EndsWith(".youtu.be"))
            {
                var id = path.Trim('/').Split('/')[0];
                if (YtIdRegex().IsMatch(id))
                    return new ParsedLink(extracted, $"https://www.youtube.com/watch?v={id}", id, "YOUTUBE", false, true, false, false);
            }
            var sm = YtShortsRegex().Match(path);
            if (sm.Success)
            {
                var id = sm.Groups[1].Value;
                return new ParsedLink(extracted, $"https://www.youtube.com/shorts/{id}", id, "YOUTUBE_SHORT", false, true, false, false);
            }
            var em = YtEmbedRegex().Match(path);
            if (em.Success)
            {
                var id = em.Groups[1].Value;
                return new ParsedLink(extracted, $"https://www.youtube.com/watch?v={id}", id, "YOUTUBE", false, true, false, false);
            }
            var query = uri.Query.TrimStart('?');
            foreach (var part in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
            {
                var eq = part.IndexOf('=');
                if (eq > 0 && part[..eq] == "v")
                {
                    var id = part[(eq + 1)..];
                    if (id.Length >= 11) id = id[..11];
                    if (YtIdRegex().IsMatch(id))
                        return new ParsedLink(extracted, $"https://www.youtube.com/watch?v={id}", id, "YOUTUBE", false, true, false, false);
                }
            }
            return new ParsedLink(extracted, extracted, null, "YOUTUBE", false, true, false, false);
        }

        // X / Twitter
        if (host is "x.com" or "twitter.com" or "vxtwitter.com" or "fxtwitter.com" or "fixupx.com" ||
            host.EndsWith(".x.com") || host.EndsWith(".twitter.com") ||
            host.EndsWith(".vxtwitter.com") || host.EndsWith(".fxtwitter.com") || host.EndsWith(".fixupx.com"))
        {
            var xm = XStatusRegex().Match(path);
            if (xm.Success)
            {
                var userPart = xm.Groups[1].Value;
                var tweetId = xm.Groups[2].Value;
                var canonical = !string.IsNullOrWhiteSpace(userPart) && !userPart.Equals("i", StringComparison.OrdinalIgnoreCase)
                    ? $"https://x.com/{userPart}/status/{tweetId}"
                    : $"https://x.com/i/status/{tweetId}";
                return new ParsedLink(extracted, canonical, tweetId, "X_POST", false, false, true, false);
            }
            return new ParsedLink(extracted, extracted.Split('?')[0], null, "X_POST", false, false, true, false);
        }

        // Instagram
        if (host is "instagram.com" or "instagr.am" || host.EndsWith(".instagram.com") || host.EndsWith(".instagr.am"))
        {
            var st = IgShareTypedRegex().Match(path);
            if (st.Success)
            {
                var sub = st.Groups[1].Value.ToLowerInvariant();
                var code = st.Groups[2].Value;
                var type = sub == "reel" ? "REEL" : sub == "tv" ? "TV" : "POST";
                return new ParsedLink(extracted, $"https://www.instagram.com/share/{sub}/{code}/", null, type, true, false, false, false);
            }
            var sg = IgShareGenericRegex().Match(path);
            if (sg.Success)
            {
                var code = sg.Groups[1].Value;
                return new ParsedLink(extracted, $"https://www.instagram.com/share/{code}/", null, "REEL", true, false, false, false);
            }
            var pm = IgPathRegex().Match(path);
            if (pm.Success)
            {
                var kind = pm.Groups[1].Value.ToLowerInvariant();
                var code = pm.Groups[2].Value;
                var (type, norm) = kind switch
                {
                    "reel" or "reels" => ("REEL", "reel"),
                    "p" => ("POST", "p"),
                    "tv" => ("TV", "tv"),
                    "stories" => ("STORY", "stories"),
                    _ => ("POST", "p")
                };
                var canonical = norm == "stories"
                    ? $"https://www.instagram.com{path.TrimEnd('/')}/"
                    : $"https://www.instagram.com/{norm}/{code}/";
                return new ParsedLink(extracted, canonical, code, type, true, false, false, false);
            }
            return new ParsedLink(extracted, extracted.Split('?')[0], null, "LINK", true, false, false, false);
        }

        var isDirect = DirectMediaRegex().IsMatch(extracted);
        return new ParsedLink(extracted, extracted, null, isDirect ? "REEL" : "LINK", false, false, false, isDirect);
    }
}
