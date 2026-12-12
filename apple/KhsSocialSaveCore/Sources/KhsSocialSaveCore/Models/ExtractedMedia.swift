import Foundation

public struct ParsedShareUrl: Equatable, Sendable {
    public let originalUrl: String
    public let canonicalUrl: String
    public let shortcode: String?
    public let postType: PostType
    public let isInstagram: Bool
    public let isYouTube: Bool
    public let isTwitter: Bool
    public let isDirectMedia: Bool

    public init(
        originalUrl: String,
        canonicalUrl: String,
        shortcode: String?,
        postType: PostType,
        isInstagram: Bool,
        isYouTube: Bool = false,
        isTwitter: Bool = false,
        isDirectMedia: Bool = false
    ) {
        self.originalUrl = originalUrl
        self.canonicalUrl = canonicalUrl
        self.shortcode = shortcode
        self.postType = postType
        self.isInstagram = isInstagram
        self.isYouTube = isYouTube
        self.isTwitter = isTwitter
        self.isDirectMedia = isDirectMedia
    }
}

public struct ExtractedSlide: Equatable, Sendable {
    public let mediaUrl: String
    public let thumbnailUrl: String?
    public let isVideo: Bool

    public init(mediaUrl: String, thumbnailUrl: String? = nil, isVideo: Bool = false) {
        self.mediaUrl = mediaUrl
        self.thumbnailUrl = thumbnailUrl
        self.isVideo = isVideo
    }
}

public struct ExtractedMedia: Equatable, Sendable {
    public var mediaUrl: String?
    public var audioUrl: String?
    public var fallbackProgressiveUrl: String?
    public var thumbnailUrl: String?
    public var title: String
    public var caption: String
    public var authorUsername: String
    public var isVideo: Bool
    public var downloadUserAgent: String?
    public var downloadReferer: String?
    public var resolvedCanonicalUrl: String?
    public var resolvedShortcode: String?
    public var videoQualityLabel: String?
    public var slides: [ExtractedSlide]
    public var failureHint: String?

    public init(
        mediaUrl: String? = nil,
        audioUrl: String? = nil,
        fallbackProgressiveUrl: String? = nil,
        thumbnailUrl: String? = nil,
        title: String = "",
        caption: String = "",
        authorUsername: String = "",
        isVideo: Bool = true,
        downloadUserAgent: String? = nil,
        downloadReferer: String? = nil,
        resolvedCanonicalUrl: String? = nil,
        resolvedShortcode: String? = nil,
        videoQualityLabel: String? = nil,
        slides: [ExtractedSlide] = [],
        failureHint: String? = nil
    ) {
        self.mediaUrl = mediaUrl
        self.audioUrl = audioUrl
        self.fallbackProgressiveUrl = fallbackProgressiveUrl
        self.thumbnailUrl = thumbnailUrl
        self.title = title
        self.caption = caption
        self.authorUsername = authorUsername
        self.isVideo = isVideo
        self.downloadUserAgent = downloadUserAgent
        self.downloadReferer = downloadReferer
        self.resolvedCanonicalUrl = resolvedCanonicalUrl
        self.resolvedShortcode = resolvedShortcode
        self.videoQualityLabel = videoQualityLabel
        self.slides = slides
        self.failureHint = failureHint
    }
}
