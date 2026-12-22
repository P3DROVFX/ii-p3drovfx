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
                val prefs=it.status().getValue("preferences").jsonObject
                assertFalse(prefs.on("discord"))
                assertEquals(Integrations.DEFAULT_DISCORD_ID,prefs["discordId"].str())
                it.save(json("""{"discord":true}"""))
                val after=it.status().getValue("preferences").jsonObject
                assertTrue(after.on("discord"))
                assertEquals(Integrations.DEFAULT_DISCORD_ID,after["discordId"].str())
                assertFailsWith<IllegalArgumentException> { it.save(json("""{"secret":"x"}""")) }
                it.save(json("""{"private":true,"lastfm":true}"""))
            }
            Integrations(true,dir=dir).use { assertTrue(it.privateMode) }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun defaultDiscordIdIsExposedWithoutBeingFrozenOnDisk() {
        assertEquals("1583727918188601346",Integrations.DEFAULT_DISCORD_ID)
        val dir=Files.createTempDirectory("social")
        val settings=dir.resolve("settings.json")
        try {
            Integrations(true,dir=dir).use {
                val initial=it.status().getValue("preferences").jsonObject
                assertFalse(initial.on("discord"))
                assertEquals("1583727918188601346",initial["discordId"].str())
                it.save(json("""{"discord":true,"cover":false}"""))
                val disk=json(Files.readString(settings))
                assertFalse("discordId" in disk)
                assertTrue(disk.on("discord"))
                assertEquals(false,disk["cover"]?.jsonPrimitive?.booleanOrNull)
            }
            Integrations(true,dir=dir).use {
                val loaded=it.status().getValue("preferences").jsonObject
                assertTrue(loaded.on("discord"))
                assertEquals(false,loaded["cover"]?.jsonPrimitive?.booleanOrNull)
                assertEquals("1583727918188601346",loaded["discordId"].str())
            }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun emptyLegacyDiscordIdMigratesToDefaultAndUnfreezesOnSave() {
        val dir=Files.createTempDirectory("social")
        val settings=dir.resolve("settings.json")
        Files.writeString(settings,"""{"discord":true,"discordId":"","cover":false}""")
        try {
            Integrations(true,dir=dir).use {
                val loaded=it.status().getValue("preferences").jsonObject
                assertTrue(loaded.on("discord"))
                assertEquals(false,loaded["cover"]?.jsonPrimitive?.booleanOrNull)
                assertEquals("1583727918188601346",loaded["discordId"].str())
                it.save(json("""{"album":false}"""))
                val disk=json(Files.readString(settings))
                assertFalse("discordId" in disk)
                assertTrue(disk.on("discord"))
                assertEquals(false,disk["cover"]?.jsonPrimitive?.booleanOrNull)
                assertEquals(false,disk["album"]?.jsonPrimitive?.booleanOrNull)
                assertEquals("1583727918188601346",it.status().getValue("preferences").jsonObject["discordId"].str())
            }
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun discordIdOverridePersistsAndEmptyResetsToDefault() {
        val dir=Files.createTempDirectory("social")
        val settings=dir.resolve("settings.json")
        val customId="123456789012345678"
        try {
            Integrations(true,dir=dir).use {
                it.save(json("""{"discordId":"$customId"}"""))
                assertEquals(customId,it.status().getValue("preferences").jsonObject["discordId"].str())
                assertEquals(customId,json(Files.readString(settings))["discordId"].str())
                it.save(json("""{"private":true}"""))
                assertEquals(customId,json(Files.readString(settings))["discordId"].str())
                assertFailsWith<IllegalArgumentException> { it.save(json("""{"discordId":"abc"}""")) }
            }
            Integrations(true,dir=dir).use {
                val loaded=it.status().getValue("preferences").jsonObject
                assertTrue(loaded.on("private"))
                assertEquals(customId,loaded["discordId"].str())
                it.save(json("""{"discordId":""}"""))
                assertEquals("1583727918188601346",it.status().getValue("preferences").jsonObject["discordId"].str())
                assertFalse("discordId" in json(Files.readString(settings)))
                it.save(json("""{"discordId":"1583727918188601346"}"""))
                assertFalse("discordId" in json(Files.readString(settings)))
            }
            Integrations(true,dir=dir).use {
                assertEquals("1583727918188601346",it.status().getValue("preferences").jsonObject["discordId"].str())
            }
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

    @Test fun lastSecretsDistinguishesMissingFromKeyringFailure() {
        val dir=Files.createTempDirectory("lastfm-secret-test")
        fun fakeScript(name: String, body: String): String {
            val file=dir.resolve(name)
            Files.writeString(file,"#!/bin/sh\n$body\n")
            file.toFile().setExecutable(true)
            return file.toString()
        }
        fun assertCode(expected: String, block: ()->Unit) {
            val err=assertFailsWith<MusicError> { block() }
            assertEquals(expected,err.code)
            assertNull(err.message)
        }
        try {
            assertCode("lastfm_not_configured") { LastSecrets.read(fakeScript("missing.sh","exit 1")) }
            assertCode("keyring_unavailable") {
                LastSecrets.read(fakeScript("stderr.sh","echo secret-service-down >&2\nexit 1"))
            }
            assertCode("keyring_unavailable") { LastSecrets.read(fakeScript("exit2.sh","exit 2")) }
            assertCode("keyring_unavailable") {
                LastSecrets.read(fakeScript("ok-stderr.sh","echo warn >&2\necho '{\"key\":\"a\",\"secret\":\"b\"}'"))
            }
            assertCode("keyring_unavailable") { LastSecrets.read(dir.resolve("does-not-exist").toString()) }
            assertCode("keyring_unavailable") { LastSecrets.read(fakeScript("slow.sh","sleep 2"),timeoutMs=100L) }
            assertCode("keyring_unavailable") { LastSecrets.command("store","{}",fakeScript("store-fail.sh","exit 1")) }
            assertCode("lastfm_not_configured") { LastSecrets.read(fakeScript("empty.sh","printf '   '")) }
            val ok=LastSecrets.read(fakeScript("ok.sh","printf '%s' '{\"key\":\"k\",\"secret\":\"s\",\"name\":\"u\",\"session\":\"tok\"}'"))
            assertEquals(LastAccount("k","s","u","tok"),ok)
        } finally { dir.toFile().deleteRecursively() }
    }

    @Test fun lastSecretsParseValidatesJsonAndCredentials() {
        fun assertCode(expected: String, raw: String) {
            val err=assertFailsWith<MusicError> { LastSecrets.parse(raw) }
            assertEquals(expected,err.code)
            assertNull(err.message)
        }
        assertCode("lastfm_not_configured","")
        assertCode("lastfm_not_configured","   ")
        assertCode("lastfm_not_configured","{}")
        assertCode("lastfm_not_configured","""{"key":"","secret":""}""")
        assertCode("invalid_credentials","""{"key":"abc","secret":""}""")
        assertCode("invalid_credentials","""{"key":"","secret":"def"}""")
        assertCode("invalid_credentials","""{"key":123,"secret":"def"}""")
        assertCode("invalid_credentials","{broken")
        assertCode("invalid_credentials","[]")
        assertEquals(
            LastAccount("abc","def","alice","sess"),
            LastSecrets.parse("""{"key":"abc","secret":"def","name":"alice","session":"sess"}""")
        )
    }

    @Test fun localCredentialAndKeyringErrorsDoNotScheduleOfflineRetry() = runBlocking {
        val dir=Files.createTempDirectory("social")
        val retryField=LastFm::class.java.getDeclaredField("retry").apply { isAccessible=true }
        try {
            for (code in listOf("lastfm_not_configured","invalid_credentials","keyring_unavailable")) {
                val scope=CoroutineScope(SupervisorJob()+Dispatchers.IO)
                try {
                    var calls=0
                    val service=LastFm(scope,LastApi { error("unexpected") },dir,{
                        calls++
                        throw MusicError(code)
                    },{})
                    service.enabled=true
                    service.offline=true
                    service.flush(playing).join()
                    assertEquals(code,service.state)
                    assertEquals(1,calls)
                    assertNull(retryField.get(service))
                    service.halt()
                } finally { scope.cancel() }
            }
        } finally { dir.toFile().deleteRecursively() }
    }
}
