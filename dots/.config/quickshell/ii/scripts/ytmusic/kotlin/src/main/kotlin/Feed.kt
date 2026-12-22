// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.InnerTube
import kotlinx.serialization.json.*
import java.util.UUID

private val feedVideo = Regex("[a-zA-Z0-9_-]{11}")
private val feedChannel = Regex("(MPLA)?UC[A-Za-z0-9_-]{10,60}")
private val feedParams = Regex("[A-Za-z0-9_+%=/\\-]{1,2048}")

internal fun nextSections(data: JsonElement): String? {
    val section = data.nodes("sectionListContinuation").firstOrNull()
        ?: data.nodes("sectionListRenderer").firstOrNull()
    return section.field("continuations").nodes("nextContinuationData").firstOrNull().field("continuation").str()
}

// Genre pages mix carousels with untitled grids.
internal fun shelvesAndGrids(data: JsonObject): List<JsonObject> = shelves(data) + data.nodes("gridRenderer").mapNotNull { grid ->
    val items = grid.field("items").list().mapNotNull(::card).distinctBy(::identity)
    if (items.isEmpty()) null else buildJsonObject {
        put("title",grid.field("header").nodes("title").firstOrNull().label())
        put("items",JsonArray(items))
    }
}

internal fun genres(data: JsonObject): List<JsonObject> = data.nodes("gridRenderer").mapNotNull { grid ->
    val items = grid.nodes("musicNavigationButtonRenderer").mapNotNull { button ->
        val title = button.field("buttonText").label().ifEmpty { return@mapNotNull null }
        val params = button.field("clickCommand").field("browseEndpoint").field("params").str() ?: return@mapNotNull null
        buildJsonObject { put("type","mood"); put("title",title); put("params",params) }
    }.toList()
    if (items.isEmpty()) null else buildJsonObject {
        put("title",grid.field("header").nodes("title").firstOrNull().label())
        put("items",JsonArray(items))
    }
}.toList()

internal fun artistHeader(data: JsonObject): JsonObject? {
    val header = data.field("header") as? JsonObject ?: return null
    val node = header.values.firstOrNull() ?: return null
    val title = node.field("title").label().ifEmpty { return null }
    return buildJsonObject {
        put("title",title)
        put("thumbnail",node.field("thumbnail").nodes("thumbnails").firstOrNull().list().lastOrNull().field("url").str())
    }
}

/** Endless home: one short batch of sections per call, from the source the client picks. */
class Feed {
    private data class Cursor(val owner: String, val token: String, val visitor: String?, val deadline: Long)
    private val cursors = linkedMapOf<String,Cursor>()

    @Synchronized fun clear() = cursors.clear()

    // Reusable on purpose: a cached home hands out the same cursor again.
    @Synchronized fun save(owner: String, token: String, visitor: String?): String {
        while (cursors.size>=32) cursors.remove(cursors.keys.first())
        return UUID.randomUUID().toString().also {
            cursors[it] = Cursor(owner,token,visitor,System.nanoTime()+1_800_000_000_000L)
        }
    }

    @Synchronized private fun find(owner: String, key: String): Cursor =
        cursors[key]?.takeIf { it.owner==owner && it.deadline>System.nanoTime() } ?: throw MusicError("cursor_expired")

    /** Next part of the service's own home. */
    suspend fun home(music: Music, api: InnerTube, owner: String, key: String?, limit: Int,
                     decorate: (JsonElement,JsonObject)->JsonObject): JsonObject {
        val saved = key?.let { find(owner,it) }
        if (saved?.visitor!=null) api.visitorData = saved.visitor
        val data = music.browse(if (saved==null) "FEmusic_home" else null,saved?.token,api)
        val next = nextSections(data)?.let { save(owner,it,api.visitorData) }
        return reply(shelves(data,decorate),limit,next)
    }

    /** Public sources: the same for every account, so they may be cached. */
    suspend fun public(music: Music, req: JsonObject, limit: Int): JsonObject {
        var artist: JsonObject? = null
        val found = when (req["source"].str()) {
            "song" -> {
                val id = req["videoId"].str().orEmpty()
                require(id.matches(feedVideo))
                music.relatedPage(id)?.let { shelves(music.browse(it)) }.orEmpty()
            }
            "artist" -> {
                val id = req["browseId"].str().orEmpty()
                require(id.matches(feedChannel))
                val page = music.browse(id.removePrefix("MPLA"))
                artist = artistHeader(page)
                shelves(page)
            }
            "genre" -> {
                val params = req["params"].str().orEmpty()
                require(params.matches(feedParams))
                shelvesAndGrids(music.browse("FEmusic_moods_and_genres_category",params=params))
            }
            "genres" -> genres(music.browse("FEmusic_moods_and_genres"))
            "explore" -> shelves(music.browse("FEmusic_explore"))
            "charts" -> shelves(music.browse("FEmusic_charts"))
            else -> throw IllegalArgumentException()
        }
        val result = reply(found,limit,null)
        return artist?.let { JsonObject(result + ("artist" to it)) } ?: result
    }

    private fun reply(rows: List<JsonObject>, limit: Int, next: String?) = buildJsonObject {
        put("sections",JsonArray(rows.map { row ->
            JsonObject(row + ("items" to JsonArray(row["items"].list().take(limit))))
        }))
        put("cursor",next); put("hasMore",next!=null)
    }
}
