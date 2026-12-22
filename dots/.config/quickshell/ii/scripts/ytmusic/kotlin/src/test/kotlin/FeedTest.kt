import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import java.nio.file.Files
import kotlin.test.*

class FeedTest {
    @Test fun readsContinuationFromFirstAndLaterPages() {
        val next = """"continuations":[{"nextContinuationData":{"continuation":"T"}}]"""
        for (key in listOf("sectionListRenderer","sectionListContinuation"))
            assertEquals("T",nextSections(Json.parseToJsonElement("""{"$key":{"contents":[],$next}}""")))
        assertNull(nextSections(Json.parseToJsonElement("""{"sectionListContinuation":{"contents":[]}}""")))
    }

    @Test fun readsGenreGrids() {
        val data = Json.parseToJsonElement("""
          {"gridRenderer":{"header":{"gridHeaderRenderer":{"title":{"runs":[{"text":"Samba"}]}}},
            "items":[{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Roda"}]},
              "navigationEndpoint":{"browseEndpoint":{"browseId":"VLPL1"}}}}]}}
        """).jsonObject
        val section = shelvesAndGrids(data).single()
        assertEquals("Samba",section["title"].str())
        assertEquals("PL1",section["items"].list().single().field("playlistId").str())
    }

    @Test fun readsGenreButtonsAndArtistHeader() {
        val data = Json.parseToJsonElement("""
          {"header":{"musicImmersiveHeaderRenderer":{"title":{"runs":[{"text":"Ana"}]},
             "thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[{"url":"a"},{"url":"b"}]}}}}},
           "contents":{"gridRenderer":{"header":{"gridHeaderRenderer":{"title":{"runs":[{"text":"Gêneros"}]}}},
            "items":[{"musicNavigationButtonRenderer":{"buttonText":{"runs":[{"text":"MPB"}]},
              "clickCommand":{"browseEndpoint":{"browseId":"x","params":"abc"}}}}]}}}
        """).jsonObject
        assertEquals("abc",genres(data).single()["items"].list().single().field("params").str())
        assertEquals("b",artistHeader(data)!!["thumbnail"].str())
    }

    @Test fun cursorBelongsToOneAccount() = runBlocking {
        val feed = Feed()
        val key = feed.save("owner","token",null)
        Music().use { music ->
            val error = assertFailsWith<MusicError> { feed.home(music,music.tube,"other",key,10) { _,item -> item } }
            assertEquals("cursor_expired",error.code)
        }
    }

    @Test fun rejectsUnknownSourcesAndIds() = runBlocking<Unit> {
        Music().use { music ->
            for (req in listOf("""{"source":"x"}""","""{"source":"song","videoId":"../x"}""","""{"source":"artist","browseId":"VLx"}"""))
                assertFailsWith<IllegalArgumentException> { Feed().public(music,Json.parseToJsonElement(req).jsonObject,10) }
        }
    }

    @Test fun diskCacheNeverHoldsFeedCursor() = runBlocking {
        val dir = Files.createTempDirectory("feed-cache")
        try {
            PageCache(dir).load("o",buildJsonObject { put("op","home") }) {
                buildJsonObject { put("sections",JsonArray(emptyList())); put("feedCursor","SECRET") }
            }
            val saved = dir.toFile().listFiles()!!.single().readText()
            assertFalse("SECRET" in saved)
        } finally { dir.toFile().deleteRecursively() }
    }
}
