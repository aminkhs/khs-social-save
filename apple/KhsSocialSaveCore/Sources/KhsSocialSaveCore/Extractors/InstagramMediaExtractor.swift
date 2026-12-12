import Foundation

/// Multi-strategy metadata & media URL extractor for Instagram posts/reels/carousels (no login required).
public final class InstagramMediaExtractor: Sendable {
    public static let desktopUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    public static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
    private static let telegramBotUA = "TelegramBot (like TwitterBot)"

    private static let igAppId = "936619743392459"
    private static let igAsbdId = "129477"
    private static let defaultLsd = "AVqbxe3J_YA"
    private static let polarisDocId = "27130156389949648"
    private static let polarisFriendly = "PolarisLoggedOutDesktopWWWPostRootContentQuery"
    private static let postActionDocIds = ["8845758582119845", "10015901848480474"]
    private static let postActionFriendly = "PolarisPostActionLoadPostQueryQuery"
    private static let shortcodeAlphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    private let session: URLSession

    public init(session: URLSession = InstagramMediaExtractor.defaultSession()) {
        self.session = session
    }

    public static func defaultSession() -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 180
        cfg.httpShouldSetCookies = false
        return URLSession(configuration: cfg)
    }

    /// Converts an Instagram post/reel shortcode (e.g. `"DghJ9QfMuTH"`)
    /// into its numeric Instagram media PK (e.g. `"4044557732365395143"`), using arbitrary-precision decimal math.
    public static func shortcodeToMediaId(_ shortcode: String) -> String? {
        let clean = shortcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        var digits: [Int] = [0]
        for ch in clean {
            guard let idx = shortcodeAlphabet.firstIndex(of: ch) else { return nil }
            var carry = idx
            for i in 0..<digits.count {
                let value = digits[i] * 64 + carry
                digits[i] = value % 10
                carry = value / 10
            }
            while carry > 0 {
                digits.append(carry % 10)
                carry /= 10
            }
        }
        while digits.count > 1 && digits.last == 0 {
            digits.removeLast()
        }
        return digits.reversed().map(String.init).joined()
    }

    public static func unescapeJsonUrl(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func decodeHtmlEntities(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#x2F;", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Pure parser for Instagram `/api/graphql` (`xig_polaris_media`, `xdt_shortcode_media`) and v1 JSON responses.
    public static func parsePolarisGraphQlJson(_ rawResponse: String) -> ExtractedMedia? {
        var cleaned = rawResponse.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("for (;;);") {
            cleaned = String(cleaned.dropFirst("for (;;);".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !cleaned.isEmpty else { return nil }

        if cleaned.hasPrefix("{"),
           let data = cleaned.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let whole = parseSingleGraphQlObject(obj),
           !(whole.mediaUrl ?? "").isEmpty || !(whole.thumbnailUrl ?? "").isEmpty {
            return whole
        }

        for line in cleaned.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"),
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let parsed = parseSingleGraphQlObject(obj),
                  !(parsed.mediaUrl ?? "").isEmpty || !(parsed.thumbnailUrl ?? "").isEmpty else {
                continue
            }
            return parsed
        }
        return nil
    }

    private static func parseSingleGraphQlObject(_ root: [String: Any]) -> ExtractedMedia? {
        let data = root["data"] as? [String: Any]

        // 1. Polaris Logged-Out / Modern Relay format: data.xig_polaris_media
        if let polaris = data?["xig_polaris_media"] as? [String: Any] {
            let mediaNode = (polaris["if_not_gated_logged_out"] as? [String: Any]) ?? polaris
            if let extracted = extractFromMediaNode(mediaNode) {
                return extracted
            }
        }

        // 2. Classic xdt_shortcode_media / graphql.shortcode_media format
        let xdt = (data?["xdt_shortcode_media"] as? [String: Any])
            ?? ((root["graphql"] as? [String: Any])?["shortcode_media"] as? [String: Any])
        if let xdt {
            let captionEdges = (xdt["edge_media_to_caption"] as? [String: Any])?["edges"] as? [[String: Any]]
            let caption = ((captionEdges?.first?["node"] as? [String: Any])?["text"] as? String) ?? ""
            let author = ((xdt["owner"] as? [String: Any])?["username"] as? String) ?? ""

            var extractedSlides: [ExtractedSlide] = []
            if let sidecarEdges = (xdt["edge_sidecar_to_children"] as? [String: Any])?["edges"] as? [[String: Any]] {
                for edge in sidecarEdges {
                    guard let sNode = edge["node"] as? [String: Any] else { continue }
                    let sv = httpString(sNode["video_url"])
                    let si = httpString(sNode["display_url"])
                    guard let sm = sv ?? si else { continue }
                    extractedSlides.append(ExtractedSlide(mediaUrl: sm, thumbnailUrl: si, isVideo: sv != nil))
                }
            }

            let videoUrl = httpString(xdt["video_url"])
            let imageUrl = httpString(xdt["display_url"])
            if extractedSlides.isEmpty, let primaryUrl = videoUrl ?? imageUrl {
                extractedSlides.append(ExtractedSlide(mediaUrl: primaryUrl, thumbnailUrl: imageUrl, isVideo: videoUrl != nil))
            }

            if let primary = extractedSlides.first {
                return ExtractedMedia(
                    mediaUrl: primary.mediaUrl,
                    thumbnailUrl: primary.thumbnailUrl ?? imageUrl,
                    caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
                    authorUsername: author.trimmingCharacters(in: .whitespacesAndNewlines),
                    isVideo: primary.isVideo,
                    downloadUserAgent: desktopUserAgent,
                    downloadReferer: "https://www.instagram.com/",
                    slides: extractedSlides
                )
            }
        }

        // 3. v1 items[] format
        if let items = root["items"] as? [[String: Any]], let first = items.first {
            return extractFromMediaNode(first)
        }

        return nil
    }

    private static func extractFromMediaNode(_ node: [String: Any]) -> ExtractedMedia? {
        let userUsername = ((node["user"] as? [String: Any])?["username"] as? String) ?? ""
        let ownerUsername = ((node["owner"] as? [String: Any])?["username"] as? String) ?? ""
        let author = userUsername.isEmpty ? ownerUsername : userUsername
        let caption = ((node["caption"] as? [String: Any])?["text"] as? String) ?? ""

        var slides: [ExtractedSlide] = []
        if let carousel = node["carousel_media"] as? [[String: Any]], !carousel.isEmpty {
            for slide in carousel {
                let slideVideo = pickBestVideoVersion(slide)
                let slideImg = pickBestImageCandidate(slide)
                guard let slideMedia = slideVideo ?? slideImg else { continue }
                slides.append(ExtractedSlide(mediaUrl: slideMedia, thumbnailUrl: slideImg, isVideo: slideVideo != nil))
            }
        }

        if slides.isEmpty {
            let videoUrl = pickBestVideoVersion(node)
            let imgUrl = pickBestImageCandidate(node)
            if let singleMedia = videoUrl ?? imgUrl {
                slides.append(ExtractedSlide(mediaUrl: singleMedia, thumbnailUrl: imgUrl, isVideo: videoUrl != nil))
            }
        }

        let firstSlide = slides.first
        let finalMedia = firstSlide?.mediaUrl
        let thumbUrl = firstSlide?.thumbnailUrl ?? pickBestImageCandidate(node)
        if finalMedia == nil && caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }

        return ExtractedMedia(
            mediaUrl: finalMedia,
            thumbnailUrl: thumbUrl,
            caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
            authorUsername: author.trimmingCharacters(in: .whitespacesAndNewlines),
            isVideo: firstSlide?.isVideo == true,
            downloadUserAgent: desktopUserAgent,
            downloadReferer: "https://www.instagram.com/",
            slides: slides
        )
    }

    private static func pickBestVideoVersion(_ node: [String: Any]) -> String? {
        guard let versions = node["video_versions"] as? [[String: Any]], !versions.isEmpty else {
            return httpString(node["video_url"])
        }
        var bestUrl: String?
        var bestScore: Int64 = -1
        for (i, v) in versions.enumerated() {
            guard let url = httpString(v["url"]) else { continue }
            let type = intVal(v["type"])
            let w = Int64(intVal(v["width"]))
            let h = Int64(intVal(v["height"]))
            let score: Int64
            if type == 101 {
                score = 10_000_000_000 + (w * h)
            } else if w > 0 && h > 0 {
                score = w * h
            } else {
                score = Int64(versions.count - i)
            }
            if score > bestScore {
                bestScore = score
                bestUrl = url
            }
        }
        return bestUrl
    }

    private static func pickBestImageCandidate(_ node: [String: Any]) -> String? {
        if let imageVersions = node["image_versions2"] as? [String: Any],
           let candidates = imageVersions["candidates"] as? [[String: Any]], !candidates.isEmpty {
            var bestUrl: String?
            var bestArea: Int64 = -1
            for c in candidates {
                guard let url = httpString(c["url"]) else { continue }
                let area = Int64(intVal(c["width"])) * Int64(intVal(c["height"]))
                if bestUrl == nil || area > bestArea {
                    bestArea = area
                    bestUrl = url
                }
            }
            if let bestUrl { return bestUrl }
        }
        return httpString(node["display_uri"]) ?? httpString(node["display_url"])
    }

    /// Pure parser for Instagram embed/canonical HTML (unit-testable without network).
    public static func parseHtmlForMedia(_ html: String) -> ExtractedMedia {
        var videoUrl: String?
        var imageUrl: String?
        var caption = ""
        var author = ""

        if let m = firstCapture(#""video_url"\s*:\s*"(https?:[^"]+)""#, in: html) {
            videoUrl = unescapeJsonUrl(m)
        }
        if videoUrl == nil, let m = firstCapture(#""video_versions"\s*:\s*\[\s*\{[^}]*"url"\s*:\s*"(https?:[^"]+)""#, in: html) {
            videoUrl = unescapeJsonUrl(m)
        }
        if videoUrl == nil,
           let m = firstCapture(#"<video[^>]+src=["'](https?://[^"']+)["']"#, in: html, caseInsensitive: true)
            ?? firstCapture(#"<source[^>]+src=["'](https?://[^"']+)["']"#, in: html, caseInsensitive: true) {
            videoUrl = decodeHtmlEntities(m)
        }
        if videoUrl == nil {
            videoUrl = findMetaContent(html, property: "og:video")
                ?? findMetaContent(html, property: "og:video:secure_url")
        }

        if let m = firstCapture(#""display_url"\s*:\s*"(https?:[^"]+)""#, in: html) {
            imageUrl = unescapeJsonUrl(m)
        }
        if imageUrl == nil,
           let m = firstCapture(#"<img[^>]+class=["'][^"']*EmbeddedMediaImage[^"']*["'][^>]+src=["'](https?://[^"']+)["']"#, in: html, caseInsensitive: true) {
            imageUrl = decodeHtmlEntities(m)
        }
        if imageUrl == nil {
            imageUrl = findMetaContent(html, property: "og:image")
        }

        if let m = firstCapture(#""username"\s*:\s*"([A-Za-z0-9._]+)""#, in: html)
            ?? firstCapture(#"class=["']UsernameText["'][^>]*>([^<]+)<"#, in: html) {
            author = m.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        }

        if let rawCap = firstCapture(#""edge_media_to_caption"\s*:\s*\{"edges"\s*:\s*\[\s*\{"node"\s*:\s*\{"text"\s*:\s*"((?:[^"\\]|\\.)*)""#, in: html) {
            let wrapped = #"{"t":"\#(rawCap)"}"#
            if let data = wrapped.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let decoded = obj["t"] as? String {
                caption = decoded
            } else {
                caption = rawCap
            }
        }
        if caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let ogDesc = findMetaContent(html, property: "og:description")
                ?? findMetaContent(html, property: "og:title") {
                caption = ogDesc
            }
        }

        let finalMedia = videoUrl ?? imageUrl
        let slides: [ExtractedSlide] = finalMedia.map {
            [ExtractedSlide(mediaUrl: $0, thumbnailUrl: imageUrl, isVideo: videoUrl != nil)]
        } ?? []

        return ExtractedMedia(
            mediaUrl: finalMedia,
            thumbnailUrl: imageUrl,
            caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
            authorUsername: author,
            isVideo: videoUrl != nil,
            downloadUserAgent: desktopUserAgent,
            downloadReferer: "https://www.instagram.com/",
            slides: slides
        )
    }

    private static func findMetaContent(_ html: String, property: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let p1 = #"<meta[^>]+(?:property|name)=["']\#(escaped)["'][^>]+content=["']([^"']+)["']"#
        let p2 = #"<meta[^>]+content=["']([^"']+)["'][^>]+(?:property|name)=["']\#(escaped)["']"#
        guard let raw = firstCapture(p1, in: html, caseInsensitive: true)
            ?? firstCapture(p2, in: html, caseInsensitive: true) else {
            return nil
        }
        let decoded = decodeHtmlEntities(raw)
        return decoded.isEmpty ? nil : decoded
    }

    private struct OEmbedMeta {
        var mediaPk: String?
        var thumbnailUrl: String?
        var caption: String
        var authorUsername: String
    }

    /// Unified extraction entry point (handles Direct Media, Custom Cobalt Resolver, YouTube, X/Twitter, and Instagram).
    public func extract(
        url: String,
        shortcodeHint: String? = nil,
        customResolverUrl: String = "",
        instagramCookie: String = "",
        youtubeMaxHeight: Int = 720
    ) async -> ExtractedMedia {
        let parsed = SocialUrlParser.parse(url)

        // Strategy 1: Direct media URL
        if parsed?.isDirectMedia == true {
            let isVid = SocialUrlParser.isDirectVideoUrl(url)
            return ExtractedMedia(
                mediaUrl: url,
                thumbnailUrl: isVid ? nil : url,
                isVideo: isVid,
                resolvedCanonicalUrl: url,
                slides: [ExtractedSlide(mediaUrl: url, thumbnailUrl: isVid ? nil : url, isVideo: isVid)]
            )
        }

        // Resolve Instagram /share/... shortlinks
        var workingUrl = parsed?.canonicalUrl ?? url
        var shortcode = shortcodeHint ?? parsed?.shortcode
        if workingUrl.contains("/share/") {
            if let redirected = await resolveRedirect(workingUrl),
               let reParsed = SocialUrlParser.parse(redirected) {
                workingUrl = reParsed.canonicalUrl
                shortcode = reParsed.shortcode ?? shortcode
            }
        }

        // Strategy 2: Optional custom Cobalt / Resolver endpoint configured in Settings
        let trimmedResolver = customResolverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedResolver.isEmpty,
           var resolved = await tryCustomResolver(endpoint: trimmedResolver, targetUrl: workingUrl),
           !(resolved.mediaUrl ?? "").isEmpty {
            resolved.resolvedCanonicalUrl = workingUrl
            resolved.resolvedShortcode = shortcode
            return resolved
        }

        // Strategy 2.5: YouTube videos & Shorts
        if parsed?.isYouTube == true, let ytId = shortcode ?? parsed?.shortcode, !ytId.isEmpty {
            return await YouTubeMediaExtractor(session: session).extract(
                videoId: ytId,
                canonicalUrl: workingUrl,
                maxHeight: youtubeMaxHeight
            )
        }

        // Strategy 2.6: X / Twitter
        if parsed?.isTwitter == true, let tweetId = shortcode ?? parsed?.shortcode, !tweetId.isEmpty {
            return await XMediaExtractor(session: session).extract(
                tweetId: tweetId,
                canonicalUrl: workingUrl
            )
        }

        // Strategy 3: Instagram Relay GraphQL API + oEmbed fallback
        var bestThumb: String?
        var bestCaption = ""
        var bestAuthor = ""
        var mediaPk = shortcode.flatMap { Self.shortcodeToMediaId($0) }

        if let oembed = await fetchOEmbed(canonicalUrl: workingUrl) {
            if let pk = oembed.mediaPk, !pk.isEmpty { mediaPk = pk }
            if let t = oembed.thumbnailUrl, !t.isEmpty { bestThumb = t }
            if !oembed.caption.isEmpty { bestCaption = oembed.caption }
            if !oembed.authorUsername.isEmpty { bestAuthor = oembed.authorUsername }
        }

        if let mediaPk, !mediaPk.isEmpty {
            if var gql = await queryPolarisLoggedOutGraphQl(
                mediaPk: mediaPk,
                refererUrl: workingUrl,
                lsd: Self.defaultLsd,
                cookie: instagramCookie
            ), !(gql.mediaUrl ?? "").isEmpty {
                gql.thumbnailUrl = gql.thumbnailUrl ?? bestThumb
                if gql.caption.isEmpty { gql.caption = bestCaption }
                if gql.authorUsername.isEmpty { gql.authorUsername = bestAuthor }
                gql.resolvedCanonicalUrl = workingUrl
                gql.resolvedShortcode = shortcode
                return gql
            }
        }

        // Strategy 3B: PolarisPostActionLoadPostQueryQuery by shortcode
        if let shortcode, !shortcode.isEmpty {
            for docId in Self.postActionDocIds {
                if var gql = await queryPostActionGraphQl(
                    shortcode: shortcode,
                    docId: docId,
                    refererUrl: workingUrl,
                    lsd: Self.defaultLsd,
                    cookie: instagramCookie
                ), !(gql.mediaUrl ?? "").isEmpty {
                    gql.thumbnailUrl = gql.thumbnailUrl ?? bestThumb
                    if gql.caption.isEmpty { gql.caption = bestCaption }
                    if gql.authorUsername.isEmpty { gql.authorUsername = bestAuthor }
                    gql.resolvedCanonicalUrl = workingUrl
                    gql.resolvedShortcode = shortcode
                    return gql
                }
            }
        }

        // Retry GraphQL with fresh LSD token scraped from canonical page
        if let mediaPk, !mediaPk.isEmpty,
           let pageHtml = await fetchText(url: workingUrl, userAgent: Self.desktopUserAgent, cookie: instagramCookie),
           let freshLsd = Self.firstCapture(#""LSD",\[\],\{"token":"([^"]+)"\}"#, in: pageHtml),
           !freshLsd.isEmpty, freshLsd != Self.defaultLsd,
           var retryResult = await queryPolarisLoggedOutGraphQl(
               mediaPk: mediaPk,
               refererUrl: workingUrl,
               lsd: freshLsd,
               cookie: instagramCookie
           ), !(retryResult.mediaUrl ?? "").isEmpty {
            retryResult.thumbnailUrl = retryResult.thumbnailUrl ?? bestThumb
            if retryResult.caption.isEmpty { retryResult.caption = bestCaption }
            if retryResult.authorUsername.isEmpty { retryResult.authorUsername = bestAuthor }
            retryResult.resolvedCanonicalUrl = workingUrl
            retryResult.resolvedShortcode = shortcode
            return retryResult
        }

        // Strategy 4: Instagram web JSON endpoint
        if let shortcode, !shortcode.isEmpty {
            let jsonUrl = "https://www.instagram.com/p/\(shortcode)/?__a=1&__d=dis"
            if let jsonText = await fetchText(
                url: jsonUrl,
                userAgent: Self.mobileUserAgent,
                cookie: instagramCookie,
                extraHeaders: [
                    "X-IG-App-ID": Self.igAppId,
                    "Accept": "application/json"
                ]
            ), jsonText.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"),
               var parsedJson = Self.parsePolarisGraphQlJson(jsonText),
               !(parsedJson.mediaUrl ?? "").isEmpty {
                parsedJson.thumbnailUrl = parsedJson.thumbnailUrl ?? bestThumb
                if parsedJson.caption.isEmpty { parsedJson.caption = bestCaption }
                if parsedJson.authorUsername.isEmpty { parsedJson.authorUsername = bestAuthor }
                parsedJson.resolvedCanonicalUrl = workingUrl
                parsedJson.resolvedShortcode = shortcode
                return parsedJson
            }
        }

        // Strategy 5: Embed & canonical HTML OpenGraph fallback
        var candidatePages: [String] = []
        if let shortcode, !shortcode.isEmpty {
            candidatePages.append("https://www.instagram.com/reel/\(shortcode)/embed/captioned/")
            candidatePages.append("https://www.instagram.com/p/\(shortcode)/embed/captioned/")
        }
        candidatePages.append(workingUrl)

        var bestImageFallback: ExtractedMedia?
        for pageUrl in candidatePages {
            guard let html = await fetchText(url: pageUrl, userAgent: Self.mobileUserAgent, cookie: instagramCookie) else {
                continue
            }
            var extracted = Self.parseHtmlForMedia(html)
            if bestThumb == nil, let t = extracted.thumbnailUrl, !t.isEmpty { bestThumb = t }
            if bestCaption.isEmpty && !extracted.caption.isEmpty { bestCaption = extracted.caption }
            if bestAuthor.isEmpty && !extracted.authorUsername.isEmpty { bestAuthor = extracted.authorUsername }

            if let mediaUrl = extracted.mediaUrl, !mediaUrl.isEmpty {
                extracted.thumbnailUrl = extracted.thumbnailUrl ?? bestThumb
                if extracted.caption.isEmpty { extracted.caption = bestCaption }
                if extracted.authorUsername.isEmpty { extracted.authorUsername = bestAuthor }
                extracted.resolvedCanonicalUrl = workingUrl
                extracted.resolvedShortcode = shortcode
                if extracted.slides.isEmpty {
                    extracted.slides = [ExtractedSlide(mediaUrl: mediaUrl, thumbnailUrl: extracted.thumbnailUrl ?? bestThumb, isVideo: extracted.isVideo)]
                }
                if extracted.isVideo {
                    return extracted
                } else if bestImageFallback == nil {
                    bestImageFallback = extracted
                }
            }
        }

        // Strategy 6: Public Instagram embed proxy fallback (resolves direct fbcdn/cdninstagram media even when VPN IP is rate-limited with 429 / 1675004)
        if let shortcode, !shortcode.isEmpty {
            let kind = (parsed?.postType == .post) ? "p" : "reel"
            if var proxyResult = await resolveViaEmbedProxy(shortcode: shortcode, kind: kind),
               !(proxyResult.mediaUrl ?? "").isEmpty {
                proxyResult.thumbnailUrl = proxyResult.thumbnailUrl ?? bestThumb
                if proxyResult.caption.isEmpty { proxyResult.caption = bestCaption }
                if proxyResult.authorUsername.isEmpty { proxyResult.authorUsername = bestAuthor }
                proxyResult.resolvedCanonicalUrl = workingUrl
                proxyResult.resolvedShortcode = shortcode
                return proxyResult
            }
        }

        if let bestImageFallback {
            return bestImageFallback
        }

        if let bestThumb, !bestThumb.isEmpty, parsed?.postType == .post {
            return ExtractedMedia(
                mediaUrl: bestThumb,
                thumbnailUrl: bestThumb,
                caption: bestCaption,
                authorUsername: bestAuthor,
                isVideo: false,
                downloadUserAgent: Self.desktopUserAgent,
                downloadReferer: "https://www.instagram.com/",
                resolvedCanonicalUrl: workingUrl,
                resolvedShortcode: shortcode,
                slides: [ExtractedSlide(mediaUrl: bestThumb, thumbnailUrl: bestThumb, isVideo: false)]
            )
        }

        return ExtractedMedia(
            mediaUrl: nil,
            thumbnailUrl: bestThumb,
            caption: bestCaption,
            authorUsername: bestAuthor,
            resolvedCanonicalUrl: workingUrl,
            resolvedShortcode: shortcode,
            failureHint: "دسترسی به فایل رسانه از اینستاگرام ممکن نشد (پست خصوصی، محدودیت موقت IP یا قطع بودن VPN). وضعیت اینترنت/VPN را بررسی کرده و دوباره تلاش کنید."
        )
    }

    /// Resolves direct Instagram CDN media URLs via `kkinstagram.com` when direct Instagram GraphQL/Embed endpoints hit HTTP 429 / Rate Limit on shared VPN IPs.
    private func resolveViaEmbedProxy(shortcode: String, kind: String) async -> ExtractedMedia? {
        let candidates = [
            "https://www.kkinstagram.com/\(kind)/\(shortcode)/",
            "https://www.kkinstagram.com/p/\(shortcode)/",
            "https://www.kkinstagram.com/videos/\(shortcode)/1"
        ]

        let delegate = NoRedirectDelegate()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 14
        let noRedirectSession = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { noRedirectSession.invalidateAndCancel() }

        for candidate in candidates {
            guard let url = URL(string: candidate) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue(Self.telegramBotUA, forHTTPHeaderField: "User-Agent")
            req.setValue("text/html,application/xhtml+xml,*/*", forHTTPHeaderField: "Accept")

            do {
                let (data, resp) = try await noRedirectSession.data(for: req)
                guard let http = resp as? HTTPURLResponse else { continue }

                // Case 1: 301/302 redirect directly to Instagram CDN (fbcdn.net / cdninstagram.com)
                if (300...399).contains(http.statusCode),
                   let location = http.value(forHTTPHeaderField: "Location"),
                   Self.isVerifiedInstagramMediaCdn(location) {
                    let isVideo = await Self.detectIsVideo(urlString: location, session: session)
                    let slide = ExtractedSlide(
                        mediaUrl: location,
                        thumbnailUrl: isVideo ? nil : location,
                        isVideo: isVideo
                    )
                    return ExtractedMedia(
                        mediaUrl: location,
                        thumbnailUrl: isVideo ? nil : location,
                        isVideo: isVideo,
                        downloadUserAgent: Self.desktopUserAgent,
                        downloadReferer: "https://www.instagram.com/",
                        slides: [slide]
                    )
                }

                // Case 2: 200 HTML response with OpenGraph metadata (`og:video` / `og:image`)
                let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                if http.statusCode == 200 && ct.contains("text/html"),
                   let html = String(data: data, encoding: .utf8) {
                    let parsedHtml = Self.parseHtmlForMedia(html)
                    if let mediaUrl = parsedHtml.mediaUrl,
                       Self.isVerifiedInstagramMediaCdn(mediaUrl) || mediaUrl.contains("kkinstagram.com/") {
                        return parsedHtml
                    }
                }
            } catch {
                continue
            }
        }
        return nil
    }

    public static func isVerifiedInstagramMediaCdn(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString),
              let host = url.host?.lowercased(),
              url.scheme?.lowercased() == "https" else {
            return false
        }
        if host == "www.instagram.com" || host == "instagram.com" {
            return false
        }
        return host.contains("fbcdn.net")
            || host.contains("cdninstagram.com")
            || host.contains("scontent")
            || host.contains("akamaihd.net")
    }

    private static func detectIsVideo(urlString: String, session: URLSession) async -> Bool {
        let lower = urlString.lowercased()
        if lower.contains(".mp4") || lower.contains("/o1/v/") || lower.contains("/v/t2/") || lower.contains("video") {
            return true
        }
        if lower.contains(".jpg") || lower.contains(".jpeg") || lower.contains(".webp") || lower.contains(".png") {
            return false
        }
        // Quick HEAD check for Content-Type
        guard let url = URL(string: urlString) else { return true }
        var head = URLRequest(url: url)
        head.httpMethod = "HEAD"
        head.setValue(desktopUserAgent, forHTTPHeaderField: "User-Agent")
        head.setValue("https://www.instagram.com/", forHTTPHeaderField: "Referer")
        if let (_, resp) = try? await session.data(for: head),
           let http = resp as? HTTPURLResponse {
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if ct.hasPrefix("image/") { return false }
            if ct.hasPrefix("video/") { return true }
        }
        return true
    }

    private func queryPolarisLoggedOutGraphQl(
        mediaPk: String,
        refererUrl: String,
        lsd: String,
        cookie: String
    ) async -> ExtractedMedia? {
        await postGraphQl(
            variablesJson: #"{"media_id":"\#(mediaPk)"}"#,
            docId: Self.polarisDocId,
            friendlyName: Self.polarisFriendly,
            refererUrl: refererUrl,
            lsd: lsd,
            cookie: cookie
        )
    }

    private func queryPostActionGraphQl(
        shortcode: String,
        docId: String,
        refererUrl: String,
        lsd: String,
        cookie: String
    ) async -> ExtractedMedia? {
        let vars = #"{"shortcode":"\#(shortcode)","fetch_tagged_user_count":null,"hoisted_comment_id":null,"hoisted_reply_id":null}"#
        return await postGraphQl(
            variablesJson: vars,
            docId: docId,
            friendlyName: Self.postActionFriendly,
            refererUrl: refererUrl,
            lsd: lsd,
            cookie: cookie
        )
    }

    private func postGraphQl(
        variablesJson: String,
        docId: String,
        friendlyName: String,
        refererUrl: String,
        lsd: String,
        cookie: String
    ) async -> ExtractedMedia? {
        guard let url = URL(string: "https://www.instagram.com/api/graphql") else { return nil }
        let params: [(String, String)] = [
            ("av", "0"),
            ("__d", "www"),
            ("__user", "0"),
            ("__a", "1"),
            ("lsd", lsd),
            ("fb_api_caller_class", "RelayModern"),
            ("fb_api_req_friendly_name", friendlyName),
            ("server_timestamps", "true"),
            ("variables", variablesJson),
            ("doc_id", docId)
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = formUrlEncoded(params).data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue(Self.igAppId, forHTTPHeaderField: "X-IG-App-ID")
        req.setValue(lsd, forHTTPHeaderField: "X-FB-LSD")
        req.setValue(Self.igAsbdId, forHTTPHeaderField: "X-ASBD-ID")
        req.setValue(friendlyName, forHTTPHeaderField: "X-FB-Friendly-Name")
        req.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
        req.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
        req.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
        req.setValue("https://www.instagram.com", forHTTPHeaderField: "Origin")
        req.setValue(refererUrl, forHTTPHeaderField: "Referer")

        let trimmedCookie = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCookie.isEmpty {
            req.setValue(trimmedCookie, forHTTPHeaderField: "Cookie")
            if let csrf = Self.firstCapture(#"csrftoken=([^;\s]+)"#, in: trimmedCookie) {
                req.setValue(csrf, forHTTPHeaderField: "X-CSRFToken")
            }
        }

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let raw = String(data: data, encoding: .utf8) else {
                return nil
            }
            return Self.parsePolarisGraphQlJson(raw)
        } catch {
            return nil
        }
    }

    private func fetchOEmbed(canonicalUrl: String) async -> OEmbedMeta? {
        guard let encoded = canonicalUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.instagram.com/api/v1/oembed/?url=\(encoded)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(Self.igAppId, forHTTPHeaderField: "X-IG-App-ID")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            let mediaIdFull = (obj["media_id"] as? String) ?? ""
            let pkPart = mediaIdFull.components(separatedBy: "_").first ?? ""
            let pk = (!pkPart.isEmpty && pkPart.allSatisfy(\.isNumber)) ? pkPart : nil
            return OEmbedMeta(
                mediaPk: pk,
                thumbnailUrl: Self.httpString(obj["thumbnail_url"]),
                caption: ((obj["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                authorUsername: ((obj["author_name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } catch {
            return nil
        }
    }

    private func tryCustomResolver(endpoint: String, targetUrl: String) async -> ExtractedMedia? {
        guard let url = URL(string: endpoint) else { return nil }
        let body: [String: Any] = ["url": targetUrl, "videoQuality": "1080"]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = jsonData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("KhsSave/1.6", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            var slides: [ExtractedSlide] = []
            if let picker = obj["picker"] as? [[String: Any]] {
                for p in picker {
                    if let pUrl = Self.httpString(p["url"]) {
                        let pThumb = Self.httpString(p["thumb"])
                        let isVid = ((p["type"] as? String)?.lowercased() == "video") || SocialUrlParser.isDirectVideoUrl(pUrl)
                        slides.append(ExtractedSlide(mediaUrl: pUrl, thumbnailUrl: pThumb ?? (isVid ? nil : pUrl), isVideo: isVid))
                    }
                }
            }
            let direct = Self.httpString(obj["url"])
                ?? Self.httpString(obj["video_url"])
                ?? Self.httpString(obj["media_url"])
                ?? slides.first?.mediaUrl
            guard let mediaUrl = direct else { return nil }
            let thumb = Self.httpString(obj["thumbnail"]) ?? slides.first?.thumbnailUrl
            let title = (obj["title"] as? String) ?? ""
            let isVid = !mediaUrl.lowercased().hasSuffix(".jpg") && !mediaUrl.lowercased().hasSuffix(".webp") && !mediaUrl.lowercased().hasSuffix(".png")
            if slides.isEmpty {
                slides = [ExtractedSlide(mediaUrl: mediaUrl, thumbnailUrl: thumb, isVideo: isVid)]
            }
            return ExtractedMedia(
                mediaUrl: mediaUrl,
                thumbnailUrl: thumb,
                caption: title,
                isVideo: slides.first?.isVideo ?? isVid,
                slides: slides
            )
        } catch {
            return nil
        }
    }

    private func resolveRedirect(_ rawUrl: String) async -> String? {
        guard let url = URL(string: rawUrl) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (_, resp) = try await session.data(for: req)
            return resp.url?.absoluteString
        } catch {
            return nil
        }
    }

    private func fetchText(
        url rawUrl: String,
        userAgent: String,
        cookie: String,
        extraHeaders: [String: String] = [:]
    ) async -> String? {
        guard let url = URL(string: rawUrl) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9,fa;q=0.8", forHTTPHeaderField: "Accept-Language")
        let trimmedCookie = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCookie.isEmpty {
            req.setValue(trimmedCookie, forHTTPHeaderField: "Cookie")
        }
        for (k, v) in extraHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func formUrlEncoded(_ params: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return params.map { key, val in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed)?.replacingOccurrences(of: " ", with: "+") ?? key
            let v = val.addingPercentEncoding(withAllowedCharacters: allowed)?.replacingOccurrences(of: " ", with: "+") ?? val
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    private static func httpString(_ value: Any?) -> String? {
        guard let s = value as? String, s.hasPrefix("http") else { return nil }
        return s
    }

    private static func intVal(_ value: Any?) -> Int {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String, let i = Int(s) { return i }
        return 0
    }

    private static func firstCapture(_ pattern: String, in text: String, caseInsensitive: Bool = false) -> String? {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1 else { return nil }
        let r = match.range(at: 1)
        guard r.location != NSNotFound, let swiftRange = Range(r, in: text) else { return nil }
        return String(text[swiftRange])
    }
}

/// Prevents automatic redirect following when probing proxy 302 Location headers.
private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
