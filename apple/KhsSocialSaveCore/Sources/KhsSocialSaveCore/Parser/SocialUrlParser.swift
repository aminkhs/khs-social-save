import Foundation

/// Parses and normalizes Instagram, YouTube, X (Twitter), and direct/generic media URLs.
public enum SocialUrlParser {
    private static let urlRegex = try! NSRegularExpression(
        pattern: #"https?://[^\s<>"')\]}]+"#,
        options: [.caseInsensitive]
    )
    private static let igShareTypedRegex = try! NSRegularExpression(
        pattern: #"^/share/(reel|p|tv)/([A-Za-z0-9_\-]+)"#,
        options: [.caseInsensitive]
    )
    private static let igShareGenericRegex = try! NSRegularExpression(
        pattern: #"^/share/([A-Za-z0-9_\-]+)"#,
        options: [.caseInsensitive]
    )
    private static let igPathRegex = try! NSRegularExpression(
        pattern: #"^/(?:[^/]+/)?(reel|reels|p|tv|stories)/([A-Za-z0-9_\-]+)"#,
        options: [.caseInsensitive]
    )
    private static let ytShortsRegex = try! NSRegularExpression(
        pattern: #"^/shorts/([A-Za-z0-9_\-]{11})"#,
        options: [.caseInsensitive]
    )
    private static let ytEmbedOrLiveRegex = try! NSRegularExpression(
        pattern: #"^/(?:embed|live|v)/([A-Za-z0-9_\-]{11})"#,
        options: [.caseInsensitive]
    )
    private static let ytIdRegex = try! NSRegularExpression(
        pattern: #"^[A-Za-z0-9_\-]{11}$"#
    )
    private static let xStatusRegex = try! NSRegularExpression(
        pattern: #"^/(?:([^/]+)/)?(?:web/)?status(?:es)?/(\d{5,22})"#,
        options: [.caseInsensitive]
    )
    private static let directMediaRegex = try! NSRegularExpression(
        pattern: #"\.(mp4|mov|webm|m4v|jpg|jpeg|png|webp)(\?.*)?$"#,
        options: [.caseInsensitive]
    )
    private static let directVideoRegex = try! NSRegularExpression(
        pattern: #"\.(mp4|mov|webm|m4v)(\?.*)?$"#,
        options: [.caseInsensitive]
    )

    /// Extract the first HTTP(S) URL from shared text.
    public static func extractUrl(from rawText: String?) -> String? {
        guard let rawText, !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let nsRange = NSRange(rawText.startIndex..<rawText.endIndex, in: rawText)
        guard let match = urlRegex.firstMatch(in: rawText, range: nsRange),
              let range = Range(match.range, in: rawText) else {
            return nil
        }
        let trimChars = CharacterSet(charactersIn: ".,;!?)]\"'")
        var value = String(rawText[range])
        while let last = value.unicodeScalars.last, trimChars.contains(last) {
            value.removeLast()
        }
        return value.isEmpty ? nil : value
    }

    public static func isDirectVideoUrl(_ url: String) -> Bool {
        let range = NSRange(url.startIndex..<url.endIndex, in: url)
        return directVideoRegex.firstMatch(in: url, range: range) != nil
    }

    /// Parse and normalize an Instagram, YouTube, X/Twitter, direct media, or generic URL.
    public static func parse(_ rawInput: String) -> ParsedShareUrl? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let extracted: String
        if let found = extractUrl(from: rawInput) {
            extracted = found
        } else if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            extracted = trimmed
        } else {
            return nil
        }

        guard let components = URLComponents(string: extracted),
              let host = components.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        let path = components.path

        // 1. YouTube links
        let isYtHost = host == "youtube.com" ||
            host.hasSuffix(".youtube.com") ||
            host == "youtu.be" ||
            host.hasSuffix(".youtu.be")
        if isYtHost, let yt = parseYouTube(originalUrl: extracted, host: host, path: path, queryItems: components.queryItems) {
            return yt
        }

        // 1.5 X / Twitter links
        let isXHost = host == "x.com" || host.hasSuffix(".x.com") ||
            host == "twitter.com" || host.hasSuffix(".twitter.com") ||
            host == "vxtwitter.com" || host.hasSuffix(".vxtwitter.com") ||
            host == "fxtwitter.com" || host.hasSuffix(".fxtwitter.com") ||
            host == "fixupx.com" || host.hasSuffix(".fixupx.com")
        if isXHost {
            if let match = firstMatch(xStatusRegex, in: path) {
                let userPart = capture(match, at: 1, in: path).flatMap {
                    (!$0.isEmpty && $0.lowercased() != "i") ? $0 : nil
                }
                if let tweetId = capture(match, at: 2, in: path) {
                    let canonical = if let userPart {
                        "https://x.com/\(userPart)/status/\(tweetId)"
                    } else {
                        "https://x.com/i/status/\(tweetId)"
                    }
                    return ParsedShareUrl(
                        originalUrl: extracted,
                        canonicalUrl: canonical,
                        shortcode: tweetId,
                        postType: .xPost,
                        isInstagram: false,
                        isTwitter: true
                    )
                }
            }
            return ParsedShareUrl(
                originalUrl: extracted,
                canonicalUrl: extracted.components(separatedBy: "?").first ?? extracted,
                shortcode: nil,
                postType: .xPost,
                isInstagram: false,
                isTwitter: true
            )
        }

        // 2. Instagram links
        let isIg = host == "instagram.com" ||
            host.hasSuffix(".instagram.com") ||
            host == "instagr.am" ||
            host.hasSuffix(".instagr.am")
        if isIg {
            if let match = firstMatch(igShareTypedRegex, in: path),
               let sub = capture(match, at: 1, in: path)?.lowercased(),
               let code = capture(match, at: 2, in: path) {
                let type: PostType = switch sub {
                case "reel": .reel
                case "tv": .tv
                default: .post
                }
                return ParsedShareUrl(
                    originalUrl: extracted,
                    canonicalUrl: "https://www.instagram.com/share/\(sub)/\(code)/",
                    shortcode: nil,
                    postType: type,
                    isInstagram: true
                )
            }
            if let match = firstMatch(igShareGenericRegex, in: path),
               let code = capture(match, at: 1, in: path) {
                return ParsedShareUrl(
                    originalUrl: extracted,
                    canonicalUrl: "https://www.instagram.com/share/\(code)/",
                    shortcode: nil,
                    postType: .reel,
                    isInstagram: true
                )
            }
            if let match = firstMatch(igPathRegex, in: path),
               let kind = capture(match, at: 1, in: path)?.lowercased(),
               let code = capture(match, at: 2, in: path) {
                let (type, normKind): (PostType, String) = switch kind {
                case "reel", "reels": (.reel, "reel")
                case "p": (.post, "p")
                case "tv": (.tv, "tv")
                case "stories": (.story, "stories")
                default: (.post, "p")
                }
                let canonical: String
                if normKind == "stories" {
                    let trimmedPath = path.hasSuffix("/") ? String(path.dropLast()) : path
                    canonical = "https://www.instagram.com\(trimmedPath)/"
                } else {
                    canonical = "https://www.instagram.com/\(normKind)/\(code)/"
                }
                return ParsedShareUrl(
                    originalUrl: extracted,
                    canonicalUrl: canonical,
                    shortcode: code,
                    postType: type,
                    isInstagram: true
                )
            }
            return ParsedShareUrl(
                originalUrl: extracted,
                canonicalUrl: extracted.components(separatedBy: "?").first ?? extracted,
                shortcode: nil,
                postType: .link,
                isInstagram: true
            )
        }

        // 3. Direct media or generic URL
        let range = NSRange(extracted.startIndex..<extracted.endIndex, in: extracted)
        let isDirect = directMediaRegex.firstMatch(in: extracted, range: range) != nil
        return ParsedShareUrl(
            originalUrl: extracted,
            canonicalUrl: extracted,
            shortcode: nil,
            postType: isDirect ? .reel : .link,
            isInstagram: false,
            isDirectMedia: isDirect
        )
    }

    private static func parseYouTube(
        originalUrl: String,
        host: String,
        path: String,
        queryItems: [URLQueryItem]?
    ) -> ParsedShareUrl? {
        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let id = trimmed.components(separatedBy: "/").first ?? ""
            if matches(ytIdRegex, id) {
                return ParsedShareUrl(
                    originalUrl: originalUrl,
                    canonicalUrl: "https://www.youtube.com/watch?v=\(id)",
                    shortcode: id,
                    postType: .youtube,
                    isInstagram: false,
                    isYouTube: true
                )
            }
            return nil
        }

        if let match = firstMatch(ytShortsRegex, in: path),
           let id = capture(match, at: 1, in: path) {
            return ParsedShareUrl(
                originalUrl: originalUrl,
                canonicalUrl: "https://www.youtube.com/shorts/\(id)",
                shortcode: id,
                postType: .youtubeShort,
                isInstagram: false,
                isYouTube: true
            )
        }

        if let match = firstMatch(ytEmbedOrLiveRegex, in: path),
           let id = capture(match, at: 1, in: path) {
            return ParsedShareUrl(
                originalUrl: originalUrl,
                canonicalUrl: "https://www.youtube.com/watch?v=\(id)",
                shortcode: id,
                postType: .youtube,
                isInstagram: false,
                isYouTube: true
            )
        }

        if let rawV = queryItems?.first(where: { $0.name == "v" })?.value {
            let vParam = String(rawV.prefix(11))
            if matches(ytIdRegex, vParam) {
                return ParsedShareUrl(
                    originalUrl: originalUrl,
                    canonicalUrl: "https://www.youtube.com/watch?v=\(vParam)",
                    shortcode: vParam,
                    postType: .youtube,
                    isInstagram: false,
                    isYouTube: true
                )
            }
        }

        return ParsedShareUrl(
            originalUrl: originalUrl,
            canonicalUrl: originalUrl,
            shortcode: nil,
            postType: .youtube,
            isInstagram: false,
            isYouTube: true
        )
    }

    private static func firstMatch(_ regex: NSRegularExpression, in text: String) -> NSTextCheckingResult? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, range: range)
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        firstMatch(regex, in: text) != nil
    }

    private static func capture(_ match: NSTextCheckingResult, at idx: Int, in text: String) -> String? {
        guard idx < match.numberOfRanges else { return nil }
        let r = match.range(at: idx)
        guard r.location != NSNotFound, let range = Range(r, in: text) else { return nil }
        return String(text[range])
    }
}
