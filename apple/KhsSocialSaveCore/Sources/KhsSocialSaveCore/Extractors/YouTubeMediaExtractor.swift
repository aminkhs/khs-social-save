import Foundation

/// Extracts metadata and directly downloadable video/audio streams for YouTube videos & Shorts
/// using YouTube's InnerTube `/youtubei/v1/player` API (no login or external server required).
public final class YouTubeMediaExtractor: Sendable {
    private struct InnerTubeClient: Sendable {
        let clientName: String
        let clientIdHeader: String
        let clientVersion: String
        let userAgent: String
        let osName: String
        let osVersion: String
        let androidSdkVersion: Int?
        let deviceMake: String?
        let deviceModel: String?
    }

    private static let desktopUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private static let clients: [InnerTubeClient] = [
        InnerTubeClient(
            clientName: "ANDROID",
            clientIdHeader: "3",
            clientVersion: "20.10.38",
            userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
            osName: "Android",
            osVersion: "14",
            androidSdkVersion: 34,
            deviceMake: nil,
            deviceModel: nil
        ),
        InnerTubeClient(
            clientName: "IOS",
            clientIdHeader: "5",
            clientVersion: "20.10.4",
            userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            osName: "iPhone",
            osVersion: "18.3.2.22D82",
            androidSdkVersion: nil,
            deviceMake: "Apple",
            deviceModel: "iPhone16,2"
        ),
        InnerTubeClient(
            clientName: "ANDROID_VR",
            clientIdHeader: "28",
            clientVersion: "1.65.10",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            osName: "Android",
            osVersion: "12L",
            androidSdkVersion: 32,
            deviceMake: "Oculus",
            deviceModel: "Quest 3"
        )
    ]

    private let session: URLSession

    public init(session: URLSession = InstagramMediaExtractor.defaultSession()) {
        self.session = session
    }

    /// Pure parser for InnerTube `/youtubei/v1/player` JSON (unit-testable without network).
    public static func parsePlayerResponse(
        _ rawJson: String,
        videoId: String,
        clientUserAgent: String,
        maxHeight: Int = 720
    ) -> ExtractedMedia? {
        guard let data = rawJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let status = ((root["playabilityStatus"] as? [String: Any])?["status"] as? String) ?? ""
        guard status == "OK" else { return nil }

        let details = root["videoDetails"] as? [String: Any]
        let title = ((details?["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let author = ((details?["author"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let shortDesc = ((details?["shortDescription"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let thumbsArr = (details?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let thumbUrl = pickBestThumbnail(thumbsArr) ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"

        guard let streamingData = root["streamingData"] as? [String: Any] else { return nil }
        let formats = streamingData["formats"] as? [[String: Any]] ?? []
        let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] ?? []

        // 1. Progressive MP4 streams
        var bestProgressiveUrl: String?
        var bestProgressiveHeight = -1
        for f in formats {
            guard let url = f["url"] as? String, url.hasPrefix("http") else { continue }
            let mime = ((f["mimeType"] as? String) ?? "").lowercased()
            guard mime.hasPrefix("video/mp4") else { continue }
            let h = intVal(f["height"])
            if h <= maxHeight && h > bestProgressiveHeight {
                bestProgressiveHeight = h
                bestProgressiveUrl = url
            }
        }
        if bestProgressiveUrl == nil {
            for f in formats {
                guard let url = f["url"] as? String, url.hasPrefix("http") else { continue }
                let mime = ((f["mimeType"] as? String) ?? "").lowercased()
                guard mime.hasPrefix("video/mp4") else { continue }
                let h = intVal(f["height"])
                if bestProgressiveHeight < 0 || h < bestProgressiveHeight {
                    bestProgressiveHeight = h
                    bestProgressiveUrl = url
                }
            }
        }

        // 2. Adaptive H.264 (avc1) + AAC (mp4a) for lossless AVFoundation muxing
        var bestAdaptiveVideoUrl: String?
        var bestAdaptiveVideoHeight = -1
        var bestAdaptiveVideoScore: Int64 = -1
        var bestAdaptiveAudioUrl: String?
        var bestAdaptiveAudioBitrate = -1

        if maxHeight > 360 {
            for f in adaptive {
                guard let url = f["url"] as? String, url.hasPrefix("http") else { continue }
                let mime = ((f["mimeType"] as? String) ?? "").lowercased()
                let h = intVal(f["height"])
                let bitrate = intVal(f["bitrate"])
                let itag = intVal(f["itag"])

                if mime.hasPrefix("video/mp4") && mime.contains("avc1") && (361...maxHeight).contains(h) {
                    let standardBonus: Int64
                    if itag == 137 || itag == 136 {
                        standardBonus = 500_000_000
                    } else if itag == 299 || itag == 298 {
                        standardBonus = 400_000_000
                    } else {
                        standardBonus = 0
                    }
                    let score = (Int64(h) * 1_000_000_000) + standardBonus + Int64(bitrate)
                    if score > bestAdaptiveVideoScore {
                        bestAdaptiveVideoScore = score
                        bestAdaptiveVideoHeight = h
                        bestAdaptiveVideoUrl = url
                    }
                } else if mime.hasPrefix("audio/mp4") && mime.contains("mp4a") {
                    let preferred = (itag == 140)
                    if preferred
                        || (bestAdaptiveAudioUrl == nil && bitrate > bestAdaptiveAudioBitrate)
                        || (bestAdaptiveAudioBitrate < 128_000 && bitrate > bestAdaptiveAudioBitrate) {
                        bestAdaptiveAudioBitrate = preferred ? 1_000_000 : bitrate
                        bestAdaptiveAudioUrl = url
                    }
                }
            }
        }

        let useProgressiveDirectly = bestProgressiveUrl != nil && bestProgressiveHeight >= maxHeight
        let useAdaptiveHd = !useProgressiveDirectly
            && bestAdaptiveVideoUrl != nil
            && bestAdaptiveAudioUrl != nil
            && bestAdaptiveVideoHeight > bestProgressiveHeight

        let chosenMediaUrl: String?
        if useProgressiveDirectly {
            chosenMediaUrl = bestProgressiveUrl
        } else if useAdaptiveHd {
            chosenMediaUrl = bestAdaptiveVideoUrl
        } else {
            chosenMediaUrl = bestProgressiveUrl
        }
        guard let mediaUrl = chosenMediaUrl else { return nil }

        let chosenAudioUrl = useAdaptiveHd ? bestAdaptiveAudioUrl : nil
        let fallbackProg = useAdaptiveHd ? bestProgressiveUrl : nil
        let chosenHeight = useProgressiveDirectly ? bestProgressiveHeight : (useAdaptiveHd ? bestAdaptiveVideoHeight : bestProgressiveHeight)

        return ExtractedMedia(
            mediaUrl: mediaUrl,
            audioUrl: chosenAudioUrl,
            fallbackProgressiveUrl: fallbackProg,
            thumbnailUrl: thumbUrl,
            title: title,
            caption: String(shortDesc.prefix(400)),
            authorUsername: author,
            isVideo: true,
            downloadUserAgent: clientUserAgent,
            downloadReferer: "https://www.youtube.com/",
            videoQualityLabel: chosenHeight > 0 ? "\(chosenHeight)p" : "\(maxHeight)p"
        )
    }

    private static func pickBestThumbnail(_ arr: [[String: Any]]?) -> String? {
        guard let arr, !arr.isEmpty else { return nil }
        var bestUrl: String?
        var bestWidth = -1
        for obj in arr {
            guard let url = obj["url"] as? String, url.hasPrefix("http") else { continue }
            let w = intVal(obj["width"])
            if w >= bestWidth {
                bestWidth = w
                bestUrl = url
            }
        }
        return bestUrl
    }

    /// Extracts streams from all playable InnerTube clients (`ANDROID` -> `IOS` -> `ANDROID_VR`)
    /// so the download manager can automatically fail over if one client's CDN stream returns HTTP 403.
    public func extractAllCandidates(
        videoId: String,
        canonicalUrl: String,
        maxHeight: Int = 720
    ) async -> [ExtractedMedia] {
        let visitorData = await fetchVisitorData()
        var results: [ExtractedMedia] = []
        for cfg in Self.clients {
            if var result = await queryInnerTube(cfg: cfg, videoId: videoId, visitorData: visitorData, maxHeight: maxHeight),
               !(result.mediaUrl ?? "").isEmpty {
                result.resolvedCanonicalUrl = canonicalUrl
                result.resolvedShortcode = videoId
                results.append(result)
            }
        }
        return results
    }

    public func extract(
        videoId: String,
        canonicalUrl: String,
        maxHeight: Int = 720
    ) async -> ExtractedMedia {
        let visitorData = await fetchVisitorData()

        for cfg in Self.clients {
            if var result = await queryInnerTube(cfg: cfg, videoId: videoId, visitorData: visitorData, maxHeight: maxHeight),
               !(result.mediaUrl ?? "").isEmpty {
                result.resolvedCanonicalUrl = canonicalUrl
                result.resolvedShortcode = videoId
                return result
            }
        }

        let oembed = await fetchYouTubeOEmbed(canonicalUrl: canonicalUrl, videoId: videoId)
        return ExtractedMedia(
            mediaUrl: nil,
            thumbnailUrl: oembed?.thumbnailUrl ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg",
            title: oembed?.title ?? "",
            caption: oembed?.title ?? "",
            authorUsername: oembed?.authorUsername ?? "",
            isVideo: true,
            resolvedCanonicalUrl: canonicalUrl,
            resolvedShortcode: videoId,
            failureHint: "دسترسی به استریم ویدیوی یوتیوب ممکن نشد (ویدیوی محدودشده، فیلترینگ یا قطع بودن VPN). وضعیت اتصال/VPN را بررسی کنید یا دوباره تلاش کنید."
        )
    }

    private func fetchVisitorData() async -> String {
        guard let url = URL(string: "https://www.youtube.com/sw.js_data") else { return "" }
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8),
                  let regex = try? NSRegularExpression(pattern: #""(Cg[A-Za-z0-9_\-%]{15,})""#) else {
                return ""
            }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            guard let match = regex.firstMatch(in: text, range: range),
                  let r = Range(match.range(at: 1), in: text) else { return "" }
            return String(text[r])
        } catch {
            return ""
        }
    }

    private func queryInnerTube(
        cfg: InnerTubeClient,
        videoId: String,
        visitorData: String,
        maxHeight: Int
    ) async -> ExtractedMedia? {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        var clientObj: [String: Any] = [
            "clientName": cfg.clientName,
            "clientVersion": cfg.clientVersion,
            "hl": "en",
            "gl": "US",
            "osName": cfg.osName,
            "osVersion": cfg.osVersion
        ]
        if !visitorData.isEmpty { clientObj["visitorData"] = visitorData }
        if let sdk = cfg.androidSdkVersion { clientObj["androidSdkVersion"] = sdk }
        if let make = cfg.deviceMake { clientObj["deviceMake"] = make }
        if let model = cfg.deviceModel { clientObj["deviceModel"] = model }

        let payload: [String: Any] = [
            "videoId": videoId,
            "context": ["client": clientObj],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(cfg.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(cfg.clientIdHeader, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(cfg.clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        if !visitorData.isEmpty {
            req.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let raw = String(data: data, encoding: .utf8) else {
                return nil
            }
            return Self.parsePlayerResponse(raw, videoId: videoId, clientUserAgent: cfg.userAgent, maxHeight: maxHeight)
        } catch {
            return nil
        }
    }

    private func fetchYouTubeOEmbed(canonicalUrl: String, videoId: String) async -> ExtractedMedia? {
        guard let encoded = canonicalUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.youtube.com/oembed?url=\(encoded)&format=json") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            let thumb = (obj["thumbnail_url"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil }
                ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
            return ExtractedMedia(
                thumbnailUrl: thumb,
                title: ((obj["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                authorUsername: ((obj["author_name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } catch {
            return nil
        }
    }

    private static func intVal(_ value: Any?) -> Int {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String, let i = Int(s) { return i }
        return 0
    }
}
