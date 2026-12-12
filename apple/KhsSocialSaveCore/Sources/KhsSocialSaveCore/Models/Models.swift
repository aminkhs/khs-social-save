import Foundation

/// Supported social & link post types (exact string parity with Android, Windows & save.aminkhs.com API).
public enum PostType: String, Codable, CaseIterable, Sendable {
    case reel = "REEL"
    case post = "POST"
    case story = "STORY"
    case tv = "TV"
    case youtube = "YOUTUBE"
    case youtubeShort = "YOUTUBE_SHORT"
    case xPost = "X_POST"
    case link = "LINK"

    public var labelFa: String {
        switch self {
        case .reel: return "ریلز"
        case .post: return "پست"
        case .story: return "استوری"
        case .tv: return "ویدیو"
        case .youtube: return "یوتیوب"
        case .youtubeShort: return "شورتس یوتیوب"
        case .xPost: return "پست X (توییتر)"
        case .link: return "لینک"
        }
    }

    public var badgeEn: String {
        switch self {
        case .reel: return "REEL"
        case .post: return "POST"
        case .story: return "STORY"
        case .tv: return "IGTV"
        case .youtube: return "YOUTUBE"
        case .youtubeShort: return "SHORTS"
        case .xPost: return "X"
        case .link: return "LINK"
        }
    }

    public var isYouTube: Bool { self == .youtube || self == .youtubeShort }
    public var isTwitter: Bool { self == .xPost }
    public var isInstagram: Bool {
        self == .reel || self == .post || self == .story || self == .tv
    }

    public static func fromRaw(_ raw: String?) -> PostType {
        guard let raw else { return .link }
        return PostType(rawValue: raw.uppercased()) ?? .link
    }
}

public enum DownloadStatus: String, Codable, CaseIterable, Sendable {
    case none = "NONE"
    case queued = "QUEUED"
    case downloading = "DOWNLOADING"
    case completed = "COMPLETED"
    case failed = "FAILED"

    public var labelFa: String {
        switch self {
        case .none: return "آنلاین"
        case .queued: return "در صف دانلود"
        case .downloading: return "در حال دانلود"
        case .completed: return "آفلاین"
        case .failed: return "خطای دانلود"
        }
    }

    public static func fromRaw(_ raw: String?) -> DownloadStatus {
        guard let raw else { return .none }
        return DownloadStatus(rawValue: raw.uppercased()) ?? .none
    }
}

public enum AutoDownloadMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off
    case wifi
    case always

    public var id: String { rawValue }

    public var labelFa: String {
        switch self {
        case .off: return "دستی (پیش‌فرض خاموش)"
        case .wifi: return "خودکار روی وای‌فای"
        case .always: return "همیشه خودکار"
        }
    }

    public var subtitleFa: String {
        switch self {
        case .off: return "در پنجره اشتراک‌گذاری خودت انتخاب می‌کنی دانلود شود یا نه"
        case .wifi: return "وقتی به وای‌فای وصل هستی، گزینه دانلود آفلاین روشن است"
        case .always: return "همیشه ویدیوها به محض ذخیره، برای تماشای آفلاین دانلود شوند"
        }
    }
}

public enum YouTubeQuality: Int, Codable, CaseIterable, Identifiable, Sendable {
    case p360 = 360
    case p720 = 720
    case p1080 = 1080

    public var id: Int { rawValue }
    public var height: Int { rawValue }

    public var badge: String { "\(rawValue)p" }

    public var shortSubtitleFa: String {
        switch self {
        case .p360: return "کم‌حجم"
        case .p720: return "پیش‌فرض"
        case .p1080: return "Full HD"
        }
    }

    public var labelFa: String {
        switch self {
        case .p360: return "360p (کم‌حجم)"
        case .p720: return "720p HD (پیش‌فرض)"
        case .p1080: return "1080p Full HD"
        }
    }

    public var downloadingLabelFa: String {
        switch self {
        case .p360: return "360p"
        case .p720: return "720p (پیش‌فرض)"
        case .p1080: return "1080p Full HD"
        }
    }

    public static func fromHeight(_ height: Int?) -> YouTubeQuality {
        guard let height else { return .p720 }
        return YouTubeQuality(rawValue: height) ?? .p720
    }
}

public enum ThemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var labelFa: String {
        switch self {
        case .system: return "سیستم"
        case .light: return "روشن"
        case .dark: return "تاریک"
        }
    }
}

/// One slide inside a single or multi-slide (carousel) Instagram or X/Twitter post.
public struct MediaSlide: Codable, Hashable, Identifiable, Sendable {
    public var index: Int
    public var remoteUrl: String
    public var thumbnailUrl: String?
    public var isVideo: Bool
    /// Relative path inside the App Group container (e.g. `offline_media/ig_abc_1_s0.jpg`), resilient across iOS container relocations.
    public var localRelPath: String?
    public var fileSizeBytes: Int64

    public var id: Int { index }

    public init(
        index: Int,
        remoteUrl: String,
        thumbnailUrl: String? = nil,
        isVideo: Bool = false,
        localRelPath: String? = nil,
        fileSizeBytes: Int64 = 0
    ) {
        self.index = index
        self.remoteUrl = remoteUrl
        self.thumbnailUrl = thumbnailUrl
        self.isVideo = isVideo
        self.localRelPath = localRelPath
        self.fileSizeBytes = fileSizeBytes
    }

    public var resolvedLocalURL: URL? {
        guard let rel = localRelPath, !rel.isEmpty else { return nil }
        let url = AppGroupContainer.resolveFileURL(relativePath: rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var isDownloaded: Bool {
        resolvedLocalURL != nil
    }

    public var previewSource: String? {
        if let local = resolvedLocalURL {
            return local.path
        }
        if let thumb = thumbnailUrl, !thumb.isEmpty {
            return thumb
        }
        if !isVideo && !remoteUrl.isEmpty {
            return remoteUrl
        }
        return nil
    }
}

public struct CollectionItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var syncId: String
    public var name: String
    public var colorKey: String
    public var isDefault: Bool
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?

    public init(
        id: String = UUID().uuidString,
        syncId: String? = nil,
        name: String,
        colorKey: String = CollectionColor.mint.rawValue,
        isDefault: Bool = false,
        createdAt: Int64 = KhsClock.nowMs(),
        updatedAt: Int64 = KhsClock.nowMs(),
        deletedAt: Int64? = nil
    ) {
        self.id = id
        self.syncId = syncId ?? id
        self.name = name
        self.colorKey = colorKey
        self.isDefault = isDefault
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }

    public var color: CollectionColor {
        CollectionColor.fromKey(colorKey)
    }

    public var isDeleted: Bool { deletedAt != nil }
}

public struct SavedItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var syncId: String
    public var collectionId: String?
    public var originalUrl: String
    public var canonicalUrl: String
    public var shortcode: String?
    public var postType: PostType
    public var title: String
    public var caption: String
    public var authorUsername: String
    public var remoteThumbnailUrl: String?
    public var remoteMediaUrl: String?
    public var isVideo: Bool
    public var downloadStatus: DownloadStatus
    public var downloadProgress: Int
    public var localMediaRelPath: String?
    public var localThumbnailRelPath: String?
    public var fileSizeBytes: Int64
    public var downloadError: String?
    public var savedAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var pinnedAt: Int64?
    public var slides: [MediaSlide]
    /// Flag set by Share Extension so the Main App can automatically pick up background downloads on launch/foreground.
    public var pendingOfflineDownload: Bool

    public init(
        id: String = UUID().uuidString,
        syncId: String? = nil,
        collectionId: String? = nil,
        originalUrl: String,
        canonicalUrl: String,
        shortcode: String? = nil,
        postType: PostType = .reel,
        title: String = "",
        caption: String = "",
        authorUsername: String = "",
        remoteThumbnailUrl: String? = nil,
        remoteMediaUrl: String? = nil,
        isVideo: Bool = true,
        downloadStatus: DownloadStatus = .none,
        downloadProgress: Int = 0,
        localMediaRelPath: String? = nil,
        localThumbnailRelPath: String? = nil,
        fileSizeBytes: Int64 = 0,
        downloadError: String? = nil,
        savedAt: Int64 = KhsClock.nowMs(),
        updatedAt: Int64 = KhsClock.nowMs(),
        deletedAt: Int64? = nil,
        pinnedAt: Int64? = nil,
        slides: [MediaSlide] = [],
        pendingOfflineDownload: Bool = false
    ) {
        self.id = id
        self.syncId = syncId ?? id
        self.collectionId = collectionId
        self.originalUrl = originalUrl
        self.canonicalUrl = canonicalUrl
        self.shortcode = shortcode
        self.postType = postType
        self.title = title
        self.caption = caption
        self.authorUsername = authorUsername
        self.remoteThumbnailUrl = remoteThumbnailUrl
        self.remoteMediaUrl = remoteMediaUrl
        self.isVideo = isVideo
        self.downloadStatus = downloadStatus
        self.downloadProgress = downloadProgress
        self.localMediaRelPath = localMediaRelPath
        self.localThumbnailRelPath = localThumbnailRelPath
        self.fileSizeBytes = fileSizeBytes
        self.downloadError = downloadError
        self.savedAt = savedAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.pinnedAt = pinnedAt
        self.slides = slides
        self.pendingOfflineDownload = pendingOfflineDownload
    }

    public var isPinned: Bool { pinnedAt != nil }
    public var isDeleted: Bool { deletedAt != nil }

    public var resolvedLocalMediaURL: URL? {
        guard let rel = localMediaRelPath, !rel.isEmpty else { return nil }
        let url = AppGroupContainer.resolveFileURL(relativePath: rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var resolvedLocalThumbnailURL: URL? {
        guard let rel = localThumbnailRelPath, !rel.isEmpty else { return nil }
        let url = AppGroupContainer.resolveFileURL(relativePath: rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var downloadedSlidesCount: Int {
        slides.filter(\.isDownloaded).count
    }

    public var isOfflineReady: Bool {
        if downloadStatus == .completed, resolvedLocalMediaURL != nil {
            return true
        }
        return slides.contains(where: \.isDownloaded)
    }

    public var bestPreviewSource: String? {
        if let localThumb = resolvedLocalThumbnailURL {
            return localThumb.path
        }
        if let slideThumb = slides.first?.previewSource {
            return slideThumb
        }
        if let remoteThumb = remoteThumbnailUrl, !remoteThumb.isEmpty {
            return remoteThumb
        }
        if !isVideo, let localMedia = resolvedLocalMediaURL {
            return localMedia.path
        }
        if !isVideo, let remoteMedia = remoteMediaUrl, !remoteMedia.isEmpty {
            return remoteMedia
        }
        return nil
    }

    public var displayTitle: String {
        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        if !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let firstLine = caption.split(whereSeparator: \.isNewline).first.map(String.init) ?? caption
            return String(firstLine.prefix(70))
        }
        if !authorUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return postType.isYouTube ? authorUsername : "@\(authorUsername)"
        }
        if let code = shortcode, !code.isEmpty {
            return "\(postType.labelFa) • \(code)"
        }
        return canonicalUrl
    }

    public var defaultReferer: String {
        if postType.isYouTube { return "https://www.youtube.com/" }
        if postType.isTwitter { return "https://x.com/" }
        return "https://www.instagram.com/"
    }
}

public struct CollectionSummary: Identifiable, Hashable, Sendable {
    public var collection: CollectionItem
    public var itemCount: Int
    public var offlineCount: Int
    public var previewSources: [String]

    public var id: String { collection.id }

    public init(collection: CollectionItem, itemCount: Int, offlineCount: Int, previewSources: [String]) {
        self.collection = collection
        self.itemCount = itemCount
        self.offlineCount = offlineCount
        self.previewSources = previewSources
    }
}

public struct UserPreferences: Codable, Equatable, Sendable {
    public static let defaultSyncServerUrl = "https://save.aminkhs.com"

    public var themeMode: ThemeMode
    public var autoDownloadMode: AutoDownloadMode
    public var youtubeQuality: YouTubeQuality
    public var wifiOnlyDownloads: Bool
    public var loopVideos: Bool
    public var lastUsedCollectionId: String
    public var customResolverUrl: String
    public var instagramCookie: String
    public var syncServerUrl: String
    public var authToken: String
    public var authUsername: String
    public var lastSyncAt: Int64
    public var lastSyncStatus: String

    public init(
        themeMode: ThemeMode = .system,
        autoDownloadMode: AutoDownloadMode = .off,
        youtubeQuality: YouTubeQuality = .p720,
        wifiOnlyDownloads: Bool = false,
        loopVideos: Bool = true,
        lastUsedCollectionId: String = "",
        customResolverUrl: String = "",
        instagramCookie: String = "",
        syncServerUrl: String = UserPreferences.defaultSyncServerUrl,
        authToken: String = "",
        authUsername: String = "",
        lastSyncAt: Int64 = 0,
        lastSyncStatus: String = ""
    ) {
        self.themeMode = themeMode
        self.autoDownloadMode = autoDownloadMode
        self.youtubeQuality = youtubeQuality
        self.wifiOnlyDownloads = wifiOnlyDownloads
        self.loopVideos = loopVideos
        self.lastUsedCollectionId = lastUsedCollectionId
        self.customResolverUrl = customResolverUrl
        self.instagramCookie = instagramCookie
        self.syncServerUrl = syncServerUrl
        self.authToken = authToken
        self.authUsername = authUsername
        self.lastSyncAt = lastSyncAt
        self.lastSyncStatus = lastSyncStatus
    }

    public var isLoggedIn: Bool {
        !authToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !authUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum KhsClock {
    public static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }
}
