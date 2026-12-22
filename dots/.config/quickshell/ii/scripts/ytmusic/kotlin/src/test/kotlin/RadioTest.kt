import kotlinx.serialization.json.*
import kotlin.test.*

class RadioTest {
    private val seed = "aaaaaaaaaaa"
    private fun chip(title: String, list: String) =
        """{"chipCloudChipRenderer":{"text":{"runs":[{"text":"$title"}]},"navigationEndpoint":{"queueUpdateCommand":{"fetchContentsCommand":{"watchEndpoint":{"playlistId":"$list","params":"p-$list"}}}}}}"""
    private fun song(id: String) = buildJsonObject { put("videoId",id) }

    @Test fun filtersAreKnownByTheirListNotTheirLanguage() {
        val data = Json.parseToJsonElement("""{"chipCloudChipRenderer":{"text":{"runs":[{"text":"Salvar"}]}},
            "subHeaderChipCloud":{"chipCloudRenderer":{"chips":[${chip("Tudo","RDAMVM$seed")},${chip("Rock","RDATgFXv$seed")},
            ${chip("Em alta","RDATpYv$seed")},${chip("Descobrir","RDATiXv$seed")},${chip("Conhecidas","RDATiYv$seed")}]}}}""")
        val filters = radioFilters(data,seed)
        assertEquals(listOf("familiar","discover","popular","RDATgFXv"),filters.map { it.key })
        assertEquals(listOf("familiar","discover","popular","style"),filters.map { it.kind })
        assertEquals("p-RDATgFXv$seed",filters.last().params)
        assertTrue(radioFilters(JsonNull,seed).isEmpty())
    }

    @Test fun knownSongsComeBetweenNewOnes() {
        val fresh = List(7) { song("n$it") }
        val ids = { l: List<JsonObject> -> l.map { it["videoId"].str() } }
        assertEquals(listOf("n0","n1","n2","k0","n3","n4","n5","k1","n6"),ids(mixFamiliar(fresh,listOf(song("n5"),song("k0"),song("k1"),song("k2")))))
        assertEquals(ids(fresh),ids(mixFamiliar(fresh,emptyList())))
    }

    @Test fun continuationsAndLengthsAreRead() {
        val page = Json.parseToJsonElement("""{"playlistPanelContinuation":{"contents":[{"playlistPanelVideoRenderer":
            {"videoId":"bbbbbbbbbbb","title":{"runs":[{"text":"B"}]},"lengthText":{"runs":[{"text":"1:02:03"}]}}}]}}""")
        assertEquals(3723,parseRelated(page,seed,5).single().jsonObject["duration"]!!.jsonPrimitive.int)
        assertEquals(225,clockSeconds("3:45")); assertNull(clockSeconds("ao vivo")); assertNull(clockSeconds(null))
    }
}
