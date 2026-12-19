// SPDX-License-Identifier: GPL-3.0
import java.nio.file.Files
import java.net.URLDecoder
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import kotlin.test.*

class IntegrationsTest {
    private val track=TrackInfo("abcdefghijk","Faixa + Coração","Autor","Álbum","https://i.ytimg.com/vi/abcdefghijk/default.jpg",120.0)
    private val playing=Playing(track,100L,10.0,false,true)
    private fun json(s: String)=Json.parseToJsonElement(s).jsonObject

    @Test fun scrobbleThresholdAndSeeks() {
        val tracker=PlaybackTracker()
        tracker.start(100)
        for (i in 0..29) assertFalse(tracker.observe(i.toDouble(),120.0))
        tracker.interrupt()
        assertFalse(tracker.observe(89.0,120.0))
        for (i in 90..119) assertFalse(tracker.observe(i.toDouble(),120.0))
        assertTrue(tracker.observe(120.0,120.0))
        assertFalse(tracker.observe(121.0,120.0))
        for ((duration,count) in listOf(30.0 to 0, 31.0 to 16, 600.0 to 240)) {
            val p=PlaybackTracker()
            p.start(20)
            val fired=(0..260).filter { p.observe(it.toDouble(),duration) }
            assertEquals(if (count==0) emptyList() else listOf(count),fired)
        }
    }
    @Test fun discordActivityFields() {
        val opts=json("""{"cover":true,"album":true,"progress":true,"button":true}""")
        val a=activity(playing,opts,150)
        assertEquals("2",a["type"].str())
        assertEquals("140",a.field("timestamps").field("start").str())
        assertEquals("260",a.field("timestamps").field("end").str())
        assertEquals(track.cover,a.field("assets").field("large_image").str())
        val upload=playing.copy(paused=true,track=track.copy(cover="file:///secret",kind="upload"))
        val b=activity(upload,opts,150)
        assertTrue(listOf("timestamps","buttons","assets").none { it in b })
    }
    @Test fun settingsArePrivateAndFailClosed() {
        val dir=Files.createTempDirectory("social")
        try {
            Integrations(true,dir=dir).use {
                assertFalse(it.status().getValue("preferences").jsonObject.on("discord"))
                assertFailsWith<MusicError> { it.save(json("""{"discord":true}""")) }
                assertFailsWith<IllegalArgumentException> { it.save(json("""{"secret":"x"}""")) }
                it.save(json("""{"private":true,"lastfm":true}"""))
            }
            Integrations(true,dir=dir).use { assertTrue(it.privateMode) }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun offlineQueueIsScopedOrderedAndBounded() {
        val dir=Files.createTempDirectory("social")
        try {
            val q=ScrobbleQueue(dir,"Alice")
            repeat(51) { q.add(lastFields(playing.copy(timestamp=it.toLong()),true)) }
            assertEquals(0,ScrobbleQueue(dir,"Bob").size())
            assertEquals(51,ScrobbleQueue(dir,"alice").size())
            val fields=batchFields(q.batch())
            assertEquals("49",fields["timestamp[49]"])
            assertNull(fields["timestamp[50]"])
            q.remove(50)
            assertEquals("50",batchFields(q.batch())["timestamp[0]"])
            q.clear()
            assertEquals(0,q.size())
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun authAndOfflineRecovery() = runBlocking {
        val dir=Files.createTempDirectory("social")
        val scope=CoroutineScope(SupervisorJob()+Dispatchers.IO)
        var credentials=LastAccount("abc","def")
        var browser=false
        val received=mutableListOf<String>()
        var fail=true
        val api=LastApi { body ->
            val params=body.split("&").associate { pair ->
                val (k,v)=pair.split("=",limit=2)
                URLDecoder.decode(k,Charsets.UTF_8) to URLDecoder.decode(v,Charsets.UTF_8)
            }
            assertFalse("secret" in params)
            assertEquals(32,params.getValue("api_sig").length)
            when(params["method"]) {
                "auth.getToken" -> json("""{"token":"demo"}""")
                "auth.getSession" -> json("""{"session":{"name":"test","key":"session"}}""")
                "track.updateNowPlaying" -> {
                    received.add(params.getValue("track"))
                    json("{}")
                }
                "track.scrobble" -> {
                    assertEquals(track.title,params["track[0]"])
                    assertEquals("session",params["sk"])
                    if (fail) json("""{"error":11}""")
                    else json("""{"scrobbles":{"@attr":{"accepted":1,"ignored":0}}}""")
                }
                else -> error("unexpected")
            }
        }
        try {
            val service=LastFm(scope,api,dir,{ credentials },{ credentials=it },{ browser=it.endsWith("&token=demo") })
            service.login(true)
            assertTrue(browser)
            service.login(false)
            assertEquals("test",service.name)
            service.enabled=true
            service.now(playing)
            delay(850)
            assertEquals(listOf(track.title),received)
            service.flush(playing).join()
            assertEquals(1,service.pending)
            assertEquals("offline",service.state)
            fail=false
            service.flush().join()
            assertEquals(0,service.pending)
            assertTrue(service.lastSync>0)
            service.halt()
            service.logout()
            assertEquals("",credentials.session)
        } finally {
            scope.cancel()
            dir.toFile().deleteRecursively()
        }
    }
}
