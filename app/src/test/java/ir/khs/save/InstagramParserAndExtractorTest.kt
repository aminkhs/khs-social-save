package ir.khs.save

import ir.khs.save.data.InstagramExportImporter
import ir.khs.save.data.PostType
import ir.khs.save.data.SyncApiClient
import ir.khs.save.media.InstagramMediaExtractor
import ir.khs.save.media.InstagramUrlParser
import ir.khs.save.media.XMediaExtractor
import ir.khs.save.media.YouTubeMediaExtractor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class InstagramParserAndExtractorTest {

    @Test
    fun parsesInstagramReelFromSharedTextWithQueryParams() {
        val shared = "https://www.instagram.com/reel/DghJ9QfMuTH/?utm_source=ig_web_copy_link&evlk=NTc4MTIwNjQ2YQ=="
        val parsed = InstagramUrlParser.parse(shared)
        assertNotNull(parsed)
        assertEquals("https://www.instagram.com/reel/DghJ9QfMuTH/", parsed!!.canonicalUrl)
        assertEquals("DghJ9QfMuTH", parsed.shortcode)
        assertEquals(PostType.REEL, parsed.postType)
        assertTrue(parsed.isInstagram)
    }

    @Test
    fun convertsShortcodeToNumericInstagramMediaPk() {
        assertEquals("4044557732365395143", InstagramMediaExtractor.shortcodeToMediaId("DghJ9QfMuTH"))
    }

    @Test
    fun parsesInstagramPostWithUsernamePrefix() {
        val parsed = InstagramUrlParser.parse("https://instagram.com/khs_design/p/AbC_987-xyz/?utm_source=ig_web_copy_link")
        assertNotNull(parsed)
        assertEquals("https://www.instagram.com/p/AbC_987-xyz/", parsed!!.canonicalUrl)
        assertEquals("AbC_987-xyz", parsed.shortcode)
        assertEquals(PostType.POST, parsed.postType)
    }

    @Test
    fun parsesInstagramShareShortLink() {
        val parsed = InstagramUrlParser.parse("https://www.instagram.com/share/reel/BA123xyz/")
        assertNotNull(parsed)
        assertEquals("https://www.instagram.com/share/reel/BA123xyz/", parsed!!.canonicalUrl)
        assertNull(parsed.shortcode)
        assertEquals(PostType.REEL, parsed.postType)
    }

    @Test
    fun parsesDirectVideoUrl() {
        val parsed = InstagramUrlParser.parse("https://cdn.example.com/videos/demo.mp4?token=123")
        assertNotNull(parsed)
        assertTrue(parsed!!.isDirectMedia)
        assertFalse(parsed.isInstagram)
        assertTrue(InstagramUrlParser.isDirectVideoUrl(parsed.canonicalUrl))
    }

    @Test
    fun returnsNullOnNonUrlText() {
        assertNull(InstagramUrlParser.parse("فقط یک متن بدون لینک"))
    }

    @Test
    fun parsesPolarisLoggedOutGraphQlVideoResponse() {
        val sampleJson = """
            for (;;);{"data":{"xig_polaris_media":{"pk":"4044557732365395143","code":"DghJ9QfMuTH","if_not_gated_logged_out":{
              "user":{"username":"arabica.uae"},
              "caption":{"text":"A celebration of unity, creativity and coffee."},
              "image_versions2":{"candidates":[{"url":"https://scontent.cdninstagram.com/thumb.jpg","width":1080,"height":1920}]},
              "video_versions":[
                {"type":102,"width":720,"height":1280,"url":"https://scontent.cdninstagram.com/sd.mp4"},
                {"type":101,"width":1080,"height":1920,"url":"https://scontent.cdninstagram.com/hd.mp4"}
              ]
            }}}}
        """.trimIndent()

        val extracted = InstagramMediaExtractor.parsePolarisGraphQlJson(sampleJson)
        assertNotNull(extracted)
        assertEquals("https://scontent.cdninstagram.com/hd.mp4", extracted!!.mediaUrl)
        assertEquals("https://scontent.cdninstagram.com/thumb.jpg", extracted.thumbnailUrl)
        assertEquals("arabica.uae", extracted.authorUsername)
        assertEquals("A celebration of unity, creativity and coffee.", extracted.caption)
        assertTrue(extracted.isVideo)
    }

    @Test
    fun extractsVideoThumbnailCaptionAndAuthorFromEmbedHtml() {
        val sampleHtml = """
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
        """.trimIndent()

        val extracted = InstagramMediaExtractor.parseHtmlForMedia(sampleHtml)
        assertEquals("https://cdn.example.com/v/reel.mp4?a=1&b=2", extracted.mediaUrl)
        assertEquals("https://cdn.example.com/img/cover.jpg?x=1&y=2", extracted.thumbnailUrl)
        assertEquals("aminkhs", extracted.authorUsername)
        assertEquals("آموزش طراحی KHS", extracted.caption)
        assertTrue(extracted.isVideo)
    }

    @Test
    fun parsesYouTubeWatchShortAndYoutuBeLinks() {
        val watch = InstagramUrlParser.parse("https://www.youtube.com/watch?v=aqz-KE-bpKQ&t=12s")
        assertNotNull(watch)
        assertTrue(watch!!.isYouTube)
        assertEquals("aqz-KE-bpKQ", watch.shortcode)
        assertEquals("https://www.youtube.com/watch?v=aqz-KE-bpKQ", watch.canonicalUrl)
        assertEquals(PostType.YOUTUBE, watch.postType)

        val shortShare = InstagramUrlParser.parse("Check this out https://youtu.be/jNQXAC9IVRw?si=abc123")
        assertNotNull(shortShare)
        assertTrue(shortShare!!.isYouTube)
        assertEquals("jNQXAC9IVRw", shortShare.shortcode)
        assertEquals(PostType.YOUTUBE, shortShare.postType)

        val ytShorts = InstagramUrlParser.parse("https://www.youtube.com/shorts/dQw4w9WgXcQ?feature=share")
        assertNotNull(ytShorts)
        assertTrue(ytShorts!!.isYouTube)
        assertEquals("dQw4w9WgXcQ", ytShorts.shortcode)
        assertEquals(PostType.YOUTUBE_SHORT, ytShorts.postType)
    }

    @Test
    fun parsesYouTubeInnerTubePlayerJsonWithHdAdaptiveAndProgressiveFallback() {
        val json = """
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
                  {"itag": 18, "height": 360, "mimeType": "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", "url": "https://rr1.googlevideo.com/prog360.mp4"}
                ],
                "adaptiveFormats": [
                  {"itag": 136, "height": 720, "bitrate": 2000000, "mimeType": "video/mp4; codecs=\"avc1.64001f\"", "url": "https://rr1.googlevideo.com/hd720.mp4"},
                  {"itag": 137, "height": 1080, "bitrate": 4500000, "mimeType": "video/mp4; codecs=\"avc1.640028\"", "url": "https://rr1.googlevideo.com/fhd1080.mp4"},
                  {"itag": 140, "bitrate": 128000, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "url": "https://rr1.googlevideo.com/audio140.m4a"}
                ]
              }
            }
        """.trimIndent()

        // Default maxHeight=720 selects 720p HD
        val extracted720 = YouTubeMediaExtractor.parsePlayerResponse(json, "aqz-KE-bpKQ", "test-ua", maxHeight = 720)
        assertNotNull(extracted720)
        assertEquals("Big Buck Bunny", extracted720!!.title)
        assertEquals("Blender", extracted720.authorUsername)
        assertEquals("https://rr1.googlevideo.com/hd720.mp4", extracted720.mediaUrl)
        assertEquals("https://rr1.googlevideo.com/audio140.m4a", extracted720.audioUrl)
        assertEquals("https://rr1.googlevideo.com/prog360.mp4", extracted720.fallbackProgressiveUrl)
        assertEquals("720p", extracted720.videoQualityLabel)
        assertTrue(extracted720.isVideo)

        // maxHeight=1080 selects 1080p Full HD (itag 137) + AAC audio
        val extracted1080 = YouTubeMediaExtractor.parsePlayerResponse(json, "aqz-KE-bpKQ", "test-ua", maxHeight = 1080)
        assertNotNull(extracted1080)
        assertEquals("https://rr1.googlevideo.com/fhd1080.mp4", extracted1080!!.mediaUrl)
        assertEquals("https://rr1.googlevideo.com/audio140.m4a", extracted1080.audioUrl)
        assertEquals("1080p", extracted1080.videoQualityLabel)

        // maxHeight=360 uses progressive stream directly without muxing
        val extracted360 = YouTubeMediaExtractor.parsePlayerResponse(json, "aqz-KE-bpKQ", "test-ua", maxHeight = 360)
        assertNotNull(extracted360)
        assertEquals("https://rr1.googlevideo.com/prog360.mp4", extracted360!!.mediaUrl)
        assertNull(extracted360.audioUrl)
        assertEquals("360p", extracted360.videoQualityLabel)
    }

    @Test
    fun parsesCloudSyncResponseAndNormalizesServerUrl() {
        assertEquals("https://save.aminkhs.com", SyncApiClient.normalizeBaseUrl("save.aminkhs.com/"))
        assertEquals("https://save.aminkhs.com", SyncApiClient.normalizeBaseUrl("https://save.aminkhs.com/"))

        val syncJson = """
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
        """.trimIndent()
        val parsed = SyncApiClient.parseSyncResponse(syncJson, 200)
        assertTrue(parsed.ok)
        assertEquals(1765123456789L, parsed.serverTime)
        assertEquals(1, parsed.collections.size)
        assertEquals("کافه", parsed.collections[0].name)
        assertEquals(1, parsed.items.size)
        assertEquals("c1", parsed.items[0].collectionSyncId)
        assertEquals("arabica.uae", parsed.items[0].authorUsername)
        assertEquals(2600L, parsed.items[0].pinnedAt)

        val unauth = SyncApiClient.parseSyncResponse("""{"ok":false,"error":"expired"}""", 401)
        assertFalse(unauth.ok)
        assertTrue(unauth.unauthorized)
    }

    @Test
    fun parsesMuseInstagramHtmlExportWithSmartDeduplication() {
        val sampleHtml = """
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
        """.trimIndent()

        val result = InstagramExportImporter.parseExport(sampleHtml)
        // 2 personal collections (Idea, ورزش) + 1 default bucket for the remaining uncategorized item
        assertEquals(3, result.collections.size)
        assertEquals(2, result.totalItems)

        val idea = result.collections.first { it.name == "Idea" }
        assertEquals(1, idea.items.size)
        assertEquals("page_a", idea.items[0].authorUsername)
        assertEquals(PostType.REEL, idea.items[0].postType)

        val defaultBucket = result.collections.first { it.isDefaultBucket }
        assertEquals(1, defaultBucket.items.size)
        assertEquals("https://www.instagram.com/p/DfntPDgTKS3/", defaultBucket.items[0].canonicalUrl)
        assertEquals(PostType.POST, defaultBucket.items[0].postType)
    }

    @Test
    fun parsesAndExtractsXTwitterVideoFromSyndicationAndFxTwitter() {
        val parsed = InstagramUrlParser.parse("https://x.com/PedramBD/status/2130686121742852593?a=lil2iuZDhF3d9Sbfo9Y&s=20")
        assertNotNull(parsed)
        assertTrue(parsed!!.isTwitter)
        assertEquals("2130686121742852593", parsed.shortcode)
        assertEquals("https://x.com/PedramBD/status/2130686121742852593", parsed.canonicalUrl)
        assertEquals(PostType.X_POST, parsed.postType)

        val syndicationJson = """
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
        """.trimIndent()
        val extracted = XMediaExtractor.parseSyndicationJson(syndicationJson)
        assertNotNull(extracted)
        assertEquals("https://video.twimg.com/hd.mp4", extracted!!.mediaUrl)
        assertEquals("https://pbs.twimg.com/thumb.jpg", extracted.thumbnailUrl)
        assertEquals("PedramBD", extracted.authorUsername)
        assertEquals("یه لحظه پشتم رو چک کردم #GTA6", extracted.caption)
        assertTrue(extracted.isVideo)

        val fxJson = """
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
        """.trimIndent()
        val fxExtracted = XMediaExtractor.parseFxTwitterJson(fxJson)
        assertNotNull(fxExtracted)
        assertEquals("https://video.twimg.com/fx_hd.mp4", fxExtracted!!.mediaUrl)
        assertEquals("PedramBD", fxExtracted.authorUsername)
        assertTrue(fxExtracted.isVideo)
    }

    @Test
    fun extractsAllSlidesFromInstagramCarouselAndXMultiPhotoTweet() {
        val igCarouselJson = """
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
        """.trimIndent()
        val igRes = InstagramMediaExtractor.parsePolarisGraphQlJson(igCarouselJson)
        assertNotNull(igRes)
        assertEquals(3, igRes!!.slides.size)
        assertFalse(igRes.slides[0].isVideo)
        assertEquals("https://scontent.cdninstagram.com/s1.jpg", igRes.slides[0].mediaUrl)
        assertEquals("https://scontent.cdninstagram.com/s2.jpg", igRes.slides[1].mediaUrl)
        assertTrue(igRes.slides[2].isVideo)
        assertEquals("https://scontent.cdninstagram.com/s3.mp4", igRes.slides[2].mediaUrl)

        val xPhotosJson = """
            {
              "text": "چند عکس از توییتر",
              "user": {"screen_name": "aminkhs"},
              "mediaDetails": [
                {"type": "photo", "media_url_https": "https://pbs.twimg.com/media/p1.jpg"},
                {"type": "photo", "media_url_https": "https://pbs.twimg.com/media/p2.jpg"},
                {"type": "photo", "media_url_https": "https://pbs.twimg.com/media/p3.jpg"}
              ]
            }
        """.trimIndent()
        val xRes = XMediaExtractor.parseSyndicationJson(xPhotosJson)
        assertNotNull(xRes)
        assertEquals(3, xRes!!.slides.size)
        assertFalse(xRes.isVideo)
        assertTrue(xRes.slides[0].mediaUrl.startsWith("https://pbs.twimg.com/media/p1.jpg"))
        assertTrue(xRes.slides[2].mediaUrl.startsWith("https://pbs.twimg.com/media/p3.jpg"))
    }
}
