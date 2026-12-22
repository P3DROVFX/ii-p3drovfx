// SPDX-License-Identifier: GPL-3.0
import java.nio.file.Files
import java.nio.file.attribute.FileTime
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import kotlin.test.*

class PerformanceTest {
    private fun req(s: String) = Json.parseToJsonElement(s).jsonObject

    @Test fun diskCacheIsScopedPortableAndRefreshable() = runBlocking {
        val dir = Files.createTempDirectory("ii-page-test")
        try {
            val cache = PageCache(dir)
            val home = req("""{"op":"home","id":1}""")
            val data = req("""{"sections":[{"items":[{"title":"test","feedbackId":"private"}]}]}""")
            cache.load("first",home) { data }
            val disk = PageCache(dir)
            val hit = disk.load("first",req("""{"id":2,"op":"home"}""")) { error("miss") }
            assertFalse(hit.toString().contains("private"))
            assertTrue(hit.toString().contains("test"))
            val empty = JsonArray(emptyList())
            assertEquals(empty,disk.load("other",home) { empty })
            val refresh = req("""{"op":"home","refresh":true}""")
            assertEquals(empty,disk.load("first",refresh) { empty })
            assertEquals(empty,disk.load("first",home) { error("miss") })
            dir.toFile().listFiles()!!.forEach { Files.setLastModifiedTime(it.toPath(), FileTime.fromMillis(1)) }
            assertEquals(data,PageCache(dir).load("first",home) { data })
            disk.clear()
            assertTrue(dir.toFile().listFiles()!!.isEmpty())
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun noReplayOfContinuationsOrHistory() = runBlocking {
        val dir = Files.createTempDirectory("ii-page-test")
        try {
            val cache = PageCache(dir)
            cache.load("user",req("""{"op":"page"}""")) { req("""{"cursor":"tmp"}""") }
            cache.load("user",req("""{"op":"page","cursor":"tmp"}""")) { JsonNull }
            cache.load("user",req("""{"op":"library","section":"history"}""")) { JsonNull }
            assertTrue(dir.toFile().listFiles()!!.isEmpty())
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun concurrentReadsAndExclusiveMutations() = runBlocking {
        withTimeout(3000) {
            val scheduler = Catalog()
            val release = CompletableDeferred<Unit>()
            val hold = launch(start=CoroutineStart.UNDISPATCHED) { scheduler.run("home") { release.await() } }
            scheduler.run("page") { assertTrue(hold.isActive) }
            val write = async(start=CoroutineStart.UNDISPATCHED) { scheduler.run("like") { true } }
            assertFalse(write.isCompleted)
            val queued = launch(start=CoroutineStart.UNDISPATCHED) { scheduler.run("search") { error("cancelled") } }
            queued.cancelAndJoin()
            release.complete(Unit)
            assertTrue(write.await())
            scheduler.run("logout") { assertTrue(write.isCompleted) }
        }
    }

    @Test fun artistAndAlbumCacheUsesVersionedKeyAndSkipsEmptyAlbums() = runBlocking {
        val dir = Files.createTempDirectory("ii-page-test")
        try {
            val cache = PageCache(dir)
            val albumReq = req("""{"op":"album","browseId":"MPREb_test"}""")
            val emptyAlbum = req("""{"title":"Empty","tracks":[]}""")
            val fullAlbum = req("""{"title":"Full","tracks":[{"videoId":"abcdefghijk"}]}""")
            var calls = 0
            assertEquals(emptyAlbum, cache.load("public", albumReq) { calls++; emptyAlbum })
            assertEquals(fullAlbum, cache.load("public", albumReq) { calls++; fullAlbum })
            assertEquals(fullAlbum, cache.load("public", albumReq) { error("should hit cache") })
            assertEquals(2, calls)

            val artistReq = req("""{"op":"artist","browseId":"UCtest"}""")
            val sortedParams = JsonObject(artistReq.toSortedMap())
            val legacyName = java.security.MessageDigest.getInstance("SHA-256")
                .digest(("public"+sortedParams).toByteArray()).toHexString()+".json"
            Files.writeString(dir.resolve(legacyName), """{"title":"Stale"}""")
            val freshArtist = req("""{"title":"Fresh","sections":[]}""")
            assertEquals(freshArtist, cache.load("public", artistReq) { freshArtist })
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun savePlaylistUsesChangesRoute() {
        assertTrue("savePlaylist" in remoteChanges)
        assertFalse("savePlaylist" in Catalog().reads)
    }

    @Test fun lastCopyOutlivesChangesButNotSignOut() = runBlocking {
        val dir = Files.createTempDirectory("ii-page-test")
        try {
            val cache = PageCache(dir)
            val home = req("""{"op":"home","whole":true}""")
            val liked = req("""{"op":"page","section":"liked","limit":50}""")
            val old = req("""{"sections":[{"title":"old"}]}""")
            cache.load("me",home) { old }
            cache.load("me",liked) { req("""{"items":[{"title":"a"}],"cursor":"tmp","hasMore":true}""") }
            // A list with more pages is read again every time; its copy has no way on.
            var calls = 0
            cache.load("me",liked) { calls++; req("""{"items":[{"title":"b"}],"cursor":"x"}""") }
            assertEquals(1,calls)
            assertEquals(req("""{"items":[{"title":"b"}],"cursor":null,"hasMore":false}"""),cache.last("me",liked))
            cache.expire()
            assertEquals(old,PageCache(dir).last("me",req("""{"op":"home","whole":true,"stale":true,"id":9}""")))
            assertNull(cache.last("other",home))
            cache.load("me",home) { calls++; old }
            assertEquals(2,calls)
            cache.clear()
            assertNull(cache.last("me",home))
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun homeDoesNotWaitForTheLibrary() = runBlocking {
        withTimeout(3000) {
            val scheduler = Catalog()
            val release = CompletableDeferred<Unit>()
            val lists = List(4) { launch(start=CoroutineStart.UNDISPATCHED) { scheduler.run("page") { release.await() } } }
            val profile = launch(start=CoroutineStart.UNDISPATCHED) { scheduler.run("profile") { release.await() } }
            assertTrue(scheduler.run("home") { true })
            release.complete(Unit)
            (lists+profile).joinAll()
        }
    }

    @Test fun failuresSayWhatHappened() {
        assertEquals("web_session_unavailable",statusError(401))
        assertEquals("rate_limited",statusError(429))
        assertEquals("server_error",statusError(503))
        assertNull(statusError(200))
        assertEquals("network_error",requestError(RuntimeException(java.net.ConnectException())))
        assertEquals("request_failed",requestError(IllegalStateException()))
        assertEquals("keyring_unavailable",requestError(MusicError("keyring_unavailable")))
    }

    @Test fun languagesAsTheServiceSpellsThem() {
        assertEquals("pt",languageTag("pt_BR"))
        assertEquals("pt-PT",languageTag("pt_PT.UTF-8"))
        assertEquals("zh-TW",languageTag("zh_TW"))
        assertEquals("de",languageTag("de_DE"))
        assertEquals("en",languageTag("C"))
        assertEquals("en",languageTag(null))
    }

    @Test fun savedCopyIsNotCancelledByTheRealOne() {
        val reads = Catalog().reads
        assertEquals("home",cancelGroup(req("""{"op":"home","id":2}"""),reads))
        assertNull(cancelGroup(req("""{"op":"home","id":1,"stale":true}"""),reads))
        assertNull(cancelGroup(req("""{"op":"page","id":1,"scope":"page:liked","stale":true}"""),reads))
        assertEquals("page:liked",cancelGroup(req("""{"op":"page","id":1,"scope":"page:liked"}"""),reads))
    }
}
