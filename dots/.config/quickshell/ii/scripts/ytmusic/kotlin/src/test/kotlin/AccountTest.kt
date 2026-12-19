import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import kotlin.test.*

class AccountTest {
    @Test fun syncOnceDespiteSeeksAndResumes() {
        val history = HistoryProgress()
        for (i in 0..15) assertFalse(history.observe(i.toDouble(),180.0))
        history.interrupt()
        assertFalse(history.observe(120.0,180.0))
        assertFalse(history.observe(5.0,180.0))
        for (i in 6..19) assertFalse(history.observe(i.toDouble(),180.0))
        assertTrue(history.observe(20.0,180.0))
        history.interrupt()
        for (i in 1..90) assertFalse(history.observe(i.toDouble(),180.0))
    }

    @Test fun feedbackIsScopedAndSingleUse() = runBlocking {
        val actions = HomeActions()
        val raw = Json.parseToJsonElement("""
          {"menuServiceItemRenderer":{"icon":{"iconType":"NOT_INTERESTED"},
           "serviceEndpoint":{"feedbackEndpoint":{"feedbackToken":"hide",
            "actions":[{"feedbackEndpoint":{"feedbackToken":"restore"}}]}}}}
        """)
        val item = actions.decorate("one",raw,buildJsonObject { put("videoId","abcdefghijk") })
        val key = assertNotNull(item["feedbackId"].str())
        assertFalse(item.toString().contains("hide"))
        assertFailsWith<MusicError> { actions.apply("two",key) { error("wrong user") } }
        val result = actions.apply("one",key) { it=="hide" }
        assertFailsWith<MusicError> { actions.apply("one",key) { true } }
        val undone = actions.apply("one",result["undoId"].str()!!) { it=="restore" }
        assertFalse("undoId" in undone)
    }

    @Test fun sameVideoDifferentOccurrences() {
        fun row(key: String) = card(Json.parseToJsonElement("""
        {"musicResponsiveListItemRenderer":{"title":{"runs":[{"text":"A"}]},
          "playlistItemData":{"videoId":"abcdefghijk"},
          "menu":{"playlistEditEndpoint":{"actions":[{"action":"ACTION_REMOVE_VIDEO","setVideoId":"$key"}]}}}}
        """))
        assertEquals("first",row("first").field("setVideoId").str())
        assertEquals("second",row("second").field("setVideoId").str())
    }
}
