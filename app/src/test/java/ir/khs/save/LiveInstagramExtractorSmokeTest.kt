package ir.khs.save

import ir.khs.save.media.InstagramMediaExtractor
import okhttp3.Request
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Live smoke test run only when -Dkhs.liveTest=true is passed,
 * verifying end-to-end extraction and downloadable MP4 verification
 * against the user's real Instagram Reel sample.
 */
class LiveInstagramExtractorSmokeTest {

    @Test
    fun extractsAndVerifiesDownloadableVideoForSampleCafeReel() {
        assumeTrue(System.getenv("KHS_LIVE_TEST") == "true")

        val sampleUrl = "https://www.instagram.com/reel/DghJ9QfMuTH/?utm_source=ig_web_copy_link&evlk=NTc4MTIwNjQ2YQ=="
        val client = InstagramMediaExtractor.defaultClient()
        val extractor = InstagramMediaExtractor(client)
        val result = extractor.extract(sampleUrl)

        println("LIVE EXTRACT => author=${result.authorUsername}, isVideo=${result.isVideo}, mediaUrl=${result.mediaUrl?.take(90)}, thumb=${result.thumbnailUrl?.take(90)}, error=${result.failureHint}")

        assertNotNull("Expected non-null mediaUrl, failureHint=${result.failureHint}", result.mediaUrl)
        assertTrue("Expected video", result.isVideo)
        assertEquals("arabica.uae", result.authorUsername)

        val headReq = Request.Builder()
            .url(result.mediaUrl!!)
            .head()
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36")
            .header("Referer", "https://www.instagram.com/")
            .build()
        client.newCall(headReq).execute().use { resp ->
            println("LIVE MP4 HEAD => code=${resp.code}, type=${resp.header("Content-Type")}, len=${resp.header("Content-Length")}")
            assertTrue("Expected HTTP 200 on MP4, got ${resp.code}", resp.isSuccessful)
            assertTrue("Expected video content type", resp.header("Content-Type").orEmpty().startsWith("video/"))
            assertTrue("Expected non-empty video file", (resp.header("Content-Length")?.toLongOrNull() ?: 0L) > 100_000L)
        }
    }

    @Test
    fun extractsAndVerifiesDownloadableYouTubeVideo() {
        assumeTrue(System.getenv("KHS_LIVE_TEST") == "true")

        val ytUrl = "https://youtu.be/aqz-KE-bpKQ?si=test"
        val client = InstagramMediaExtractor.defaultClient()
        val extractor = InstagramMediaExtractor(client)
        val result = extractor.extract(ytUrl)

        println("LIVE YT EXTRACT => title=${result.title}, author=${result.authorUsername}, media=${result.mediaUrl?.take(80)}, audio=${result.audioUrl?.take(80)}, fallback=${result.fallbackProgressiveUrl?.take(80)}")

        assertNotNull("Expected YouTube mediaUrl, hint=${result.failureHint}", result.mediaUrl)
        assertTrue(result.isVideo)
        assertTrue(result.title.contains("Big Buck Bunny", ignoreCase = true))

        val ua = result.downloadUserAgent ?: "Mozilla/5.0"
        val rangeReq = Request.Builder()
            .url(result.mediaUrl!!)
            .header("User-Agent", ua)
            .header("Range", "bytes=0-1023")
            .build()
        client.newCall(rangeReq).execute().use { resp ->
            println("LIVE YT VIDEO RANGE => code=${resp.code}, type=${resp.header("Content-Type")}")
            assertTrue("Expected 200/206 on YT video, got ${resp.code}", resp.isSuccessful)
        }

        val audUrl = result.audioUrl
        if (!audUrl.isNullOrBlank()) {
            val audReq = Request.Builder()
                .url(audUrl)
                .header("User-Agent", ua)
                .header("Range", "bytes=0-1023")
                .build()
            client.newCall(audReq).execute().use { resp ->
                println("LIVE YT AUDIO RANGE => code=${resp.code}, type=${resp.header("Content-Type")}")
                assertTrue("Expected 200/206 on YT audio, got ${resp.code}", resp.isSuccessful)
            }
        }
    }
}
