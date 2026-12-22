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

    @Test fun readsDurationFromFixedColumn() {
        val item = card(Json.parseToJsonElement("""
          {"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"wU26xVT_vBU"},
            "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"One"}]}}}],
            "fixedColumns":[{"musicResponsiveListItemFixedColumnRenderer":{"text":{"runs":[{"text":"3:05"}]}}}]}}
        """))
        assertEquals("185",item!!["duration"].str())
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

    @Test fun readsArtistAndAlbumIdsAcrossColumnsAndMenu() {
        val threeColumn = Json.parseToJsonElement("""
            {"musicResponsiveListItemRenderer":{
              "playlistItemData":{"videoId":"abcdefghijk"},
              "flexColumns":[
                {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Track"}]}}},
                {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[
                  {"text":"Artist One","navigationEndpoint":{"browseEndpoint":{"browseId":"UCone"}}},
                  {"text":" • "},
                  {"text":"Artist Two","navigationEndpoint":{"browseEndpoint":{"browseId":"MPLAtwo"}}},
                  {"text":" • "},
                  {"text":"3:45"}
                ]}}},
                {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[
                  {"text":"Album One","navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_one"}}}
                ]}}}
              ]
            }}
        """)
        val song = assertNotNull(card(threeColumn))
        assertEquals(listOf("Artist One","Artist Two"), song["artists"].list().mapNotNull { it.str() })
        assertEquals(listOf("UCone","MPLAtwo"), song["artistIds"].list().mapNotNull { it.str() })
        assertEquals("Album One", song["album"].str())
        assertEquals("MPREb_one", song["albumId"].str())
        assertEquals("225", song["duration"].str())

        val menuFallback = Json.parseToJsonElement("""
            {"musicResponsiveListItemRenderer":{
              "playlistItemData":{"videoId":"lmnopqrstuv"},
              "flexColumns":[
                {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Track 2"}]}}},
                {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[
                  {"text":"Artist","navigationEndpoint":{"browseEndpoint":{"browseId":"UCartist"}}}
                ]}}}
              ],
              "menu":{"menuRenderer":{"items":[
                {"menuNavigationItemRenderer":{"navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_menu"}}}}
              ]}}
            }}
        """)
        val fromMenu = assertNotNull(card(menuFallback))
        assertEquals("MPREb_menu", fromMenu["albumId"].str())
    }
}
