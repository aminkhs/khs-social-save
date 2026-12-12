import Foundation

/// Extracts videos (highest bitrate MP4 with audio), GIFs, photos (all slides), caption text,
/// and author for X (Twitter) posts without requiring login or cookies.
public final class XMediaExtractor: Sendable {
    private static let desktopUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private let session: URLSession

    public init(session: URLSession = InstagramMediaExtractor.defaultSession()) {
        self.session = session
    }

    public static func computeSyndicationToken(tweetId: String) -> String {
        guard let idDouble = Double(tweetId) else { return "a" }
        let value = (idDouble / 1e15) * Double.pi
        let intPart = Int64(value)
        let base36 = String(intPart, radix: 36).replacingOccurrences(of: "0", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return base36.isEmpty ? "a" : base36
    }

    /// Pure parser for `cdn.syndication.twimg.com/tweet-result` JSON.
    public static func parseSyndicationJson(_ rawJson: String) -> ExtractedMedia? {
        guard let data = rawJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let author = (((root["user"] as? [String: Any])?["screen_name"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawText = ((root["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = cleanTweetText(rawText)

        var slides = extractSlidesFromSyndication(root["mediaDetails"] as? [[String: Any]])
        if slides.isEmpty {
            slides = extractSlidesFromSyndication((root["quoted_tweet"] as? [String: Any])?["mediaDetails"] as? [[String: Any]])
        }

        if let first = slides.first {
            return ExtractedMedia(
                mediaUrl: first.mediaUrl,
                thumbnailUrl: first.thumbnailUrl ?? (first.isVideo ? nil : first.mediaUrl),
                title: String((cleanText.split(whereSeparator: \.isNewline).first ?? "").prefix(90)),
                caption: cleanText,
                authorUsername: author,
                isVideo: first.isVideo,
                downloadUserAgent: desktopUserAgent,
                downloadReferer: "https://x.com/",
                slides: slides
            )
        }

        if !author.isEmpty || !cleanText.isEmpty {
            return ExtractedMedia(
                mediaUrl: nil,
                thumbnailUrl: nil,
                title: String((cleanText.split(whereSeparator: \.isNewline).first ?? "").prefix(90)),
                caption: cleanText,
                authorUsername: author,
                isVideo: false,
                downloadUserAgent: desktopUserAgent,
                downloadReferer: "https://x.com/",
                failureHint: "این پست X/توییتر فاقد ویدیو یا تصویر قابل دانلود است."
            )
        }
        return nil
    }

    /// Pure parser for `api.fxtwitter.com` JSON.
    public static func parseFxTwitterJson(_ rawJson: String) -> ExtractedMedia? {
        guard let data = rawJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tweet = root["tweet"] as? [String: Any] else {
            return nil
        }
        let author = (((tweet["author"] as? [String: Any])?["screen_name"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = cleanTweetText(((tweet["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines))

        let mediaObj = (tweet["media"] as? [String: Any])
            ?? ((tweet["quote"] as? [String: Any])?["media"] as? [String: Any])

        if let mediaObj {
            var slides: [ExtractedSlide] = []
            if let allArr = mediaObj["all"] as? [[String: Any]], !allArr.isEmpty {
                for m in allArr {
                    let mType = ((m["type"] as? String) ?? "").lowercased()
                    if mType == "video" || mType == "gif" {
                        if let vUrl = pickBestFxVideoUrl(m) {
                            let thumb = httpString(m["thumbnail_url"])
                            slides.append(ExtractedSlide(mediaUrl: vUrl, thumbnailUrl: thumb, isVideo: true))
                        }
                    } else if let pUrl = httpString(m["url"]) {
                        slides.append(ExtractedSlide(mediaUrl: pUrl, thumbnailUrl: pUrl, isVideo: false))
                    }
                }
            }
            if slides.isEmpty {
                if let videos = mediaObj["videos"] as? [[String: Any]] {
                    for v in videos {
                        if let vUrl = pickBestFxVideoUrl(v) {
                            let thumb = httpString(v["thumbnail_url"])
                            slides.append(ExtractedSlide(mediaUrl: vUrl, thumbnailUrl: thumb, isVideo: true))
                        }
                    }
                }
                if let photos = mediaObj["photos"] as? [[String: Any]] {
                    for p in photos {
                        if let pUrl = httpString(p["url"]) {
                            slides.append(ExtractedSlide(mediaUrl: pUrl, thumbnailUrl: pUrl, isVideo: false))
                        }
                    }
                }
            }

            if let first = slides.first {
                return ExtractedMedia(
                    mediaUrl: first.mediaUrl,
                    thumbnailUrl: first.thumbnailUrl ?? (first.isVideo ? nil : first.mediaUrl),
                    title: String((cleanText.split(whereSeparator: \.isNewline).first ?? "").prefix(90)),
                    caption: cleanText,
                    authorUsername: author,
                    isVideo: first.isVideo,
                    downloadUserAgent: desktopUserAgent,
                    downloadReferer: "https://x.com/",
                    slides: slides
                )
            }
        }

        if !author.isEmpty || !cleanText.isEmpty {
            return ExtractedMedia(
                mediaUrl: nil,
                title: String((cleanText.split(whereSeparator: \.isNewline).first ?? "").prefix(90)),
                caption: cleanText,
                authorUsername: author,
                isVideo: false,
                failureHint: "این پست X/توییتر فاقد ویدیو یا تصویر قابل دانلود است."
            )
        }
        return nil
    }

    private static func extractSlidesFromSyndication(_ details: [[String: Any]]?) -> [ExtractedSlide] {
        guard let details, !details.isEmpty else { return [] }
        var out: [ExtractedSlide] = []

        for m in details {
            let type = ((m["type"] as? String) ?? "").lowercased()
            let thumb = httpString(m["media_url_https"])

            if type == "video" || type == "animated_gif" {
                let variants = (m["video_info"] as? [String: Any])?["variants"] as? [[String: Any]] ?? []
                var bestUrl: String?
                var bestBitrate: Int64 = -1
                for v in variants {
                    let ct = ((v["content_type"] as? String) ?? "").lowercased()
                    guard ct == "video/mp4", let url = httpString(v["url"]) else { continue }
                    let br = int64Val(v["bitrate"])
                    if br >= bestBitrate {
                        bestBitrate = br
                        bestUrl = url
                    }
                }
                if let bestUrl {
                    out.append(ExtractedSlide(mediaUrl: bestUrl, thumbnailUrl: thumb, isVideo: true))
                }
            } else if let thumb {
                let highRes: String
                if thumb.contains("pbs.twimg.com/media/") && !thumb.contains("name=") {
                    let sep = thumb.contains("?") ? "&" : "?"
                    highRes = "\(thumb)\(sep)name=large"
                } else {
                    highRes = thumb
                }
                out.append(ExtractedSlide(mediaUrl: highRes, thumbnailUrl: thumb, isVideo: false))
            }
        }
        return out
    }

    private static func pickBestFxVideoUrl(_ videoObj: [String: Any]) -> String? {
        var bestUrl: String?
        var bestBitrate: Int64 = -1
        if let formats = videoObj["formats"] as? [[String: Any]] {
            for f in formats {
                let container = ((f["container"] as? String) ?? "").lowercased()
                guard let url = httpString(f["url"]) else { continue }
                if container == "mp4" || url.lowercased().contains(".mp4") {
                    let br = int64Val(f["bitrate"])
                    if br >= bestBitrate {
                        bestBitrate = br
                        bestUrl = url
                    }
                }
            }
        }
        return bestUrl ?? httpString(videoObj["url"])
    }

    private static func cleanTweetText(_ raw: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\s*https://t\.co/[A-Za-z0-9]+$"#) else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        return regex.stringByReplacingMatches(in: raw, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func extract(tweetId: String, canonicalUrl: String) async -> ExtractedMedia {
        if var syndication = await fetchSyndication(tweetId: tweetId), !(syndication.mediaUrl ?? "").isEmpty {
            syndication.resolvedCanonicalUrl = canonicalUrl
            syndication.resolvedShortcode = tweetId
            return syndication
        }

        if var fx = await fetchFxTwitter(tweetId: tweetId, canonicalUrl: canonicalUrl), !(fx.mediaUrl ?? "").isEmpty {
            fx.resolvedCanonicalUrl = canonicalUrl
            fx.resolvedShortcode = tweetId
            return fx
        }

        let syndicationMeta = await fetchSyndication(tweetId: tweetId)
        let fxMeta = syndicationMeta == nil ? await fetchFxTwitter(tweetId: tweetId, canonicalUrl: canonicalUrl) : nil
        let meta = syndicationMeta ?? fxMeta
        return ExtractedMedia(
            mediaUrl: nil,
            thumbnailUrl: meta?.thumbnailUrl,
            title: meta?.title ?? "",
            caption: meta?.caption ?? "",
            authorUsername: meta?.authorUsername ?? "",
            isVideo: meta?.isVideo ?? true,
            resolvedCanonicalUrl: canonicalUrl,
            resolvedShortcode: tweetId,
            failureHint: meta?.failureHint ?? "دسترسی به ویدیوی X (توییتر) ممکن نشد. اتصال اینترنت یا VPN را بررسی کنید و دوباره تلاش کنید."
        )
    }

    private func fetchSyndication(tweetId: String) async -> ExtractedMedia? {
        let token = Self.computeSyndicationToken(tweetId: tweetId)
        guard let url = URL(string: "https://cdn.syndication.twimg.com/tweet-result?id=\(tweetId)&lang=en&token=\(token)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let raw = String(data: data, encoding: .utf8) else {
                return nil
            }
            return Self.parseSyndicationJson(raw)
        } catch {
            return nil
        }
    }

    private func fetchFxTwitter(tweetId: String, canonicalUrl: String) async -> ExtractedMedia? {
        var user = "i"
        if let regex = try? NSRegularExpression(pattern: #"x\.com/([^/]+)/status/"#, options: [.caseInsensitive]) {
            let range = NSRange(canonicalUrl.startIndex..<canonicalUrl.endIndex, in: canonicalUrl)
            if let match = regex.firstMatch(in: canonicalUrl, range: range),
               let r = Range(match.range(at: 1), in: canonicalUrl) {
                let u = String(canonicalUrl[r])
                if !u.isEmpty { user = u }
            }
        }
        guard let url = URL(string: "https://api.fxtwitter.com/\(user)/status/\(tweetId)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let raw = String(data: data, encoding: .utf8) else {
                return nil
            }
            return Self.parseFxTwitterJson(raw)
        } catch {
            return nil
        }
    }

    private static func httpString(_ value: Any?) -> String? {
        guard let s = value as? String, s.hasPrefix("http") else { return nil }
        return s
    }

    private static func int64Val(_ value: Any?) -> Int64 {
        if let i = value as? Int64 { return i }
        if let i = value as? Int { return Int64(i) }
        if let n = value as? NSNumber { return n.int64Value }
        if let s = value as? String, let i = Int64(s) { return i }
        return 0
    }
}
