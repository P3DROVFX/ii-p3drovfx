import kotlinx.serialization.json.*
import kotlin.test.*

class DiscoveryTest {
    private val row = Json.parseToJsonElement("""
        {"musicCarouselShelfRenderer":{
          "header":{"musicCarouselShelfBasicHeaderRenderer":{"title":{"runs":[{"text":"Hoje"}]}}},
          "contents":[{"musicTwoRowItemRenderer":{
            "title":{"runs":[{"text":"Mix"}]},
            "navigationEndpoint":{"browseEndpoint":{"browseId":"VLPL123"}},
            "trackingParams":"private"
          }}]
        }}
    """).jsonObject

    @Test fun convertsPlaylist() {
        val sections = shelves(row)
        assertEquals("Hoje",sections.single()["title"].str())
        assertEquals("PL123",sections.single()["items"].list().single().field("playlistId").str())
        assertFalse("private" in sections.toString())
    }

    @Test fun removesRepeatedCardsAndEmptyRows() {
        val original = shelves(row).single()
        val renamed = JsonObject(original + ("title" to JsonPrimitive("Outro")))
        assertEquals(1,merge(listOf(original,renamed,original),8,12).size)
        assertTrue(shelves(JsonObject(emptyMap())).isEmpty())
    }

    @Test fun readsSongIdAndDuration() {
        val response = Json.parseToJsonElement("""
          {"musicShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":{
            "playlistItemData":{"videoId":"wU26xVT_vBU"},
            "flexColumns":[
              {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"One More Time"}]}}},
              {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"5:21"}]}}}
            ]
          }}]}}
        """).jsonObject
        val item = songs(response,1).single()
        assertEquals("wU26xVT_vBU",identity(item).str())
        assertEquals("321",item.field("duration").str())
    }

    @Test fun recognizesBothArtistKinds() {
        for (id in listOf("UCabc","MPLAabc")) {
            val data = Json.parseToJsonElement("""
                {"musicResponsiveListItemRenderer":{
                  "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Artist"}]}}}],
                  "navigationEndpoint":{"browseEndpoint":{"browseId":"$id"}}
                }}
            """)
            val artist = assertNotNull(card(data))
            assertEquals("artist", artist["type"].str())
            assertEquals(id, artist["browseId"].str())
        }
    }
}
