import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import kotlin.test.*

class QueueContractTest {
    private val a = "aaaaaaaaaaa"
    private val b = "bbbbbbbbbbb"
    private val c = "ccccccccccc"
    private val rec = "rrrrrrrrrrr"

    private fun req(json: String) = Json.parseToJsonElement(json).jsonObject

    private suspend fun awaitEvent(events: MutableList<JsonObject>, predicate: (JsonObject) -> Boolean): JsonObject {
        repeat(100) {
            synchronized(events) {
                events.firstOrNull(predicate)?.let { return it }
            }
            kotlinx.coroutines.delay(10)
        }
        fail("Timed out waiting for event. Seen: $events")
    }

    @Test fun repeatModeTargetsAndValidation() {
        val q = TrackQueue()
        assertEquals("off", q.repeatMode)
        assertNull(q.nextTarget(true))
        assertNull(q.nextTarget(false))
        assertNull(q.previousTarget())

        q.replace(listOf(a, b, c), 2)
        assertNull(q.nextTarget(true))
        assertNull(q.nextTarget(false))
        assertNull(q.nextId)
        assertEquals(1, q.previousTarget())

        q.setRepeatMode("one")
        assertEquals("one", q.repeatMode)
        assertEquals(2, q.nextTarget(true))
        assertNull(q.nextTarget(false))
        assertNull(q.nextId)
        assertEquals(1, q.previousTarget())

        q.select(0)
        assertEquals(0, q.nextTarget(true))
        assertEquals(1, q.nextTarget(false))
        assertNull(q.nextId)
        assertEquals(0, q.previousTarget())

        q.setRepeatMode("all")
        q.select(0)
        assertEquals(2, q.previousTarget())
        q.select(2)
        assertEquals(0, q.nextTarget(true))
        assertEquals(0, q.nextTarget(false))
        assertEquals(a, q.nextId)

        assertFailsWith<IllegalArgumentException> { q.setRepeatMode("invalid") }
    }

    @Test fun reorderPreservesOccurrenceAndValidatesPermutation() {
        val q = TrackQueue()
        // Duplicate `a` at indices 0 and 2; current is the SECOND `a` (index 2).
        q.replace(listOf(a, b, a, c), 2)
        // New order: [c, second a, b, first a]
        q.reorder(listOf(3, 2, 1, 0))
        assertEquals(listOf(c, a, b, a), q.state()["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(1, q.index)
        assertEquals(a, q.current)

        // Reverse shuffle back to original order
        q.reorder(listOf(3, 2, 1, 0))
        assertEquals(listOf(a, b, a, c), q.state()["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(2, q.index)

        assertFailsWith<IllegalArgumentException> { q.reorder(listOf(0, 1, 2)) }
        assertFailsWith<IllegalArgumentException> { q.reorder(listOf(0, 0, 1, 2)) }
        assertFailsWith<IllegalArgumentException> { q.reorder(listOf(0, 1, 2, 4)) }
    }

    @Test fun restoreSupportsEmptyAndNonEmpty() {
        val q = TrackQueue()
        q.restore(listOf(a, b), 1)
        assertEquals(1, q.index)
        assertEquals(b, q.current)

        q.restore(emptyList(), -1)
        assertEquals(0, q.size)
        assertEquals(-1, q.index)
        assertNull(q.current)

        assertFailsWith<IllegalArgumentException> { q.restore(emptyList(), 0) }
        assertFailsWith<IllegalArgumentException> { q.restore(listOf(a), 1) }
    }

    @Test fun replaceWindowPreservesCurrentStateAndValidatesAtomically() {
        val q = TrackQueue()
        assertFailsWith<IllegalArgumentException> { q.replaceWindow(listOf(a), 0, -1) }

        q.restore(listOf(a, b, c), 1)
        q.setRepeatMode("all")
        q.autoplay = true

        q.replaceWindow(listOf(c, b, a, b), 3, 1)
        assertEquals(listOf(c, b, a, b), q.state()["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
        assertEquals(3, q.index)
        assertEquals(b, q.current)
        assertEquals("all", q.repeatMode)
        assertTrue(q.autoplay)

        val before = q.state()
        assertFailsWith<IllegalArgumentException> { q.replaceWindow(listOf(b, a), 0, 1) }
        assertFailsWith<IllegalArgumentException> { q.replaceWindow(listOf(a, c), 0, 3) }
        assertFailsWith<IllegalArgumentException> { q.replaceWindow(listOf(a, b), 2, 3) }
        assertFailsWith<IllegalArgumentException> { q.replaceWindow(listOf(a, "invalid!", b), 2, 3) }
        assertFailsWith<IllegalArgumentException> { q.replaceWindow(List(2001) { if (it == 0) b else a }, 0, 3) }
        assertEquals(before, q.state())

        val maxWindow = List(2000) { if (it == 1999) b else a }
        q.replaceWindow(maxWindow, 1999, 3)
        assertEquals(2000, q.size)
        assertEquals(1999, q.index)
        assertEquals(b, q.current)
    }

    @Test fun playerContractsOffline(): Unit = runBlocking {
        assertTrue("repeatMode" in Player.controls)
        assertTrue("queueReorder" in Player.controls)
        assertTrue("queueRestore" in Player.controls)
        assertTrue("queueWindow" in Player.controls)

        Player(true) { error("resolver must not be called") }.use { player ->
            // Restore prepares stopped queue without audio
            val restored = player.handle(req("""{"op":"queueRestore","ids":["$a","$b","$c"],"index":1}"""))
            assertEquals(1, restored["index"]!!.jsonPrimitive.int)
            assertEquals("off", restored["repeatMode"]!!.jsonPrimitive.content)
            assertTrue(player.handle(req("""{"op":"status"}"""))["idle"]!!.jsonPrimitive.boolean)

            // Reorder while stopped keeps track occurrence without starting audio
            val reordered = player.handle(req("""{"op":"queueReorder","order":[2,0,1]}"""))
            assertEquals(listOf(c, a, b), reordered["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
            assertEquals(2, reordered["index"]!!.jsonPrimitive.int)
            assertTrue(player.handle(req("""{"op":"status"}"""))["idle"]!!.jsonPrimitive.boolean)

            // Invalid order returns error
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueReorder","order":[0,0,1]}"""))
            }

            // repeatMode reflected in queue and status
            val rep = player.handle(req("""{"op":"repeatMode","mode":"all"}"""))
            assertEquals("all", rep["repeatMode"]!!.jsonPrimitive.content)
            assertEquals("all", player.handle(req("""{"op":"status"}"""))["repeatMode"]!!.jsonPrimitive.content)

            // queueWindow replaces window while stopped without starting audio and preserves repeat/autoplay
            player.handle(req("""{"op":"autoplay","enabled":true}"""))
            val windowed = player.handle(req("""{"op":"queueWindow","ids":["$c","$b","$a","$rec"],"index":1,"previousIndex":2}"""))
            assertEquals(listOf(c, b, a, rec), windowed["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
            assertEquals(1, windowed["index"]!!.jsonPrimitive.int)
            assertEquals("all", windowed["repeatMode"]!!.jsonPrimitive.content)
            assertTrue(windowed["autoplay"]!!.jsonPrimitive.boolean)
            assertTrue(player.handle(req("""{"op":"status"}"""))["idle"]!!.jsonPrimitive.boolean)

            // Invalid queueWindow calls fail atomically without altering queue
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueWindow","ids":["$b"],"index":0,"previousIndex":9}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueWindow","ids":["$a"],"index":0,"previousIndex":1}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueWindow","ids":["$b","bad!"],"index":0,"previousIndex":1}"""))
            }
            assertEquals(windowed, player.handle(req("""{"op":"queue"}""")))
            player.handle(req("""{"op":"autoplay","enabled":false}"""))

            // Removing current while stopped with successor keeps stopped
            player.handle(req("""{"op":"queueRestore","ids":["$a","$b","$c"],"index":1}"""))
            val afterMid = player.handle(req("""{"op":"queueRemove","index":1}"""))
            assertEquals(listOf(a, c), afterMid["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
            assertEquals(1, afterMid["index"]!!.jsonPrimitive.int)
            assertTrue(player.handle(req("""{"op":"status"}"""))["idle"]!!.jsonPrimitive.boolean)

            // Removing last current while stopped points to previous and stays stopped
            val afterLast = player.handle(req("""{"op":"queueRemove","index":1}"""))
            assertEquals(listOf(a), afterLast["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
            assertEquals(0, afterLast["index"]!!.jsonPrimitive.int)
            assertTrue(player.handle(req("""{"op":"status"}"""))["idle"]!!.jsonPrimitive.boolean)

            // Removing final item empties queue and stays stopped
            val afterEmpty = player.handle(req("""{"op":"queueRemove","index":0}"""))
            assertEquals(0, afterEmpty["ids"]!!.jsonArray.size)
            assertEquals(-1, afterEmpty["index"]!!.jsonPrimitive.int)
            assertTrue(player.handle(req("""{"op":"status"}"""))["idle"]!!.jsonPrimitive.boolean)

            // Invalid queueSelect positions fail before playback
            player.handle(req("""{"op":"queueRestore","ids":["$a"],"index":0}"""))
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueSelect","index":0,"position":-1}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueSelect","index":0,"position":99999}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueSelect","index":0,"position":"abc"}"""))
            }
        }
    }

    @Test fun autoplayDisableMidFetchEmitsEndedAndRecommendationCarriesTrackMetadata(): Unit = runBlocking {
        // Case 1: disabling autoplay while relatedFetcher is in flight still emits ended (Bug 06)
        val events1 = mutableListOf<JsonObject>()
        val gate = CompletableDeferred<JsonArray>()
        Player(true) { error("resolver must not be called") }.use { player ->
            player.eventSink = { synchronized(events1) { events1.add(it) } }
            player.relatedFetcher = { _, _ -> gate.await() }
            player.handle(req("""{"op":"queueRestore","ids":["$a"],"index":0}"""))
            player.handle(req("""{"op":"autoplay","enabled":true}"""))
            // Manual next at end triggers autoplay fetch without resolving audio for `a`.
            player.handle(req("""{"op":"next"}"""))
            player.handle(req("""{"op":"autoplay","enabled":false}"""))
            gate.complete(buildJsonArray {
                addJsonObject {
                    put("videoId", rec)
                    put("title", "Rec Track")
                    put("artists", JsonArray(listOf(JsonPrimitive("Artist R"))))
                }
            })
            val ended = awaitEvent(events1) { it["event"]?.jsonPrimitive?.content == "ended" }
            assertEquals("ended", ended["event"]?.jsonPrimitive?.content)
            assertEquals(listOf(a), player.handle(req("""{"op":"queue"}"""))["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
        }

        // Case 2: autoplay recommendation emits advanced with full track metadata (Bug 08)
        val events2 = mutableListOf<JsonObject>()
        val trackMeta = buildJsonObject {
            put("type", "song")
            put("videoId", rec)
            put("title", "Recommended Song")
            put("thumbnail", "https://example.invalid/art.jpg")
            put("artists", JsonArray(listOf(JsonPrimitive("Rec Artist"))))
            put("album", "Rec Album")
        }
        Player(true) { error("resolver must not be called") }.use { player ->
            player.eventSink = { synchronized(events2) { events2.add(it) } }
            player.relatedFetcher = { _, _ -> JsonArray(listOf(trackMeta)) }
            player.handle(req("""{"op":"queueRestore","ids":["$a"],"index":0}"""))
            player.handle(req("""{"op":"autoplay","enabled":true}"""))
            player.handle(req("""{"op":"next"}"""))
            val adv = awaitEvent(events2) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(1, adv["index"]!!.jsonPrimitive.int)
            assertEquals(trackMeta, adv["track"])
            assertEquals(listOf(a, rec), player.handle(req("""{"op":"queue"}"""))["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
        }
    }

    @Test fun automaticWrapWithExternalWindowHeadRequestsRewindow(): Unit = runBlocking {
        val events = mutableListOf<JsonObject>()
        Player(true) { error("resolver must not be called") }.use { player ->
            player.eventSink = { synchronized(events) { events.add(it) } }

            // Restoring a windowed queue with external head and repeat=all
            player.handle(req("""{"op":"queueRestore","ids":["$a","$b","$c"],"index":2,"hasWindowHead":true}"""))
            player.handle(req("""{"op":"repeatMode","mode":"all"}"""))

            // Invalid hasWindowHead fails atomically
            val before = player.handle(req("""{"op":"queue"}"""))
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueWindow","ids":["$a","$b","$c"],"index":2,"previousIndex":2,"hasWindowHead":"yes"}"""))
            }
            assertEquals(before, player.handle(req("""{"op":"queue"}""")))

            // Automatic advance at end of window stops and asks QML to rewindow to global 0
            player.advance(true)
            val rewindow = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "rewindowRequested" }
            assertEquals(0, rewindow["targetGlobalIndex"]!!.jsonPrimitive.int)
            assertEquals(2, rewindow["index"]!!.jsonPrimitive.int)
            assertEquals(c, rewindow["videoId"]!!.jsonPrimitive.content)
            assertEquals(2, player.handle(req("""{"op":"queue"}"""))["index"]!!.jsonPrimitive.int)
            assertTrue(player.handle(req("""{"op":"status"}"""))["idle"]!!.jsonPrimitive.boolean)
            assertTrue(events.none { it["event"]?.jsonPrimitive?.content == "advanced" })

            // Turning off repeat emits ended instead of rewindowRequested
            events.clear()
            player.handle(req("""{"op":"repeatMode","mode":"off"}"""))
            player.advance(true)
            val ended = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "ended" }
            assertEquals("ended", ended["event"]?.jsonPrimitive?.content)
            assertTrue(events.none { it["event"]?.jsonPrimitive?.content == "rewindowRequested" })

            // Clearing hasWindowHead via queueWindow allows normal repeat-all wrapping
            events.clear()
            player.handle(req("""{"op":"repeatMode","mode":"all"}"""))
            player.handle(req("""{"op":"queueWindow","ids":["$a","$b","$c"],"index":2,"previousIndex":2,"hasWindowHead":false}"""))
            player.advance(true)
            val adv = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(0, adv["index"]!!.jsonPrimitive.int)
            assertTrue(events.none { it["event"]?.jsonPrimitive?.content == "rewindowRequested" })
        }
    }

    @Test fun queueRecommendationsFollowsOrderSkipsInvalidAndDuplicatesAndFallsBack(): Unit = runBlocking {
        assertTrue("queueRecommendations" in Player.controls)
        val rec1 = "11111111111"
        val rec2 = "22222222222"
        val rec3 = "33333333333"
        val fallback = "44444444444"
        val fallback2 = "77777777777"
        val fallback3 = "88888888888"
        val unavailableYtId = "99999999999"
        val localSourceId = "local:12345678"
        val jfSourceId = "jf-server1:item123"
        val meta1 = buildJsonObject { put("videoId", rec1); put("title", "Rec 1") }
        val meta2 = buildJsonObject { put("videoId", rec2); put("title", "Rec 2") }
        val meta3 = buildJsonObject { put("videoId", rec3); put("title", "Rec 3") }
        val fallbackMeta = buildJsonObject { put("videoId", fallback); put("title", "Fallback") }
        val fallbackList = listOf(
            fallbackMeta,
            buildJsonObject { put("videoId", fallback2); put("title", "Fallback 2") },
            buildJsonObject { put("videoId", fallback3); put("title", "Fallback 3") },
        )

        val events = mutableListOf<JsonObject>()
        var fetchCalls = 0
        Player(true) { error("resolver must not be called") }.use { player ->
            player.eventSink = { synchronized(events) { events.add(it) } }
            player.relatedFetcher = { _, _ ->
                val item = fallbackList.getOrElse(fetchCalls) { fallbackMeta }
                fetchCalls++
                buildJsonArray {
                    addJsonObject { put("videoId", unavailableYtId); put("title", "Unavailable"); put("available", false) }
                    addJsonObject { put("videoId", jfSourceId); put("title", "Jellyfin Source") }
                    add(item)
                }
            }

            // Fails on empty queue
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueRecommendations","currentId":"$a","tracks":[]}"""))
            }

            player.handle(req("""{"op":"queueRestore","ids":["$a","$b"],"index":1}"""))
            player.handle(req("""{"op":"autoplay","enabled":true}"""))

            // Fails when currentId does not match queue.current or tracks is malformed
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueRecommendations","currentId":"$a","tracks":[$meta1]}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueRecommendations","currentId":"$b","tracks":"bad"}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueRecommendations","currentId":"$b","tracks":[123]}"""))
            }

            // Valid batch with duplicate (a), invalid (bad!), missing videoId, valid id with available:false, sourceId, then rec1, rec2
            val batchState = player.handle(buildJsonObject {
                put("op", "queueRecommendations")
                put("currentId", b)
                put("tracks", buildJsonArray {
                    addJsonObject { put("videoId", a); put("title", "Dup A") }
                    addJsonObject { put("videoId", "bad!"); put("title", "Invalid") }
                    addJsonObject { put("title", "No Id") }
                    addJsonObject { put("videoId", unavailableYtId); put("title", "Unavailable"); put("available", false) }
                    addJsonObject { put("videoId", localSourceId); put("title", "Local Source") }
                    add(meta1)
                    add(meta2)
                })
            })
            assertFalse("recommendations" in batchState)
            assertFalse("tracks" in batchState)

            // Explicit queued track is never jumped ahead of
            player.handle(req("""{"op":"queueInsert","videoId":"$c","next":true}"""))
            player.handle(req("""{"op":"next"}"""))
            assertEquals(2, player.handle(req("""{"op":"queue"}"""))["index"]!!.jsonPrimitive.int)
            assertEquals(0, fetchCalls)

            // Automatic repeat=one repeats current without consuming recommendations
            events.clear()
            player.handle(req("""{"op":"repeatMode","mode":"one"}"""))
            player.advance(true)
            val repAdv = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(2, repAdv["index"]!!.jsonPrimitive.int)
            assertNull(repAdv["track"])
            assertEquals("one", player.handle(req("""{"op":"queue"}"""))["repeatMode"]!!.jsonPrimitive.content)
            assertEquals(0, fetchCalls)

            // Manual next at end with repeat=one + autoplay consumes rec1 and keeps repeat=one
            events.clear()
            player.handle(req("""{"op":"next"}"""))
            val adv1 = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(3, adv1["index"]!!.jsonPrimitive.int)
            assertEquals(meta1, adv1["track"])
            assertEquals("one", player.handle(req("""{"op":"queue"}"""))["repeatMode"]!!.jsonPrimitive.content)
            assertEquals(0, fetchCalls)

            // Repeat=all wraps without consuming rec2
            events.clear()
            player.handle(req("""{"op":"repeatMode","mode":"all"}"""))
            player.advance(true)
            val wrapAdv = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(0, wrapAdv["index"]!!.jsonPrimitive.int)
            assertEquals("all", player.handle(req("""{"op":"queue"}"""))["repeatMode"]!!.jsonPrimitive.content)
            assertEquals(0, fetchCalls)

            // Switching back to repeat=off and reaching end consumes rec2 then falls back to relatedFetcher
            player.handle(req("""{"op":"repeatMode","mode":"off"}"""))
            player.handle(req("""{"op":"queueSelect","index":3}"""))
            events.clear()
            player.advance(true)
            val adv2 = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(4, adv2["index"]!!.jsonPrimitive.int)
            assertEquals(meta2, adv2["track"])
            assertEquals(0, fetchCalls)

            events.clear()
            player.advance(true)
            val advFallback = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(5, advFallback["index"]!!.jsonPrimitive.int)
            assertEquals(fallbackMeta, advFallback["track"])
            assertEquals(1, fetchCalls)

            // Empty tracks array clears the batch immediately
            player.handle(buildJsonObject {
                put("op", "queueRecommendations")
                put("currentId", fallback)
                put("tracks", buildJsonArray { add(meta3) })
            })
            player.handle(req("""{"op":"queueRecommendations","currentId":"$fallback","tracks":[]}"""))
            events.clear()
            player.advance(true)
            awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(2, fetchCalls)

            // queueRestore discards ephemeral batch
            player.handle(req("""{"op":"queueRestore","ids":["$a"],"index":0}"""))
            player.handle(req("""{"op":"autoplay","enabled":true}"""))
            player.handle(buildJsonObject {
                put("op", "queueRecommendations")
                put("currentId", a)
                put("tracks", buildJsonArray { add(meta3) })
            })
            player.handle(req("""{"op":"queueRestore","ids":["$b"],"index":0}"""))
            player.handle(req("""{"op":"autoplay","enabled":true}"""))
            events.clear()
            player.handle(req("""{"op":"next"}"""))
            awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(3, fetchCalls)
        }
    }

    @Test fun queueRecommendationsWinsOverInFlightRelatedFetch(): Unit = runBlocking {
        val stableId = "55555555555"
        val staleId = "66666666666"
        val stableMeta = buildJsonObject { put("videoId", stableId); put("title", "Stable") }
        val staleMeta = buildJsonObject { put("videoId", staleId); put("title", "Stale") }

        val gate = CompletableDeferred<JsonArray>()
        val events = mutableListOf<JsonObject>()
        Player(true) { error("resolver must not be called") }.use { player ->
            player.eventSink = { synchronized(events) { events.add(it) } }
            player.relatedFetcher = { _, _ -> gate.await() }
            player.handle(req("""{"op":"queueRestore","ids":["$a"],"index":0}"""))
            player.handle(req("""{"op":"autoplay","enabled":true}"""))

            // Start in-flight relatedFetcher
            player.handle(req("""{"op":"next"}"""))
            // Deliver QML stable recommendations while fetch is still pending
            player.handle(buildJsonObject {
                put("op", "queueRecommendations")
                put("currentId", a)
                put("tracks", buildJsonArray { add(stableMeta) })
            })
            gate.complete(JsonArray(listOf(staleMeta)))

            val adv = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(1, adv["index"]!!.jsonPrimitive.int)
            assertEquals(stableMeta, adv["track"])
            assertEquals(listOf(a, stableId), player.handle(req("""{"op":"queue"}"""))["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
        }
    }

    @Test fun queueJumpAppendsPrefixPreservesStateAndDoesNotEmitAdvanced(): Unit = runBlocking {
        assertTrue("queueJump" in Player.controls)
        val r1 = "11111111111"
        val r2 = "22222222222"
        val r3 = "33333333333"
        val r4 = "44444444444"
        val localSourceId = "local:12345678"
        val jfSourceId = "jf-server1:item123"
        val meta1 = buildJsonObject { put("videoId", r1); put("title", "Rec 1") }
        val meta2 = buildJsonObject { put("videoId", r2); put("title", "Rec 2") }
        val meta3 = buildJsonObject { put("videoId", r3); put("title", "Rec 3") }
        val meta4 = buildJsonObject { put("videoId", r4); put("title", "Rec 4") }

        val events = mutableListOf<JsonObject>()
        var fetchCalls = 0
        Player(true) { error("resolver must not be called") }.use { player ->
            player.eventSink = { synchronized(events) { events.add(it) } }
            player.relatedFetcher = { _, _ ->
                fetchCalls++
                JsonArray(emptyList())
            }

            // Prepare queue with autoplay=false and repeatMode=one
            player.handle(req("""{"op":"queueRestore","ids":["$a","$b"],"index":1}"""))
            player.handle(req("""{"op":"autoplay","enabled":false}"""))
            player.handle(req("""{"op":"repeatMode","mode":"one"}"""))
            player.handle(buildJsonObject {
                put("op", "queueRecommendations")
                put("currentId", b)
                put("tracks", buildJsonArray { add(meta1); add(meta2); add(meta3); add(meta4) })
            })

            // Jump to r2 with prefix [r1, r2] regardless of autoplay=false / repeat=one
            val jumped = player.handle(req("""{"op":"queueJump","ids":["$r1","$r2"],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}"""))
            assertEquals(listOf(a, b, r1, r2), jumped["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
            assertEquals(3, jumped["index"]!!.jsonPrimitive.int)
            assertEquals(false, jumped["autoplay"]!!.jsonPrimitive.boolean)
            assertEquals("one", jumped["repeatMode"]!!.jsonPrimitive.content)
            assertEquals(jumped, player.handle(req("""{"op":"queue"}""")))
            assertTrue(events.none { it["event"]?.jsonPrimitive?.content == "advanced" })

            // Previous navigates skipped tracks backwards
            val prev1 = player.handle(req("""{"op":"previous"}"""))
            assertEquals(2, prev1["index"]!!.jsonPrimitive.int)
            assertEquals(r1, prev1["ids"]!!.jsonArray[prev1["index"]!!.jsonPrimitive.int].jsonPrimitive.content)
            val prev2 = player.handle(req("""{"op":"previous"}"""))
            assertEquals(1, prev2["index"]!!.jsonPrimitive.int)
            assertEquals(b, prev2["ids"]!!.jsonArray[prev2["index"]!!.jsonPrimitive.int].jsonPrimitive.content)

            // Remaining recommendations (r3, r4) are preserved and not consumed
            player.handle(req("""{"op":"queueSelect","index":3}"""))
            player.handle(req("""{"op":"repeatMode","mode":"off"}"""))
            player.handle(req("""{"op":"autoplay","enabled":true}"""))
            events.clear()
            player.advance(true)
            val adv3 = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(4, adv3["index"]!!.jsonPrimitive.int)
            assertEquals(meta3, adv3["track"])
            assertEquals(0, fetchCalls)

            events.clear()
            player.advance(true)
            val adv4 = awaitEvent(events) { it["event"]?.jsonPrimitive?.content == "advanced" }
            assertEquals(5, adv4["index"]!!.jsonPrimitive.int)
            assertEquals(meta4, adv4["track"])
            assertEquals(0, fetchCalls)

            // Accepts local and Jellyfin IDs alongside online IDs in prefix
            val mixed = player.handle(req("""{"op":"queueJump","ids":["$localSourceId","$jfSourceId","$c"],"expectedSize":6,"expectedIndex":5,"currentId":"$r4"}"""))
            assertEquals(listOf(a, b, r1, r2, r3, r4, localSourceId, jfSourceId, c), mixed["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
            assertEquals(8, mixed["index"]!!.jsonPrimitive.int)
            assertTrue(events.none { it["event"]?.jsonPrimitive?.content == "advanced" && it["index"]?.jsonPrimitive?.int == 8 })
            // Offline Player has sources=null, so selecting source tracks throws sources_unavailable after updating index.
            assertEquals("sources_unavailable", assertFailsWith<MusicError> { player.handle(req("""{"op":"previous"}""")) }.code)
            assertEquals(7, player.handle(req("""{"op":"queue"}"""))["index"]!!.jsonPrimitive.int)
            assertEquals("sources_unavailable", assertFailsWith<MusicError> { player.handle(req("""{"op":"previous"}""")) }.code)
            assertEquals(6, player.handle(req("""{"op":"queue"}"""))["index"]!!.jsonPrimitive.int)

            // Works with repeatMode=all without mutating repeatMode
            player.handle(req("""{"op":"repeatMode","mode":"all"}"""))
            player.handle(req("""{"op":"queueRestore","ids":["$a","$b"],"index":1}"""))
            player.handle(req("""{"op":"repeatMode","mode":"all"}"""))
            val jumpedAll = player.handle(req("""{"op":"queueJump","ids":["$r1"],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}"""))
            assertEquals(listOf(a, b, r1), jumpedAll["ids"]!!.jsonArray.map { it.jsonPrimitive.content })
            assertEquals(2, jumpedAll["index"]!!.jsonPrimitive.int)
            assertEquals("all", jumpedAll["repeatMode"]!!.jsonPrimitive.content)

            // Boundary: total size == 2000 succeeds
            val base1998 = List(1998) { a }
            player.handle(buildJsonObject {
                put("op", "queueRestore")
                put("ids", JsonArray(base1998.map(::JsonPrimitive)))
                put("index", 1997)
            })
            val boundary = player.handle(req("""{"op":"queueJump","ids":["$r1","$r2"],"expectedSize":1998,"expectedIndex":1997,"currentId":"$a"}"""))
            assertEquals(2000, boundary["ids"]!!.jsonArray.size)
            assertEquals(1999, boundary["index"]!!.jsonPrimitive.int)
        }
    }

    @Test fun queueJumpRejectsInvalidRequestsAtomically(): Unit = runBlocking {
        val r1 = "11111111111"
        val r2 = "22222222222"
        val events = mutableListOf<JsonObject>()
        Player(true) { error("resolver must not be called") }.use { player ->
            player.eventSink = { synchronized(events) { events.add(it) } }

            // Empty queue rejects
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueJump","ids":["$r1"],"expectedSize":0,"expectedIndex":-1,"currentId":"$a"}"""))
            }

            player.handle(req("""{"op":"queueRestore","ids":["$a","$b"],"index":1}"""))
            val before = player.handle(req("""{"op":"queue"}"""))

            val badRequests = listOf(
                // Missing / malformed ids
                """{"op":"queueJump","expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                """{"op":"queueJump","ids":"$r1","expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                """{"op":"queueJump","ids":[],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                """{"op":"queueJump","ids":[123],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                // Mismatched / malformed expectedSize, expectedIndex, currentId
                """{"op":"queueJump","ids":["$r1"],"expectedSize":3,"expectedIndex":1,"currentId":"$b"}""",
                """{"op":"queueJump","ids":["$r1"],"expectedSize":"2","expectedIndex":1,"currentId":"$b"}""",
                """{"op":"queueJump","ids":["$r1"],"expectedSize":2,"expectedIndex":0,"currentId":"$b"}""",
                """{"op":"queueJump","ids":["$r1"],"expectedSize":2,"expectedIndex":"1","currentId":"$b"}""",
                """{"op":"queueJump","ids":["$r1"],"expectedSize":2,"expectedIndex":1,"currentId":"$a"}""",
                """{"op":"queueJump","ids":["$r1"],"expectedSize":2,"expectedIndex":1,"currentId":123}""",
                // Invalid playable ID
                """{"op":"queueJump","ids":["bad!"],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                """{"op":"queueJump","ids":["$r1","http://invalid"],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                // Duplicate within ids
                """{"op":"queueJump","ids":["$r1","$r1"],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                // Already present in queue
                """{"op":"queueJump","ids":["$r1","$a"],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
                """{"op":"queueJump","ids":["$b"],"expectedSize":2,"expectedIndex":1,"currentId":"$b"}""",
            )
            for (json in badRequests) {
                assertFailsWith<IllegalArgumentException>(json) {
                    player.handle(req(json))
                }
                assertEquals(before, player.handle(req("""{"op":"queue"}""")), json)
            }

            // Exceeding 2000 total rejects atomically
            val base1999 = List(1999) { a }
            player.handle(buildJsonObject {
                put("op", "queueRestore")
                put("ids", JsonArray(base1999.map(::JsonPrimitive)))
                put("index", 1998)
            })
            val beforeMax = player.handle(req("""{"op":"queue"}"""))
            assertFailsWith<IllegalArgumentException> {
                player.handle(req("""{"op":"queueJump","ids":["$r1","$r2"],"expectedSize":1999,"expectedIndex":1998,"currentId":"$a"}"""))
            }
            assertEquals(beforeMax, player.handle(req("""{"op":"queue"}""")))
            assertTrue(events.isEmpty())
        }
    }
}
