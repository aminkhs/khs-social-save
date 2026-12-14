import Foundation

public struct MediaDownloadOutcome: Sendable {
    public var title: String
    public var caption: String
    public var authorUsername: String
    public var remoteThumbnailUrl: String?
    public var remoteMediaUrl: String?
    public var localThumbnailRelPath: String?
    public var localMediaRelPath: String?
    public var isVideo: Bool
    public var fileSizeBytes: Int64
    public var slides: [MediaSlide]
    public var status: DownloadStatus
    public var errorMessage: String?
    public var resolvedCanonicalUrl: String?
    public var resolvedShortcode: String?
}

/// Executes metadata extraction, thumbnail caching, single/multi-slide downloads,
/// and lossless YouTube HD/FHD AVFoundation muxing.
public final class MediaDownloadManager: Sendable {
    private let session: URLSession
    private let extractor: InstagramMediaExtractor

    public init(session: URLSession = InstagramMediaExtractor.defaultSession()) {
        self.session = session
        self.extractor = InstagramMediaExtractor(session: session)
    }

    public func processItem(
        _ item: SavedItem,
        prefs: UserPreferences,
        downloadMedia: Bool,
        directUrlOverride: String? = nil,
        slideIndex: Int = -1,
        onProgress: @escaping @Sendable (Int, [MediaSlide]?) async -> Void
    ) async -> MediaDownloadOutcome {
        if downloadMedia {
            await onProgress(5, nil)
        }

        let existingSlides = item.slides
        let canReuseSingleSlide = downloadMedia
            && slideIndex >= 0
            && slideIndex < existingSlides.count
            && existingSlides[slideIndex].remoteUrl.hasPrefix("http")

        // Step 1: Extract metadata & media URLs
        let extracted: ExtractedMedia
        if let override = directUrlOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            let isVid = SocialUrlParser.isDirectVideoUrl(override) || !override.lowercased().hasSuffix(".jpg")
            extracted = ExtractedMedia(
                mediaUrl: override,
                thumbnailUrl: item.remoteThumbnailUrl ?? (isVid ? nil : override),
                title: item.title,
                caption: item.caption,
                authorUsername: item.authorUsername,
                isVideo: isVid,
                slides: [ExtractedSlide(mediaUrl: override, thumbnailUrl: isVid ? item.remoteThumbnailUrl : override, isVideo: isVid)]
            )
        } else if canReuseSingleSlide {
            let s = existingSlides[slideIndex]
            extracted = ExtractedMedia(
                mediaUrl: s.remoteUrl,
                thumbnailUrl: item.remoteThumbnailUrl ?? s.thumbnailUrl,
                title: item.title,
                caption: item.caption,
                authorUsername: item.authorUsername,
                isVideo: item.isVideo,
                slides: existingSlides.map { ExtractedSlide(mediaUrl: $0.remoteUrl, thumbnailUrl: $0.thumbnailUrl, isVideo: $0.isVideo) }
            )
        } else {
            extracted = await extractor.extract(
                url: item.canonicalUrl,
                shortcodeHint: item.shortcode,
                customResolverUrl: prefs.customResolverUrl,
                instagramCookie: prefs.instagramCookie,
                youtubeMaxHeight: prefs.youtubeQuality.height
            )
        }

        // Merge newly extracted slides with any already-downloaded local slide files
        var workingSlides = mergeSlides(existing: existingSlides, extracted: extracted)

        let bestThumbRemote = extracted.thumbnailUrl
            ?? workingSlides.first?.thumbnailUrl
            ?? workingSlides.first(where: { !$0.isVideo })?.remoteUrl
            ?? item.remoteThumbnailUrl

        let defaultReferer = extracted.downloadReferer ?? item.defaultReferer
        let downloadUa = extracted.downloadUserAgent ?? InstagramMediaExtractor.desktopUserAgent

        // Step 2: Cache cover thumbnail locally with proper CDN headers
        var localThumbRel = item.localThumbnailRelPath
        if let thumbUrl = bestThumbRemote,
           let cachedRel = await downloadSmallThumbnail(
               url: thumbUrl,
               itemId: item.id,
               cookie: prefs.instagramCookie,
               referer: defaultReferer
           ) {
            localThumbRel = cachedRel
        }

        let resolvedTitle = item.title.isEmpty ? extracted.title : item.title
        let resolvedCaption = extracted.caption.isEmpty ? item.caption : extracted.caption
        let resolvedAuthor = extracted.authorUsername.isEmpty ? item.authorUsername : extracted.authorUsername
        let resolvedRemoteMedia = extracted.mediaUrl ?? workingSlides.first?.remoteUrl ?? item.remoteMediaUrl

        if !downloadMedia {
            return MediaDownloadOutcome(
                title: resolvedTitle,
                caption: resolvedCaption,
                authorUsername: resolvedAuthor,
                remoteThumbnailUrl: bestThumbRemote,
                remoteMediaUrl: resolvedRemoteMedia,
                localThumbnailRelPath: localThumbRel,
                localMediaRelPath: item.localMediaRelPath,
                isVideo: extracted.mediaUrl != nil ? extracted.isVideo : item.isVideo,
                fileSizeBytes: item.fileSizeBytes,
                slides: workingSlides,
                status: item.downloadStatus,
                errorMessage: nil,
                resolvedCanonicalUrl: extracted.resolvedCanonicalUrl,
                resolvedShortcode: extracted.resolvedShortcode
            )
        }

        let offlineDir = AppGroupContainer.offlineMediaDirectory()
        let prefix = item.postType.isYouTube ? "yt" : (item.postType.isTwitter ? "x" : "ig")
        let rawCode = extracted.resolvedShortcode ?? item.shortcode ?? "media"
        let safeCode = String(rawCode.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }.prefix(24))
        let safeItemKey = String(item.id.filter { $0.isLetter || $0.isNumber }.prefix(12))

        // Step 3A: Multi-slide carousel OR single-slide download
        let isMultiSlideJob = workingSlides.count > 1 || (slideIndex >= 0 && slideIndex < workingSlides.count)
        if isMultiSlideJob && (directUrlOverride ?? "").isEmpty && (extracted.audioUrl ?? "").isEmpty {
            let indicesToDownload: [Int] = (slideIndex >= 0 && slideIndex < workingSlides.count)
                ? [slideIndex]
                : Array(workingSlides.indices)
            let totalToProcess = max(1, indicesToDownload.count)
            var anyDownloadedOrExisting = false
            var lastError: String?

            for (stepIdx, idx) in indicesToDownload.enumerated() {
                let slide = workingSlides[idx]
                let startPct = 5 + (stepIdx * 90) / totalToProcess
                let endPct = 5 + ((stepIdx + 1) * 90) / totalToProcess

                if slide.isDownloaded {
                    anyDownloadedOrExisting = true
                    await onProgress(endPct, workingSlides)
                    continue
                }
                guard !slide.remoteUrl.isEmpty else { continue }

                let ext = slide.isVideo ? "mp4" : "jpg"
                let fileName = "\(prefix)_\(safeCode)_\(safeItemKey)_s\(idx).\(ext)"
                let tempURL = offlineDir.appendingPathComponent("\(fileName).part")

                do {
                    let contentType = try await downloadToFile(
                        urlString: slide.remoteUrl,
                        destURL: tempURL,
                        userAgent: downloadUa,
                        referer: defaultReferer,
                        cookie: prefs.instagramCookie,
                        progressStart: startPct,
                        progressEnd: endPct
                    ) { pct in
                        await onProgress(pct, nil)
                    }

                    let actualVid: Bool
                    if contentType.hasPrefix("video/") { actualVid = true }
                    else if contentType.hasPrefix("image/") { actualVid = false }
                    else { actualVid = slide.isVideo }

                    let finalName = "\(prefix)_\(safeCode)_\(safeItemKey)_s\(idx).\(actualVid ? "mp4" : "jpg")"
                    let finalURL = offlineDir.appendingPathComponent(finalName)
                    try moveIntoPlace(from: tempURL, to: finalURL)

                    let size = fileSize(at: finalURL)
                    workingSlides[idx] = MediaSlide(
                        index: idx,
                        remoteUrl: slide.remoteUrl,
                        thumbnailUrl: slide.thumbnailUrl,
                        isVideo: actualVid,
                        localRelPath: "offline_media/\(finalName)",
                        fileSizeBytes: size
                    )
                    anyDownloadedOrExisting = true
                    await onProgress(endPct, workingSlides)
                } catch {
                    try? FileManager.default.removeItem(at: tempURL)
                    lastError = error.localizedDescription
                }
            }

            if anyDownloadedOrExisting, let firstDownloaded = workingSlides.first(where: \.isDownloaded) {
                let totalBytes = workingSlides.filter(\.isDownloaded).reduce(Int64(0)) { acc, s in
                    acc + (s.resolvedLocalURL.map { fileSize(at: $0) } ?? s.fileSizeBytes)
                }
                if localThumbRel == nil {
                    if firstDownloaded.isVideo, let localURL = firstDownloaded.resolvedLocalURL {
                        localThumbRel = await saveExtractedVideoThumb(from: localURL, itemId: item.id)
                    } else {
                        localThumbRel = firstDownloaded.localRelPath
                    }
                }
                return MediaDownloadOutcome(
                    title: resolvedTitle,
                    caption: resolvedCaption,
                    authorUsername: resolvedAuthor,
                    remoteThumbnailUrl: bestThumbRemote,
                    remoteMediaUrl: resolvedRemoteMedia,
                    localThumbnailRelPath: localThumbRel,
                    localMediaRelPath: firstDownloaded.localRelPath,
                    isVideo: firstDownloaded.isVideo,
                    fileSizeBytes: totalBytes,
                    slides: workingSlides,
                    status: .completed,
                    errorMessage: nil,
                    resolvedCanonicalUrl: extracted.resolvedCanonicalUrl,
                    resolvedShortcode: extracted.resolvedShortcode
                )
            } else {
                // Preserve completed if any earlier slide is downloaded
                if let prev = workingSlides.first(where: \.isDownloaded) {
                    let prevBytes = workingSlides.filter(\.isDownloaded).reduce(Int64(0)) { $0 + $1.fileSizeBytes }
                    return MediaDownloadOutcome(
                        title: resolvedTitle,
                        caption: resolvedCaption,
                        authorUsername: resolvedAuthor,
                        remoteThumbnailUrl: bestThumbRemote,
                        remoteMediaUrl: resolvedRemoteMedia,
                        localThumbnailRelPath: localThumbRel,
                        localMediaRelPath: prev.localRelPath,
                        isVideo: prev.isVideo,
                        fileSizeBytes: prevBytes,
                        slides: workingSlides,
                        status: .completed,
                        errorMessage: lastError,
                        resolvedCanonicalUrl: extracted.resolvedCanonicalUrl,
                        resolvedShortcode: extracted.resolvedShortcode
                    )
                }
                return MediaDownloadOutcome(
                    title: resolvedTitle,
                    caption: resolvedCaption,
                    authorUsername: resolvedAuthor,
                    remoteThumbnailUrl: bestThumbRemote,
                    remoteMediaUrl: resolvedRemoteMedia,
                    localThumbnailRelPath: localThumbRel,
                    localMediaRelPath: item.localMediaRelPath,
                    isVideo: extracted.isVideo,
                    fileSizeBytes: item.fileSizeBytes,
                    slides: workingSlides,
                    status: .failed,
                    errorMessage: lastError ?? "دانلود اسلایدها ناموفق بود",
                    resolvedCanonicalUrl: extracted.resolvedCanonicalUrl,
                    resolvedShortcode: extracted.resolvedShortcode
                )
            }
        }

        // Step 3B: Single media item (Instagram Reel/Post, YouTube HD/FHD AVFoundation mux, X Video/Photo)
        guard let mediaUrl = extracted.mediaUrl ?? item.remoteMediaUrl, !mediaUrl.isEmpty else {
            return MediaDownloadOutcome(
                title: resolvedTitle,
                caption: resolvedCaption,
                authorUsername: resolvedAuthor,
                remoteThumbnailUrl: bestThumbRemote,
                remoteMediaUrl: resolvedRemoteMedia,
                localThumbnailRelPath: localThumbRel,
                localMediaRelPath: item.localMediaRelPath,
                isVideo: extracted.isVideo,
                fileSizeBytes: item.fileSizeBytes,
                slides: workingSlides,
                status: .failed,
                errorMessage: extracted.failureHint ?? "لینک دانلود مستقیم یافت نشد.",
                resolvedCanonicalUrl: extracted.resolvedCanonicalUrl,
                resolvedShortcode: extracted.resolvedShortcode
            )
        }

        let initialExt = extracted.isVideo ? "mp4" : "jpg"
        let baseName = "\(prefix)_\(safeCode)_\(safeItemKey)"
        let targetURL = offlineDir.appendingPathComponent("\(baseName).\(initialExt)")

        do {
            var actualIsVideo = extracted.isVideo

            if let audioUrl = extracted.audioUrl, !audioUrl.isEmpty, extracted.isVideo {
                // Build ordered list of YouTube candidates so if the first InnerTube client returns HTTP 403,
                // we automatically fail over to the next client (IOS / ANDROID_VR) before falling back to progressive.
                var candidates: [ExtractedMedia] = [extracted]
                if item.postType.isYouTube, let ytId = extracted.resolvedShortcode ?? item.shortcode, !ytId.isEmpty {
                    let extras = await YouTubeMediaExtractor(session: session).extractAllCandidates(
                        videoId: ytId,
                        canonicalUrl: extracted.resolvedCanonicalUrl ?? item.canonicalUrl,
                        maxHeight: prefs.youtubeQuality.height
                    )
                    for alt in extras where alt.downloadUserAgent != extracted.downloadUserAgent {
                        candidates.append(alt)
                    }
                }

                let vidTemp = offlineDir.appendingPathComponent("\(baseName).vid.mp4")
                let audTemp = offlineDir.appendingPathComponent("\(baseName).aud.m4a")
                defer {
                    try? FileManager.default.removeItem(at: vidTemp)
                    try? FileManager.default.removeItem(at: audTemp)
                }

                var muxedOk = false
                var muxError: Error?
                var fallbackProgUrl: String? = extracted.fallbackProgressiveUrl
                var fallbackProgUa: String = downloadUa

                for candidate in candidates {
                    if fallbackProgUrl == nil, let fp = candidate.fallbackProgressiveUrl, !fp.isEmpty {
                        fallbackProgUrl = fp
                        fallbackProgUa = candidate.downloadUserAgent ?? downloadUa
                    }
                    guard let cMedia = candidate.mediaUrl, !cMedia.isEmpty else { continue }
                    let cUa = candidate.downloadUserAgent ?? downloadUa
                    let cRef = candidate.downloadReferer ?? defaultReferer

                    do {
                        try? FileManager.default.removeItem(at: vidTemp)
                        try? FileManager.default.removeItem(at: audTemp)

                        if let cAudio = candidate.audioUrl, !cAudio.isEmpty {
                            _ = try await downloadToFile(
                                urlString: cMedia,
                                destURL: vidTemp,
                                userAgent: cUa,
                                referer: cRef,
                                cookie: prefs.instagramCookie,
                                progressStart: 5,
                                progressEnd: 65
                            ) { pct in await onProgress(pct, nil) }

                            _ = try await downloadToFile(
                                urlString: cAudio,
                                destURL: audTemp,
                                userAgent: cUa,
                                referer: cRef,
                                cookie: prefs.instagramCookie,
                                progressStart: 65,
                                progressEnd: 90
                            ) { pct in await onProgress(pct, nil) }

                            await onProgress(93, nil)
                            try await AVFoundationMp4Muxer.mux(videoURL: vidTemp, audioURL: audTemp, outputURL: targetURL)
                            if fileSize(at: targetURL) > 0 {
                                muxedOk = true
                                break
                            }
                        } else {
                            // Progressive candidate from another client
                            let tempProg = offlineDir.appendingPathComponent("\(baseName).prog.part")
                            defer { try? FileManager.default.removeItem(at: tempProg) }
                            _ = try await downloadToFile(
                                urlString: cMedia,
                                destURL: tempProg,
                                userAgent: cUa,
                                referer: cRef,
                                cookie: prefs.instagramCookie,
                                progressStart: 10,
                                progressEnd: 95
                            ) { pct in await onProgress(pct, nil) }
                            try moveIntoPlace(from: tempProg, to: targetURL)
                            if fileSize(at: targetURL) > 0 {
                                muxedOk = true
                                break
                            }
                        }
                    } catch {
                        muxError = error
                        muxedOk = false
                    }
                }

                if muxedOk {
                    actualIsVideo = true
                } else if let fallbackProg = fallbackProgUrl, !fallbackProg.isEmpty {
                    let tempProg = offlineDir.appendingPathComponent("\(baseName).prog.part")
                    defer { try? FileManager.default.removeItem(at: tempProg) }
                    _ = try await downloadToFile(
                        urlString: fallbackProg,
                        destURL: tempProg,
                        userAgent: fallbackProgUa,
                        referer: defaultReferer,
                        cookie: prefs.instagramCookie,
                        progressStart: 15,
                        progressEnd: 95
                    ) { pct in await onProgress(pct, nil) }
                    try moveIntoPlace(from: tempProg, to: targetURL)
                    actualIsVideo = true
                } else {
                    let detail = muxError?.localizedDescription ?? "علت نامشخص"
                    throw Mp4MuxerError.exportFailed("خطا در ترکیب صدا و تصویر ویدیو (\(detail))")
                }
            } else {
                let tempURL = offlineDir.appendingPathComponent("\(baseName).\(initialExt).part")
                defer { try? FileManager.default.removeItem(at: tempURL) }
                let contentType = try await downloadToFile(
                    urlString: mediaUrl,
                    destURL: tempURL,
                    userAgent: downloadUa,
                    referer: defaultReferer,
                    cookie: prefs.instagramCookie,
                    progressStart: 5,
                    progressEnd: 95
                ) { pct in await onProgress(pct, nil) }
                if contentType.hasPrefix("video/") { actualIsVideo = true }
                else if contentType.hasPrefix("image/") { actualIsVideo = false }
                try moveIntoPlace(from: tempURL, to: targetURL)
            }

            let finalName = "\(baseName).\(actualIsVideo ? "mp4" : "jpg")"
            let finalURL = offlineDir.appendingPathComponent(finalName)
            if finalURL.path != targetURL.path {
                try moveIntoPlace(from: targetURL, to: finalURL)
            }

            let relMediaPath = "offline_media/\(finalName)"
            let finalBytes = fileSize(at: finalURL)

            if localThumbRel == nil {
                if actualIsVideo {
                    localThumbRel = await saveExtractedVideoThumb(from: finalURL, itemId: item.id)
                } else {
                    localThumbRel = relMediaPath
                }
            }

            let finalSlides: [MediaSlide]
            if !workingSlides.isEmpty {
                workingSlides[0] = MediaSlide(
                    index: 0,
                    remoteUrl: workingSlides[0].remoteUrl,
                    thumbnailUrl: workingSlides[0].thumbnailUrl ?? bestThumbRemote,
                    isVideo: actualIsVideo,
                    localRelPath: relMediaPath,
                    fileSizeBytes: finalBytes
                )
                finalSlides = workingSlides
            } else {
                finalSlides = [
                    MediaSlide(
                        index: 0,
                        remoteUrl: mediaUrl,
                        thumbnailUrl: bestThumbRemote,
                        isVideo: actualIsVideo,
                        localRelPath: relMediaPath,
                        fileSizeBytes: finalBytes
                    )
                ]
            }

            return MediaDownloadOutcome(
                title: resolvedTitle,
                caption: resolvedCaption,
                authorUsername: resolvedAuthor,
                remoteThumbnailUrl: bestThumbRemote,
                remoteMediaUrl: resolvedRemoteMedia,
                localThumbnailRelPath: localThumbRel,
                localMediaRelPath: relMediaPath,
                isVideo: actualIsVideo,
                fileSizeBytes: finalBytes,
                slides: finalSlides,
                status: .completed,
                errorMessage: nil,
                resolvedCanonicalUrl: extracted.resolvedCanonicalUrl,
                resolvedShortcode: extracted.resolvedShortcode
            )
        } catch {
            return MediaDownloadOutcome(
                title: resolvedTitle,
                caption: resolvedCaption,
                authorUsername: resolvedAuthor,
                remoteThumbnailUrl: bestThumbRemote,
                remoteMediaUrl: resolvedRemoteMedia,
                localThumbnailRelPath: localThumbRel,
                localMediaRelPath: item.localMediaRelPath,
                isVideo: extracted.isVideo,
                fileSizeBytes: item.fileSizeBytes,
                slides: workingSlides,
                status: .failed,
                errorMessage: error.localizedDescription,
                resolvedCanonicalUrl: extracted.resolvedCanonicalUrl,
                resolvedShortcode: extracted.resolvedShortcode
            )
        }
    }

    private func mergeSlides(existing: [MediaSlide], extracted: ExtractedMedia) -> [MediaSlide] {
        let freshList: [ExtractedSlide]
        if !extracted.slides.isEmpty {
            freshList = extracted.slides
        } else if let m = extracted.mediaUrl, !m.isEmpty {
            freshList = [ExtractedSlide(mediaUrl: m, thumbnailUrl: extracted.thumbnailUrl, isVideo: extracted.isVideo)]
        } else {
            return existing
        }

        return freshList.enumerated().map { idx, fresh in
            let prev = idx < existing.count ? existing[idx] : nil
            let keepRel = (prev?.isDownloaded == true) ? prev?.localRelPath : nil
            let keepSize = (keepRel != nil) ? (prev?.resolvedLocalURL.map { fileSize(at: $0) } ?? prev?.fileSizeBytes ?? 0) : 0
            return MediaSlide(
                index: idx,
                remoteUrl: fresh.mediaUrl,
                thumbnailUrl: fresh.thumbnailUrl ?? prev?.thumbnailUrl,
                isVideo: fresh.isVideo,
                localRelPath: keepRel,
                fileSizeBytes: keepSize
            )
        }
    }

    private func downloadToFile(
        urlString: String,
        destURL: URL,
        userAgent: String,
        referer: String,
        cookie: String,
        progressStart: Int,
        progressEnd: Int,
        onProgress: @escaping @Sendable (Int) async -> Void
    ) async throws -> String {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "KhsDownload", code: -1, userInfo: [NSLocalizedDescriptionKey: "لینک دانلود معتبر نیست"])
        }

        // YouTube googlevideo.com adaptive HD/FHD streams require bounded Range chunks (`bytes=start-end`)
        // or they return HTTP 403 Forbidden on full-file GET requests.
        if urlString.lowercased().contains("googlevideo.com") {
            let contentType = try await ChunkedRangeDownloader.download(
                url: url,
                destinationURL: destURL,
                userAgent: userAgent,
                progressStart: progressStart,
                progressEnd: progressEnd,
                onProgress: onProgress
            )
            await onProgress(progressEnd)
            return contentType
        }

        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        if !cookie.isEmpty && urlString.contains("instagram.com") {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let contentType = try await NativeFileDownloader.download(
            request: req,
            destinationURL: destURL,
            progressStart: progressStart,
            progressEnd: progressEnd,
            onProgress: onProgress
        )
        await onProgress(progressEnd)
        return contentType
    }

    private func downloadSmallThumbnail(
        url rawUrl: String,
        itemId: String,
        cookie: String,
        referer: String
    ) async -> String? {
        guard let url = URL(string: rawUrl) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(InstagramMediaExtractor.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        if !cookie.isEmpty && rawUrl.contains("instagram.com") {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else {
                return nil
            }
            let safeId = String(itemId.filter { $0.isLetter || $0.isNumber }.prefix(16))
            let name = "thumb_\(safeId).jpg"
            let dest = AppGroupContainer.thumbnailsDirectory().appendingPathComponent(name)
            try data.write(to: dest, options: .atomic)
            return "thumbnails/\(name)"
        } catch {
            return nil
        }
    }

    private func saveExtractedVideoThumb(from videoURL: URL, itemId: String) async -> String? {
        guard let data = await AVFoundationMp4Muxer.extractVideoThumbnailData(from: videoURL) else { return nil }
        let safeId = String(itemId.filter { $0.isLetter || $0.isNumber }.prefix(16))
        let name = "thumb_\(safeId).jpg"
        let dest = AppGroupContainer.thumbnailsDirectory().appendingPathComponent(name)
        do {
            try data.write(to: dest, options: .atomic)
            return "thumbnails/\(name)"
        } catch {
            return nil
        }
    }

    private func moveIntoPlace(from src: URL, to dst: URL) throws {
        if FileManager.default.fileExists(atPath: dst.path) {
            try FileManager.default.removeItem(at: dst)
        }
        try FileManager.default.moveItem(at: src, to: dst)
    }

    private func fileSize(at url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
    }
}

/// High-speed native `URLSessionDownloadTask` wrapper with throttled progress reporting and HTTP/Content-Type validation.
private final class NativeFileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let progressStart: Int
    private let progressEnd: Int
    private let onProgress: @Sendable (Int) async -> Void
    private var continuation: CheckedContinuation<String, Error>?
    private var lastReportedProgress: Int
    private let lock = NSLock()
    private var finished = false

    private init(
        destinationURL: URL,
        progressStart: Int,
        progressEnd: Int,
        onProgress: @escaping @Sendable (Int) async -> Void
    ) {
        self.destinationURL = destinationURL
        self.progressStart = progressStart
        self.progressEnd = progressEnd
        self.lastReportedProgress = progressStart
        self.onProgress = onProgress
    }

    static func download(
        request: URLRequest,
        destinationURL: URL,
        progressStart: Int,
        progressEnd: Int,
        onProgress: @escaping @Sendable (Int) async -> Void
    ) async throws -> String {
        let delegate = NativeFileDownloader(
            destinationURL: destinationURL,
            progressStart: progressStart,
            progressEnd: progressEnd,
            onProgress: onProgress
        )
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.httpShouldSetCookies = false
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                delegate.continuation = cont
                let task = session.downloadTask(with: request)
                task.resume()
            }
        } onCancel: {
            session.invalidateAndCancel()
        }
    }

    private func complete(with result: Result<String, Error>, session: URLSession) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let cont = continuation
        continuation = nil
        lock.unlock()

        session.finishTasksAndInvalidate()
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let span = max(1, progressEnd - progressStart)
        let pct: Int
        if totalBytesExpectedToWrite > 0 {
            pct = min(progressEnd, max(progressStart, progressStart + Int((totalBytesWritten * Int64(span)) / totalBytesExpectedToWrite)))
        } else {
            pct = min(progressEnd - 2, max(progressStart, progressStart + Int(totalBytesWritten / (256 * 1024))))
        }

        lock.lock()
        let shouldReport = (pct - lastReportedProgress) >= 3
        if shouldReport { lastReportedProgress = pct }
        lock.unlock()

        if shouldReport {
            let cb = onProgress
            Task { await cb(pct) }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let http = downloadTask.response as? HTTPURLResponse else {
            complete(with: .failure(NSError(domain: "KhsDownload", code: -1, userInfo: [NSLocalizedDescriptionKey: "پاسخ سرور نامعتبر بود"])), session: session)
            return
        }
        guard (200...299).contains(http.statusCode) else {
            complete(with: .failure(NSError(domain: "KhsDownload", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "خطای سرور هنگام دانلود (کد \(http.statusCode))"])), session: session)
            return
        }
        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if contentType.contains("text/html") {
            complete(with: .failure(NSError(domain: "KhsDownload", code: -2, userInfo: [NSLocalizedDescriptionKey: "سرور به جای فایل رسانه صفحه وب برگرداند"])), session: session)
            return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? 0
        guard size > 0 else {
            complete(with: .failure(NSError(domain: "KhsDownload", code: -3, userInfo: [NSLocalizedDescriptionKey: "فایل دانلود شده خالی است"])), session: session)
            return
        }

        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: location, to: destinationURL)
            complete(with: .success(contentType), session: session)
        } catch {
            complete(with: .failure(error), session: session)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            complete(with: .failure(error), session: session)
        }
    }
}

/// Downloads YouTube `googlevideo.com` adaptive & progressive streams using YouTube's native
/// `&range=start-end&rn=N&rbuf=0` query chunks (2 MB per chunk, matching ExoPlayer/YouTube mobile),
/// avoiding HTTP 403 on multi-chunk long videos, with automatic HTTP `Range:` header fallback per chunk.
private enum ChunkedRangeDownloader {
    private static let chunkSize: Int64 = 2 * 1024 * 1024 // 2 MB chunks

    static func download(
        url: URL,
        destinationURL: URL,
        userAgent: String,
        progressStart: Int,
        progressEnd: Int,
        onProgress: @escaping @Sendable (Int) async -> Void
    ) async throws -> String {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        cfg.httpShouldSetCookies = false
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }
        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        var offset: Int64 = 0
        var totalSize: Int64 = parseClenFromQuery(url: url) ?? -1
        var detectedContentType = "video/mp4"
        var lastReported = progressStart
        let span = max(1, progressEnd - progressStart)
        var requestNumber = 1
        let baseUrlString = url.absoluteString

        while true {
            try Task.checkCancellation()

            let endByte: Int64
            if totalSize > 0 {
                if offset >= totalSize { break }
                endByte = min(offset + chunkSize - 1, totalSize - 1)
            } else {
                endByte = offset + chunkSize - 1
            }
            let expectedLen = endByte - offset + 1

            let (data, http) = try await fetchChunkWithFallback(
                session: session,
                baseUrl: url,
                baseUrlString: baseUrlString,
                userAgent: userAgent,
                offset: offset,
                endByte: endByte,
                requestNumber: requestNumber
            )

            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if !ct.isEmpty { detectedContentType = ct }
            if ct.contains("text/html") {
                throw NSError(domain: "KhsDownload", code: -2, userInfo: [NSLocalizedDescriptionKey: "سرور یوتیوب به جای ویدیو صفحه وب برگرداند"])
            }

            if let cr = http.value(forHTTPHeaderField: "Content-Range"),
               let slashIdx = cr.lastIndex(of: "/"),
               let parsedTotal = Int64(cr[cr.index(after: slashIdx)...].trimmingCharacters(in: .whitespaces)),
               parsedTotal > 0 {
                totalSize = parsedTotal
            }

            if data.isEmpty { break }
            try handle.write(contentsOf: data)
            offset += Int64(data.count)
            requestNumber += 1

            let pct: Int
            if totalSize > 0 {
                pct = min(progressEnd, max(progressStart, progressStart + Int((offset * Int64(span)) / totalSize)))
            } else {
                pct = min(progressEnd - 2, max(progressStart, progressStart + Int(offset / (512 * 1024))))
            }
            if pct - lastReported >= 3 {
                lastReported = pct
                await onProgress(pct)
            }

            if totalSize > 0 && offset >= totalSize {
                break
            }
            if totalSize <= 0 && Int64(data.count) < expectedLen {
                break
            }
        }

        if offset <= 0 {
            try? FileManager.default.removeItem(at: destinationURL)
            throw NSError(domain: "KhsDownload", code: -3, userInfo: [NSLocalizedDescriptionKey: "فایل دانلود شده از یوتیوب خالی است"])
        }
        return detectedContentType
    }

    private static func fetchChunkWithFallback(
        session: URLSession,
        baseUrl: URL,
        baseUrlString: String,
        userAgent: String,
        offset: Int64,
        endByte: Int64,
        requestNumber: Int
    ) async throws -> (Data, HTTPURLResponse) {
        // Primary: YouTube native `&range=start-end&rn=N&rbuf=0` query parameter (works on all chunks of long videos!)
        let sep = baseUrlString.contains("?") ? "&" : "?"
        let queryRangeUrl = URL(string: "\(baseUrlString)\(sep)range=\(offset)-\(endByte)&rn=\(requestNumber)&rbuf=0") ?? baseUrl

        var primaryReq = URLRequest(url: queryRangeUrl)
        primaryReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        primaryReq.setValue("*/*", forHTTPHeaderField: "Accept")

        if let (data, resp) = try? await session.data(for: primaryReq),
           let http = resp as? HTTPURLResponse,
           (http.statusCode == 200 || http.statusCode == 206),
           !data.isEmpty {
            return (data, http)
        }

        // Fallback: HTTP `Range: bytes=start-end` header
        var fallbackReq = URLRequest(url: baseUrl)
        fallbackReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        fallbackReq.setValue("*/*", forHTTPHeaderField: "Accept")
        fallbackReq.setValue("bytes=\(offset)-\(endByte)", forHTTPHeaderField: "Range")

        let (data, resp) = try await session.data(for: fallbackReq)
        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "KhsDownload", code: -1, userInfo: [NSLocalizedDescriptionKey: "پاسخ سرور یوتیوب نامعتبر بود"])
        }
        guard http.statusCode == 206 || http.statusCode == 200 else {
            throw NSError(domain: "KhsDownload", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "خطای سرور یوتیوب هنگام دانلود (کد \(http.statusCode))"])
        }
        return (data, http)
    }

    private static func parseClenFromQuery(url: URL) -> Int64? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let clenStr = comps.queryItems?.first(where: { $0.name == "clen" })?.value,
              let val = Int64(clenStr), val > 0 else {
            return nil
        }
        return val
    }
}
