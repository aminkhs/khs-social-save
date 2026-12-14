import XCTest
import AVFoundation
@testable import KhsSocialSaveCore

final class KhsSocialSaveCoreTests: XCTestCase {

    func testParsesInstagramReelFromSharedTextWithQueryParams() {
        let shared = "https://www.instagram.com/reel/DghJ9QfMuTH/?utm_source=ig_web_copy_link&evlk=NTc4MTIwNjQ2YQ=="
        let parsed = SocialUrlParser.parse(shared)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.canonicalUrl, "https://www.instagram.com/reel/DghJ9QfMuTH/")
        XCTAssertEqual(parsed?.shortcode, "DghJ9QfMuTH")
        XCTAssertEqual(parsed?.postType, .reel)
        XCTAssertEqual(parsed?.isInstagram, true)
    }

    func testConvertsShortcodeToNumericInstagramMediaPk() {
        XCTAssertEqual(InstagramMediaExtractor.shortcodeToMediaId("DghJ9QfMuTH"), "4044557732365395143")
    }

    func testParsesInstagramPostWithUsernamePrefix() {
        let parsed = SocialUrlParser.parse("https://instagram.com/khs_design/p/AbC_987-xyz/?utm_source=ig_web_copy_link")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.canonicalUrl, "https://www.instagram.com/p/AbC_987-xyz/")
        XCTAssertEqual(parsed?.shortcode, "AbC_987-xyz")
        XCTAssertEqual(parsed?.postType, .post)
    }

    func testParsesInstagramShareShortLink() {
        let parsed = SocialUrlParser.parse("https://www.instagram.com/share/reel/BA123xyz/")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.canonicalUrl, "https://www.instagram.com/share/reel/BA123xyz/")
        XCTAssertNil(parsed?.shortcode)
        XCTAssertEqual(parsed?.postType, .reel)
    }

    func testParsesDirectVideoUrl() {
        let parsed = SocialUrlParser.parse("https://cdn.example.com/videos/demo.mp4?token=123")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.isDirectMedia, true)
        XCTAssertEqual(parsed?.isInstagram, false)
        XCTAssertTrue(SocialUrlParser.isDirectVideoUrl(parsed!.canonicalUrl))
    }

    func testReturnsNilOnNonUrlText() {
        XCTAssertNil(SocialUrlParser.parse("فقط یک متن بدون لینک"))
    }

    func testParsesPolarisLoggedOutGraphQlVideoResponse() {
        let sampleJson = """
        for (;;);{"data":{"xig_polaris_media":{"pk":"4044557732365395143","code":"DghJ9QfMuTH","if_not_gated_logged_out":{
          "user":{"username":"arabica.uae"},
          "caption":{"text":"A celebration of unity, creativity and coffee."},
          "image_versions2":{"candidates":[{"url":"https://scontent.cdninstagram.com/thumb.jpg","width":1080,"height":1920}]},
          "video_versions":[
            {"type":102,"width":720,"height":1280,"url":"https://scontent.cdninstagram.com/sd.mp4"},
            {"type":101,"width":1080,"height":1920,"url":"https://scontent.cdninstagram.com/hd.mp4"}
          ]
        }}}}
        """
        let extracted = InstagramMediaExtractor.parsePolarisGraphQlJson(sampleJson)
        XCTAssertNotNil(extracted)
        XCTAssertEqual(extracted?.mediaUrl, "https://scontent.cdninstagram.com/hd.mp4")
        XCTAssertEqual(extracted?.thumbnailUrl, "https://scontent.cdninstagram.com/thumb.jpg")
        XCTAssertEqual(extracted?.authorUsername, "arabica.uae")
        XCTAssertEqual(extracted?.caption, "A celebration of unity, creativity and coffee.")
        XCTAssertEqual(extracted?.isVideo, true)
    }

    func testExtractsVideoThumbnailCaptionAndAuthorFromEmbedHtml() {
        let sampleHtml = #"""
        <html>
        <head>
          <meta property="og:image" content="https://cdn.example.com/thumb.jpg?a=1&amp;b=2" />
        </head>
        <body>
          <script>
            window.__data = {
              "username": "aminkhs",
              "video_url": "https:\/\/cdn.example.com\/v\/reel.mp4?a=1\u0026b=2",
              "display_url": "https:\/\/cdn.example.com\/img\/cover.jpg?x=1\u0026y=2",
              "edge_media_to_caption": {"edges": [{"node": {"text": "آموزش طراحی KHS"}}]}
            };
          </script>
        </body>
        </html>
        """#
        let extracted = InstagramMediaExtractor.parseHtmlForMedia(sampleHtml)
        XCTAssertEqual(extracted.mediaUrl, "https://cdn.example.com/v/reel.mp4?a=1&b=2")
        XCTAssertEqual(extracted.thumbnailUrl, "https://cdn.example.com/img/cover.jpg?x=1&y=2")
        XCTAssertEqual(extracted.authorUsername, "aminkhs")
        XCTAssertEqual(extracted.caption, "آموزش طراحی KHS")
        XCTAssertTrue(extracted.isVideo)
    }

    func testParsesYouTubeWatchShortAndYoutuBeLinks() {
        let watch = SocialUrlParser.parse("https://www.youtube.com/watch?v=aqz-KE-bpKQ&t=12s")
        XCTAssertNotNil(watch)
        XCTAssertEqual(watch?.isYouTube, true)
        XCTAssertEqual(watch?.shortcode, "aqz-KE-bpKQ")
        XCTAssertEqual(watch?.canonicalUrl, "https://www.youtube.com/watch?v=aqz-KE-bpKQ")
        XCTAssertEqual(watch?.postType, .youtube)

        let shortShare = SocialUrlParser.parse("Check this out https://youtu.be/jNQXAC9IVRw?si=abc123")
        XCTAssertNotNil(shortShare)
        XCTAssertEqual(shortShare?.isYouTube, true)
        XCTAssertEqual(shortShare?.shortcode, "jNQXAC9IVRw")
        XCTAssertEqual(shortShare?.postType, .youtube)

        let ytShorts = SocialUrlParser.parse("https://www.youtube.com/shorts/dQw4w9WgXcQ?feature=share")
        XCTAssertNotNil(ytShorts)
        XCTAssertEqual(ytShorts?.isYouTube, true)
        XCTAssertEqual(ytShorts?.shortcode, "dQw4w9WgXcQ")
        XCTAssertEqual(ytShorts?.postType, .youtubeShort)
    }

    func testParsesYouTubeInnerTubePlayerJsonWith360p720p1080pSelection() {
        let json = """
        {
          "playabilityStatus": {"status": "OK"},
          "videoDetails": {
            "title": "Big Buck Bunny",
            "author": "Blender",
            "shortDescription": "Official short film",
            "thumbnail": {"thumbnails": [{"url": "https://i.ytimg.com/vi/aqz-KE-bpKQ/hqdefault.jpg", "width": 480}]}
          },
          "streamingData": {
            "formats": [
              {"itag": 18, "height": 360, "mimeType": "video/mp4; codecs=\\"avc1.42001E, mp4a.40.2\\"", "url": "https://rr1.googlevideo.com/prog360.mp4"}
            ],
            "adaptiveFormats": [
              {"itag": 136, "height": 720, "bitrate": 2000000, "mimeType": "video/mp4; codecs=\\"avc1.64001f\\"", "url": "https://rr1.googlevideo.com/hd720.mp4"},
              {"itag": 137, "height": 1080, "bitrate": 4500000, "mimeType": "video/mp4; codecs=\\"avc1.640028\\"", "url": "https://rr1.googlevideo.com/fhd1080.mp4"},
              {"itag": 140, "bitrate": 128000, "mimeType": "audio/mp4; codecs=\\"mp4a.40.2\\"", "url": "https://rr1.googlevideo.com/audio140.m4a"}
            ]
          }
        }
        """

        let extracted720 = YouTubeMediaExtractor.parsePlayerResponse(json, videoId: "aqz-KE-bpKQ", clientUserAgent: "test-ua", maxHeight: 720)
        XCTAssertNotNil(extracted720)
        XCTAssertEqual(extracted720?.title, "Big Buck Bunny")
        XCTAssertEqual(extracted720?.authorUsername, "Blender")
        XCTAssertEqual(extracted720?.mediaUrl, "https://rr1.googlevideo.com/hd720.mp4")
        XCTAssertEqual(extracted720?.audioUrl, "https://rr1.googlevideo.com/audio140.m4a")
        XCTAssertEqual(extracted720?.fallbackProgressiveUrl, "https://rr1.googlevideo.com/prog360.mp4")
        XCTAssertEqual(extracted720?.videoQualityLabel, "720p")

        let extracted1080 = YouTubeMediaExtractor.parsePlayerResponse(json, videoId: "aqz-KE-bpKQ", clientUserAgent: "test-ua", maxHeight: 1080)
        XCTAssertEqual(extracted1080?.mediaUrl, "https://rr1.googlevideo.com/fhd1080.mp4")
        XCTAssertEqual(extracted1080?.audioUrl, "https://rr1.googlevideo.com/audio140.m4a")
        XCTAssertEqual(extracted1080?.videoQualityLabel, "1080p")

        let extracted360 = YouTubeMediaExtractor.parsePlayerResponse(json, videoId: "aqz-KE-bpKQ", clientUserAgent: "test-ua", maxHeight: 360)
        XCTAssertEqual(extracted360?.mediaUrl, "https://rr1.googlevideo.com/prog360.mp4")
        XCTAssertNil(extracted360?.audioUrl)
        XCTAssertEqual(extracted360?.videoQualityLabel, "360p")
    }

    func testParsesCloudSyncResponseAndNormalizesServerUrl() {
        XCTAssertEqual(SyncApiClient.normalizeBaseUrl("save.aminkhs.com/"), "https://save.aminkhs.com")
        XCTAssertEqual(SyncApiClient.normalizeBaseUrl("https://save.aminkhs.com/"), "https://save.aminkhs.com")

        let syncJson = """
        {
          "ok": true,
          "serverTime": 1765123456789,
          "collections": [
            {"syncId": "c1", "name": "کافه", "colorKey": "butter", "isDefault": false, "createdAt": 1000, "updatedAt": 2000, "deletedAt": null}
          ],
          "items": [
            {"syncId": "i1", "collectionSyncId": "c1", "originalUrl": "https://www.instagram.com/reel/DghJ9QfMuTH/", "canonicalUrl": "https://www.instagram.com/reel/DghJ9QfMuTH/", "shortcode": "DghJ9QfMuTH", "postType": "REEL", "title": "Arabica", "caption": "", "authorUsername": "arabica.uae", "remoteThumbnailUrl": null, "isVideo": true, "savedAt": 1500, "updatedAt": 2500, "deletedAt": null, "pinnedAt": 2600}
          ]
        }
        """
        let parsed = SyncApiClient.parseSyncResponse(syncJson, httpCode: 200)
        XCTAssertTrue(parsed.ok)
        XCTAssertEqual(parsed.serverTime, 1765123456789)
        XCTAssertEqual(parsed.collections.count, 1)
        XCTAssertEqual(parsed.collections[0].name, "کافه")
        XCTAssertEqual(parsed.items.count, 1)
        XCTAssertEqual(parsed.items[0].collectionSyncId, "c1")
        XCTAssertEqual(parsed.items[0].authorUsername, "arabica.uae")
        XCTAssertEqual(parsed.items[0].pinnedAt, 2600)

        let unauth = SyncApiClient.parseSyncResponse(#"{"ok":false,"error":"expired"}"#, httpCode: 401)
        XCTAssertFalse(unauth.ok)
        XCTAssertTrue(unauth.unauthorized)
    }

    func testParsesMuseInstagramHtmlExportWithSmartDeduplication() {
        let sampleHtml = """
        <!doctype html>
        <html><body><script>
        var COLLECTIONS = [
          {"id":"ALL_MEDIA_AUTO_COLLECTION","name":"همه سیوها","privacy":"auto","items":[
            {"u":"page_a","url":"https://www.instagram.com/reel/Df_1_H9xW5U/","t":"reel","date":"2026-11-21","cap":"پست اول در ایده"},
            {"u":"page_b","url":"https://www.instagram.com/p/DfntPDgTKS3/","t":"post","date":"2026-11-11","cap":"پست عمومی بدون کالکشن"}
          ]},
          {"id":"123","name":"Idea","privacy":"private","items":[
            {"u":"page_a","url":"https://www.instagram.com/reel/Df_1_H9xW5U/","t":"reel","date":"2026-11-21","cap":"پست اول در ایده"}
          ]},
          {"id":"456","name":"ورزش","privacy":"private","items":[]}
        ];
        </script></body></html>
        """

        let result = SocialExportImporter.parseExport(sampleHtml)
        XCTAssertEqual(result.collections.count, 3)
        XCTAssertEqual(result.totalItems, 2)

        let idea = result.collections.first { $0.name == "Idea" }
        XCTAssertEqual(idea?.items.count, 1)
        XCTAssertEqual(idea?.items[0].authorUsername, "page_a")
        XCTAssertEqual(idea?.items[0].postType, .reel)

        let defaultBucket = result.collections.first { $0.isDefaultBucket }
        XCTAssertEqual(defaultBucket?.items.count, 1)
        XCTAssertEqual(defaultBucket?.items[0].canonicalUrl, "https://www.instagram.com/p/DfntPDgTKS3/")
        XCTAssertEqual(defaultBucket?.items[0].postType, .post)
    }

    func testParsesAndExtractsXTwitterVideoFromSyndicationAndFxTwitter() {
        let parsed = SocialUrlParser.parse("https://x.com/PedramBD/status/2130686121742852593?a=lil2iuZDhF3d9Sbfo9Y&s=20")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.isTwitter, true)
        XCTAssertEqual(parsed?.shortcode, "2130686121742852593")
        XCTAssertEqual(parsed?.canonicalUrl, "https://x.com/PedramBD/status/2130686121742852593")
        XCTAssertEqual(parsed?.postType, .xPost)

        let syndicationJson = """
        {
          "text": "یه لحظه پشتم رو چک کردم #GTA6 https://t.co/abc123",
          "user": {"screen_name": "PedramBD"},
          "mediaDetails": [{
            "type": "video",
            "media_url_https": "https://pbs.twimg.com/thumb.jpg",
            "video_info": {
              "variants": [
                {"content_type": "application/x-mpegURL", "url": "https://video.twimg.com/pl.m3u8"},
                {"bitrate": 832000, "content_type": "video/mp4", "url": "https://video.twimg.com/sd.mp4"},
                {"bitrate": 2176000, "content_type": "video/mp4", "url": "https://video.twimg.com/hd.mp4"}
              ]
            }
          }]
        }
        """
        let extracted = XMediaExtractor.parseSyndicationJson(syndicationJson)
        XCTAssertNotNil(extracted)
        XCTAssertEqual(extracted?.mediaUrl, "https://video.twimg.com/hd.mp4")
        XCTAssertEqual(extracted?.thumbnailUrl, "https://pbs.twimg.com/thumb.jpg")
        XCTAssertEqual(extracted?.authorUsername, "PedramBD")
        XCTAssertEqual(extracted?.caption, "یه لحظه پشتم رو چک کردم #GTA6")
        XCTAssertEqual(extracted?.isVideo, true)

        let fxJson = """
        {
          "tweet": {
            "text": "تست ویدیو توییتر",
            "author": {"screen_name": "PedramBD"},
            "media": {
              "videos": [{
                "url": "https://video.twimg.com/fx_hd.mp4",
                "thumbnail_url": "https://pbs.twimg.com/fx_thumb.jpg"
              }]
            }
          }
        }
        """
        let fxExtracted = XMediaExtractor.parseFxTwitterJson(fxJson)
        XCTAssertEqual(fxExtracted?.mediaUrl, "https://video.twimg.com/fx_hd.mp4")
        XCTAssertEqual(fxExtracted?.authorUsername, "PedramBD")
        XCTAssertEqual(fxExtracted?.isVideo, true)
    }

    func testExtractsAllSlidesFromInstagramCarouselAndXMultiPhotoTweet() {
        let igCarouselJson = """
        {"data":{"xig_polaris_media":{"if_not_gated_logged_out":{
          "user":{"username":"khs.design"},
          "caption":{"text":"۱۰ اسلاید طراحی"},
          "carousel_media":[
            {"image_versions2":{"candidates":[{"url":"https://scontent.cdninstagram.com/s1.jpg","width":1080,"height":1350}]}},
            {"image_versions2":{"candidates":[{"url":"https://scontent.cdninstagram.com/s2.jpg","width":1080,"height":1350}]}},
            {"image_versions2":{"candidates":[{"url":"https://scontent.cdninstagram.com/s3.jpg","width":1080,"height":1350}]},
             "video_versions":[{"type":101,"width":1080,"height":1350,"url":"https://scontent.cdninstagram.com/s3.mp4"}]}
          ]
        }}}}
        """
        let igRes = InstagramMediaExtractor.parsePolarisGraphQlJson(igCarouselJson)
        XCTAssertNotNil(igRes)
        XCTAssertEqual(igRes?.slides.count, 3)
        XCTAssertEqual(igRes?.slides[0].isVideo, false)
        XCTAssertEqual(igRes?.slides[0].mediaUrl, "https://scontent.cdninstagram.com/s1.jpg")
        XCTAssertEqual(igRes?.slides[1].mediaUrl, "https://scontent.cdninstagram.com/s2.jpg")
        XCTAssertEqual(igRes?.slides[2].isVideo, true)
        XCTAssertEqual(igRes?.slides[2].mediaUrl, "https://scontent.cdninstagram.com/s3.mp4")

        let xPhotosJson = """
        {
          "text": "چند عکس از توییتر",
          "user": {"screen_name": "aminkhs"},
          "mediaDetails": [
            {"type": "photo", "media_url_https": "https://pbs.twimg.com/media/p1.jpg"},
            {"type": "photo", "media_url_https": "https://pbs.twimg.com/media/p2.jpg"},
            {"type": "photo", "media_url_https": "https://pbs.twimg.com/media/p3.jpg"}
          ]
        }
        """
        let xRes = XMediaExtractor.parseSyndicationJson(xPhotosJson)
        XCTAssertNotNil(xRes)
        XCTAssertEqual(xRes?.slides.count, 3)
        XCTAssertEqual(xRes?.isVideo, false)
        XCTAssertTrue(xRes!.slides[0].mediaUrl.contains("name=large"))
        XCTAssertTrue(xRes!.slides[2].mediaUrl.contains("name=large"))
    }

    @MainActor
    func testRepositoryEnforcesMaxThreePinsAndExportsJsonBackup() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("khs_test_\(UUID().uuidString)")
        AppGroupContainer.testOverrideDirectory = tempDir
        defer {
            AppGroupContainer.testOverrideDirectory = nil
            try? FileManager.default.removeItem(at: tempDir)
        }

        let repo = KhsRepository()
        await repo.reloadFromDisk(pickUpPendingDownloads: false)
        let col = await repo.createCollection(name: "ایده‌ها", colorKey: "butter")
        XCTAssertNotNil(col)

        let i1 = try await repo.saveSharedLink(rawUrlOrText: "https://www.instagram.com/reel/DghJ9QfMuTH/", collectionId: col?.id, customTitle: "یک", downloadOffline: false, runExtractionInProcess: false)
        let i2 = try await repo.saveSharedLink(rawUrlOrText: "https://youtu.be/aqz-KE-bpKQ", collectionId: col?.id, customTitle: "دو", downloadOffline: false, runExtractionInProcess: false)
        let i3 = try await repo.saveSharedLink(rawUrlOrText: "https://x.com/aminkhs/status/1234567890123456", collectionId: col?.id, customTitle: "سه", downloadOffline: false, runExtractionInProcess: false)
        let i4 = try await repo.saveSharedLink(rawUrlOrText: "https://www.instagram.com/p/AbC_987-xyz/", collectionId: col?.id, customTitle: "چهار", downloadOffline: false, runExtractionInProcess: false)

        let p1 = await repo.togglePinItem(i1)
        let p2 = await repo.togglePinItem(i2)
        let p3 = await repo.togglePinItem(i3)
        let p4 = await repo.togglePinItem(i4)

        XCTAssertTrue(p1.0)
        XCTAssertTrue(p2.0)
        XCTAssertTrue(p3.0)
        XCTAssertFalse(p4.0)
        XCTAssertEqual(repo.pinnedItems.count, 3)

        let backup = repo.exportBackupJson()
        XCTAssertTrue(SocialExportImporter.isNativeKhsBackup(backup))
        XCTAssertTrue(backup.contains("DghJ9QfMuTH"))
        XCTAssertTrue(backup.contains("aqz-KE-bpKQ"))
    }

    func testValidatesVerifiedInstagramMediaCdnHosts() {
        XCTAssertTrue(InstagramMediaExtractor.isVerifiedInstagramMediaCdn("https://instagram.fjkr1-1.fna.fbcdn.net/o1/v/t2/f2/m86/abc.mp4"))
        XCTAssertTrue(InstagramMediaExtractor.isVerifiedInstagramMediaCdn("https://scontent.cdninstagram.com/v/t51.2885-15/pic.jpg"))
        XCTAssertFalse(InstagramMediaExtractor.isVerifiedInstagramMediaCdn("https://www.instagram.com/reel/DghJ9QfMuTH/"))
        XCTAssertFalse(InstagramMediaExtractor.isVerifiedInstagramMediaCdn("https://www.effectivegatecpm.com/ad"))
    }

    func testLiveInstagramReelDownloadWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["KHS_LIVE_TEST"] == "1" else {
            throw XCTSkip("Set KHS_LIVE_TEST=1 to run live network download test")
        }
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("khs_live_\(UUID().uuidString)")
        AppGroupContainer.testOverrideDirectory = tempDir
        defer {
            AppGroupContainer.testOverrideDirectory = nil
            try? FileManager.default.removeItem(at: tempDir)
        }

        let item = SavedItem(
            originalUrl: "https://www.instagram.com/reel/DghJ9QfMuTH/",
            canonicalUrl: "https://www.instagram.com/reel/DghJ9QfMuTH/",
            shortcode: "DghJ9QfMuTH",
            postType: .reel,
            isVideo: true
        )
        let manager = MediaDownloadManager()
        let outcome = await manager.processItem(item, prefs: UserPreferences(), downloadMedia: true) { _, _ in }
        print("LIVE_RESULT status=\(outcome.status) bytes=\(outcome.fileSizeBytes) local=\(outcome.localMediaRelPath ?? "nil") thumb=\(outcome.localThumbnailRelPath ?? "nil") err=\(outcome.errorMessage ?? "none")")
        XCTAssertEqual(outcome.status, .completed)
        XCTAssertGreaterThan(outcome.fileSizeBytes, 50_000)
        XCTAssertNotNil(outcome.localMediaRelPath)
        XCTAssertNotNil(outcome.localThumbnailRelPath)
    }

    func testLiveYouTubeHdMuxWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["KHS_LIVE_TEST"] == "1" else {
            throw XCTSkip("Set KHS_LIVE_TEST=1 to run live YouTube test")
        }
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("khs_yt_live_\(UUID().uuidString)")
        AppGroupContainer.testOverrideDirectory = tempDir
        defer {
            AppGroupContainer.testOverrideDirectory = nil
            try? FileManager.default.removeItem(at: tempDir)
        }

        // Full 3.5-minute 720p HD long YouTube video (~30 MB across 13+ chunks) with adaptive avc1 + mp4a streams
        let item = SavedItem(
            originalUrl: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            canonicalUrl: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            shortcode: "dQw4w9WgXcQ",
            postType: .youtube,
            isVideo: true
        )
        var prefs = UserPreferences()
        prefs.youtubeQuality = .p720
        let manager = MediaDownloadManager()
        let outcome = await manager.processItem(item, prefs: prefs, downloadMedia: true) { _, _ in }
        print("LIVE_YT_RESULT status=\(outcome.status) bytes=\(outcome.fileSizeBytes) local=\(outcome.localMediaRelPath ?? "nil") err=\(outcome.errorMessage ?? "none")")
        XCTAssertEqual(outcome.status, .completed, "Error: \(outcome.errorMessage ?? "nil")")
        XCTAssertGreaterThan(outcome.fileSizeBytes, 5_000_000)

        // Verify the muxed MP4 actually contains BOTH video and audio tracks and accurate duration!
        if let rel = outcome.localMediaRelPath {
            let fileURL = AppGroupContainer.resolveFileURL(relativePath: rel)
            let asset = AVURLAsset(url: fileURL)
            let vTracks = try await asset.loadTracks(withMediaType: .video)
            let aTracks = try await asset.loadTracks(withMediaType: .audio)
            let durationSec = try await asset.load(.duration).seconds
            let vRange = try await vTracks.first?.load(.timeRange)
            let aRange = try await aTracks.first?.load(.timeRange)
            print("LIVE_YT_TRACKS video=\(vTracks.count) audio=\(aTracks.count) duration=\(String(format: "%.1f", durationSec))s vRange=\(vRange?.start.seconds ?? -1)...\(vRange?.duration.seconds ?? -1) aRange=\(aRange?.start.seconds ?? -1)...\(aRange?.duration.seconds ?? -1)")
            XCTAssertGreaterThan(vTracks.count, 0)
            XCTAssertGreaterThan(aTracks.count, 0)
            XCTAssertGreaterThan(durationSec, 180.0)
            XCTAssertLessThan(durationSec, 260.0)
        }
    }
}
