import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import kotlin.test.*

class PlayerTest {
    private fun request(json: String) = Json.parseToJsonElement(json).jsonObject

    @Test fun idleAndInvalidInputsNeverResolve() = runBlocking {
        Player(true) { error("resolver must be lazy") }.use { player ->
            assertTrue(player.handle(request("""{"op":"status"}""")).getValue("idle").jsonPrimitive.boolean)
            assertFailsWith<IllegalArgumentException> {
                player.handle(request("""{"op":"play","videoId":"http://invalid"}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(request("""{"op":"volume","value":101}"""))
            }
            repeat(2) { player.handle(request("""{"op":"stop"}""")) }
        }
    }

    @Test fun localPlayTrackerRespectsLoadThresholdAndPrivacy() {
        val id = "local:abcd1234efgh5678"
        val reports = mutableListOf<Triple<String, String, Double>>()
        val events = mutableListOf<JsonObject>()
        val report: (String, String, Double, Boolean) -> Unit = { vid, ev, pos, _ ->
            reports.add(Triple(vid, ev, pos))
        }
        val emit: (JsonObject) -> Unit = { events.add(it) }

        // Private mode suppresses both start and played
        val privTracker = LocalPlayTracker()
        val privHistory = HistoryProgress()
        privTracker.onLoaded(id, true, false, privateMode = true, report = report)
        for (sec in 0..35) {
            privTracker.onPosition(id, true, sec.toDouble(), 120.0, true, false, privateMode = true, privHistory, report, emit)
        }
        assertTrue(reports.isEmpty())
        assertTrue(events.isEmpty())

        // Loaded once, seek/pause skip does not count play
        val tracker = LocalPlayTracker()
        val history = HistoryProgress()
        tracker.onLoaded(id, true, false, privateMode = false, report = report)
        tracker.onLoaded(id, true, false, privateMode = false, report = report)
        assertEquals(listOf(Triple(id, "start", 0.0)), reports)
        tracker.onPosition(id, true, 0.0, 120.0, loaded = true, paused = false, privateMode = false, history, report, emit)
        tracker.onPosition(id, true, 1.0, 120.0, loaded = true, paused = false, privateMode = false, history, report, emit)
        history.interrupt()
        tracker.onPosition(id, true, 119.0, 120.0, loaded = true, paused = false, privateMode = false, history, report, emit)
        tracker.onPosition(id, true, 120.0, 120.0, loaded = true, paused = true, privateMode = false, history, report, emit)
        assertEquals(listOf(Triple(id, "start", 0.0)), reports)
        assertTrue(events.isEmpty())

        // Effective listening past threshold counts once and emits sourcePlayed
        for (sec in 1..35) {
            tracker.onPosition(id, true, sec.toDouble(), 120.0, loaded = true, paused = false, privateMode = false, history, report, emit)
        }
        assertEquals(2, reports.size)
        assertEquals("played", reports[1].second)
        assertEquals(id, reports[1].first)
        assertEquals(
            listOf(buildJsonObject {
                put("event", "sourcePlayed")
                put("videoId", id)
            }),
            events,
        )

        // Jellyfin ids are ignored by LocalPlayTracker
        val jfReports = mutableListOf<String>()
        tracker.reset()
        tracker.onLoaded("jf-srv1:item1", true, false, false) { _, ev, _, _ -> jfReports.add(ev) }
        tracker.onPosition("jf-srv1:item1", true, 30.0, 60.0, true, false, false, HistoryProgress(), { _, ev, _, _ -> jfReports.add(ev) }, emit)
        assertTrue(jfReports.isEmpty())
    }
}
