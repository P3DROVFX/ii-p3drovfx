import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import kotlin.test.*

class FeaturesTest {
    private val a = "aaaaaaaaaaa"
    private val b = "bbbbbbbbbbb"

    @Test fun queueKeepsSelectedOccurrence() {
        val queue = TrackQueue()
        queue.replace(listOf(a,b,a),2)
        queue.move(0,2)
        assertEquals(1,queue.index)
        queue.insert(b,true)
        queue.move(1,0)
        assertEquals(0,queue.index)
        assertTrue(queue.remove(0))
        assertEquals(b,queue.current)
        queue.select(2)
        assertFalse(queue.remove(1))
        assertEquals(1,queue.index)
        assertTrue(queue.remove(1))
        assertTrue(queue.remove(0))
        assertNull(queue.current)
        assertEquals(-1,queue.index)
        queue.replace(listOf(b),0)
        assertFailsWith<IllegalArgumentException> { queue.replace(listOf("invalid"),0) }
        assertEquals(b,queue.current)
    }

    @Test fun lyricsFollowSeeksAndGaps() {
        val result = parseLyrics(Json.parseToJsonElement("""
            {"timedLyricsData":[
                {"lyricLine":"a","cueRange":{"startTimeMilliseconds":"10","endTimeMilliseconds":"20"}},
                {"lyricLine":"b","cueRange":{"startTimeMilliseconds":"25","endTimeMilliseconds":"30"}}
            ]}
        """))
        assertEquals(listOf(-1,0,-1,1,-1,0),listOf(0L,10L,20L,25L,30L,14L).map(result::lineAt))
        val plain = parseLyrics(Json.parseToJsonElement("""
            {"musicDescriptionShelfRenderer":{"description":{"runs":[{"text":"a"}]}}}
        """))
        assertEquals("plain",plain["kind"].str())
        assertEquals(-1,plain.lineAt(0))
        assertEquals("unavailable",parseLyrics(JsonNull)["kind"].str())
    }

    @Test fun duplicateTracksAcrossServerAndClientPages() = runBlocking {
        val pages = Pages()
        val original = List(115) { buildJsonObject { put("videoId",if (it in 49..51) a else b) } }
        val fetched = mutableListOf<String?>()
        suspend fun read(cursor: String?, owner: String = "owner") =
            pages.slice(owner,"VLtest",cursor,50,true) { token ->
                fetched.add(token)
                if (token==null) Batch(original.take(51),"more","test")
                else Batch(original.drop(51),null,null)
            }
        val first = read(null)
        assertNotNull(first.next)
        assertFailsWith<MusicError> { read(first.next,"other") }
        val second = read(first.next)
        assertFailsWith<MusicError> { read(first.next) }
        val third = read(second.next)
        assertEquals(original,first.items+second.items+third.items)
        assertNull(third.next)
        assertEquals("test",third.title)
        assertEquals(listOf(null,"more"),fetched)
    }

    @Test fun relatedExtractsArtistAndAlbumIds() {
        val data = Json.parseToJsonElement("""
            {"playlistPanelRenderer":{"contents":[
              {"playlistPanelVideoRenderer":{
                "videoId":"$b",
                "title":{"runs":[{"text":"Related Track"}]},
                "longBylineText":{"runs":[
                  {"text":"Artist","navigationEndpoint":{"browseEndpoint":{"browseId":"UCrel"}}},
                  {"text":" • "},
                  {"text":"Album","navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_rel"}}}
                ]},
                "shortBylineText":{"runs":[
                  {"text":"Artist","navigationEndpoint":{"browseEndpoint":{"browseId":"UCrel"}}}
                ]},
                "thumbnail":{"thumbnails":[{"url":"https://example.com/art.jpg"}]}
              }}
            ]}}
        """)
        val item = parseRelated(data,a,5).single()
        assertEquals(listOf("Artist"), item.field("artists").list().mapNotNull { it.str() })
        assertEquals(listOf("UCrel"), item.field("artistIds").list().mapNotNull { it.str() })
        assertEquals("Album", item.field("album").str())
        assertEquals("MPREb_rel", item.field("albumId").str())
    }
}
