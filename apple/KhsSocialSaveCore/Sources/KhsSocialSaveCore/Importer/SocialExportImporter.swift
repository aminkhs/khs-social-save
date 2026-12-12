import Foundation

public struct ImportedItem: Equatable, Sendable {
    public let originalUrl: String
    public let canonicalUrl: String
    public let shortcode: String?
    public let postType: PostType
    public let title: String
    public let caption: String
    public let authorUsername: String
    public let isVideo: Bool
    public let savedAt: Int64

    public init(
        originalUrl: String,
        canonicalUrl: String,
        shortcode: String?,
        postType: PostType,
        title: String,
        caption: String,
        authorUsername: String,
        isVideo: Bool,
        savedAt: Int64
    ) {
        self.originalUrl = originalUrl
        self.canonicalUrl = canonicalUrl
        self.shortcode = shortcode
        self.postType = postType
        self.title = title
        self.caption = caption
        self.authorUsername = authorUsername
        self.isVideo = isVideo
        self.savedAt = savedAt
    }
}

public struct ImportedCollection: Equatable, Sendable {
    public let name: String
    public let colorKey: String
    public let isDefaultBucket: Bool
    public let items: [ImportedItem]

    public init(name: String, colorKey: String, isDefaultBucket: Bool = false, items: [ImportedItem]) {
        self.name = name
        self.colorKey = colorKey
        self.isDefaultBucket = isDefaultBucket
        self.items = items
    }
}

public struct ImportParseResult: Equatable, Sendable {
    public let collections: [ImportedCollection]
    public let totalItems: Int

    public init(collections: [ImportedCollection], totalItems: Int) {
        self.collections = collections
        self.totalItems = totalItems
    }
}

/// Parses saved collections exports from:
/// 1. Native KHS JSON backups (`app: "KhsSave"`)
/// 2. Muse / custom HTML exports containing `var COLLECTIONS = [...]` (with smart deduplication of `ALL_MEDIA_AUTO_COLLECTION`)
/// 3. Official Meta/Instagram Data Export JSON (`saved_saved_collections` / `saved_saved_media`)
/// 4. Generic HTML/text files containing Instagram, YouTube, or X links
public enum SocialExportImporter {
    private static let pastelCycle = ["mint", "butter", "sky", "lilac", "neutral", "dark"]

    public static func isNativeKhsBackup(_ rawText: String) -> Bool {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        let app = (obj["app"] as? String) ?? ""
        return app.lowercased().hasPrefix("khssave") && obj["items"] != nil
    }

    public static func parseExport(_ rawText: String) -> ImportParseResult {
        // Strategy 1: Muse HTML export with `var COLLECTIONS = [...]`
        if let museJson = extractJsArrayAfterVar(html: rawText, varName: "COLLECTIONS") {
            let parsed = parseMuseCollectionsJson(museJson)
            if !parsed.collections.isEmpty || parsed.totalItems > 0 {
                return parsed
            }
        }

        // Strategy 2: Official Instagram JSON export
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if let metaParsed = parseOfficialInstagramJson(trimmed), metaParsed.totalItems > 0 {
                return metaParsed
            }
        }

        // Strategy 3: Fallback generic HTML/text link extractor
        return parseGenericHtmlLinks(rawText)
    }

    public static func extractJsArrayAfterVar(html: String, varName: String) -> String? {
        let pattern = "(?:var|let|const)\\s+\(NSRegularExpression.escapedPattern(for: varName))\\s*=\\s*\\["
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = regex.firstMatch(in: html, range: nsRange),
              let matchRange = Range(match.range, in: html),
              let startBracket = html[matchRange].firstIndex(of: "[") else {
            return nil
        }

        var depth = 0
        var inString = false
        var escape = false
        var idx = startBracket

        while idx < html.endIndex {
            let ch = html[idx]
            if escape {
                escape = false
            } else if ch == "\\" && inString {
                escape = true
            } else if ch == "\"" {
                inString.toggle()
            } else if !inString {
                if ch == "[" {
                    depth += 1
                } else if ch == "]" {
                    depth -= 1
                    if depth == 0 {
                        let endIndex = html.index(after: idx)
                        return String(html[startBracket..<endIndex])
                    }
                }
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    private static func parseMuseCollectionsJson(_ jsonArrayStr: String) -> ImportParseResult {
        guard let data = jsonArrayStr.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return ImportParseResult(collections: [], totalItems: 0)
        }

        var personalRaw: [[String: Any]] = []
        var autoRaw: [[String: Any]] = []

        for obj in arr {
            let id = (obj["id"] as? String) ?? ""
            let privacy = ((obj["privacy"] as? String) ?? "").lowercased()
            if privacy == "auto" || id.caseInsensitiveCompare("ALL_MEDIA_AUTO_COLLECTION") == .orderedSame {
                autoRaw.append(obj)
            } else {
                personalRaw.append(obj)
            }
        }

        var assignedCanonicalUrls = Set<String>()
        var outCollections: [ImportedCollection] = []
        var colorIdx = 0

        // 1. Personal/collaborative collections first
        for colObj in personalRaw {
            let name = ((colObj["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let itemsArr = colObj["items"] as? [[String: Any]] ?? []
            var seenInCol = Set<String>()
            var importedItems: [ImportedItem] = []

            for itemObj in itemsArr {
                guard let converted = convertMuseItem(itemObj) else { continue }
                if seenInCol.insert(converted.canonicalUrl).inserted {
                    importedItems.append(converted)
                    assignedCanonicalUrls.insert(converted.canonicalUrl)
                }
            }

            outCollections.append(
                ImportedCollection(
                    name: name,
                    colorKey: pastelCycle[colorIdx % pastelCycle.count],
                    isDefaultBucket: false,
                    items: importedItems
                )
            )
            colorIdx += 1
        }

        // 2. Remaining uncategorized items from ALL_MEDIA_AUTO_COLLECTION
        var uncategorized: [ImportedItem] = []
        for autoObj in autoRaw {
            let itemsArr = autoObj["items"] as? [[String: Any]] ?? []
            for itemObj in itemsArr {
                guard let converted = convertMuseItem(itemObj) else { continue }
                if assignedCanonicalUrls.insert(converted.canonicalUrl).inserted {
                    uncategorized.append(converted)
                }
            }
        }

        if !uncategorized.isEmpty {
            outCollections.append(
                ImportedCollection(
                    name: "ذخیره‌های عمومی",
                    colorKey: "mint",
                    isDefaultBucket: true,
                    items: uncategorized
                )
            )
        }

        let total = outCollections.reduce(0) { $0 + $1.items.count }
        return ImportParseResult(collections: outCollections, totalItems: total)
    }

    private static func convertMuseItem(_ obj: [String: Any]) -> ImportedItem? {
        let rawUrl = ((obj["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawUrl.isEmpty, let parsed = SocialUrlParser.parse(rawUrl) else { return nil }

        let typeHint = ((obj["t"] as? String) ?? "").lowercased()
        let postType: PostType = switch typeHint {
        case "reel": .reel
        case "post": .post
        case "video", "tv", "igtv": .tv
        case "story": .story
        default: parsed.postType
        }
        let author = ((obj["u"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        let caption = cleanBiDiMarkers(((obj["cap"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        let savedAt = parseIsoDateMs((obj["date"] as? String) ?? "") ?? KhsClock.nowMs()
        let isVideo = postType == .reel || postType == .tv || postType.isYouTube

        return ImportedItem(
            originalUrl: parsed.originalUrl,
            canonicalUrl: parsed.canonicalUrl,
            shortcode: parsed.shortcode,
            postType: postType,
            title: "",
            caption: caption,
            authorUsername: author,
            isVideo: isVideo,
            savedAt: savedAt
        )
    }

    private static func parseOfficialInstagramJson(_ rawJson: String) -> ImportParseResult? {
        guard let data = rawJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        var cols: [ImportedCollection] = []
        var seenUrls = Set<String>()
        var colorIdx = 0

        if let colArr = root["saved_saved_collections"] as? [[String: Any]] {
            var currentName = "ذخیره‌های عمومی"
            var currentItems: [ImportedItem] = []

            func flush() {
                if !currentItems.isEmpty {
                    cols.append(
                        ImportedCollection(
                            name: currentName,
                            colorKey: pastelCycle[colorIdx % pastelCycle.count],
                            isDefaultBucket: currentName == "ذخیره‌های عمومی",
                            items: currentItems
                        )
                    )
                    colorIdx += 1
                    currentItems = []
                }
            }

            for entry in colArr {
                let title = (entry["title"] as? String) ?? ""
                guard let smd = entry["string_map_data"] as? [String: Any] else { continue }
                if title.caseInsensitiveCompare("Collection") == .orderedSame,
                   let nameObj = smd["Name"] as? [String: Any] {
                    flush()
                    let val = ((nameObj["value"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    currentName = val.isEmpty ? "ذخیره‌های عمومی" : val
                } else if let nameObj = smd["Name"] as? [String: Any] {
                    let href = (nameObj["href"] as? String) ?? ""
                    guard let parsed = SocialUrlParser.parse(href),
                          seenUrls.insert(parsed.canonicalUrl).inserted else { continue }
                    let tsSec = int64Val((smd["Added Time"] as? [String: Any])?["timestamp"])
                    let author = ((nameObj["value"] as? String) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                    currentItems.append(
                        ImportedItem(
                            originalUrl: parsed.originalUrl,
                            canonicalUrl: parsed.canonicalUrl,
                            shortcode: parsed.shortcode,
                            postType: parsed.postType,
                            title: "",
                            caption: "",
                            authorUsername: author,
                            isVideo: parsed.postType == .reel || parsed.postType == .tv,
                            savedAt: tsSec > 0 ? tsSec * 1000 : KhsClock.nowMs()
                        )
                    )
                }
            }
            flush()
        }

        if let mediaArr = root["saved_saved_media"] as? [[String: Any]] {
            var items: [ImportedItem] = []
            for entry in mediaArr {
                let author = ((entry["title"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                guard let smd = entry["string_map_data"] as? [String: Any],
                      let savedOn = smd["Saved on"] as? [String: Any] else { continue }
                let href = (savedOn["href"] as? String) ?? ""
                guard let parsed = SocialUrlParser.parse(href),
                      seenUrls.insert(parsed.canonicalUrl).inserted else { continue }
                let tsSec = int64Val(savedOn["timestamp"])
                items.append(
                    ImportedItem(
                        originalUrl: parsed.originalUrl,
                        canonicalUrl: parsed.canonicalUrl,
                        shortcode: parsed.shortcode,
                        postType: parsed.postType,
                        title: "",
                        caption: "",
                        authorUsername: author,
                        isVideo: parsed.postType == .reel || parsed.postType == .tv,
                        savedAt: tsSec > 0 ? tsSec * 1000 : KhsClock.nowMs()
                    )
                )
            }
            if !items.isEmpty {
                cols.append(
                    ImportedCollection(
                        name: "ذخیره‌های عمومی",
                        colorKey: "mint",
                        isDefaultBucket: true,
                        items: items
                    )
                )
            }
        }

        if cols.isEmpty { return nil }
        let total = cols.reduce(0) { $0 + $1.items.count }
        return ImportParseResult(collections: cols, totalItems: total)
    }

    private static func parseGenericHtmlLinks(_ html: String) -> ImportParseResult {
        let pattern = #"https?://(?:www\.|m\.)?(?:instagram\.com/(?:reel|reels|p|tv|stories)/[A-Za-z0-9_\-]+/?|youtu\.be/[A-Za-z0-9_\-]{11}|youtube\.com/(?:watch\?v=|shorts/)[A-Za-z0-9_\-]{11}|(?:x|twitter)\.com/[^/\s"'<>]+/status/\d{5,22})"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return ImportParseResult(collections: [], totalItems: 0)
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        let matches = regex.matches(in: html, range: range)
        var seen = Set<String>()
        var items: [ImportedItem] = []

        for m in matches {
            guard let swiftRange = Range(m.range, in: html),
                  let parsed = SocialUrlParser.parse(String(html[swiftRange])),
                  seen.insert(parsed.canonicalUrl).inserted else {
                continue
            }
            items.append(
                ImportedItem(
                    originalUrl: parsed.originalUrl,
                    canonicalUrl: parsed.canonicalUrl,
                    shortcode: parsed.shortcode,
                    postType: parsed.postType,
                    title: "",
                    caption: "",
                    authorUsername: "",
                    isVideo: parsed.postType == .reel || parsed.postType == .tv || parsed.postType.isYouTube,
                    savedAt: KhsClock.nowMs()
                )
            )
        }

        let cols = items.isEmpty ? [] : [
            ImportedCollection(name: "ذخیره‌های عمومی", colorKey: "mint", isDefaultBucket: true, items: items)
        ]
        return ImportParseResult(collections: cols, totalItems: items.count)
    }

    private static func parseIsoDateMs(_ raw: String) -> Int64? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        guard let date = fmt.date(from: trimmed) else { return nil }
        return Int64(date.timeIntervalSince1970 * 1000.0)
    }

    private static func cleanBiDiMarkers(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{2068}", with: "")
            .replacingOccurrences(of: "\u{2069}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func int64Val(_ value: Any?) -> Int64 {
        if let i = value as? Int64 { return i }
        if let i = value as? Int { return Int64(i) }
        if let n = value as? NSNumber { return n.int64Value }
        return 0
    }
}
