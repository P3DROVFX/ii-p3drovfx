import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeClient
import io.ktor.client.statement.bodyAsText
import kotlinx.serialization.json.*
import java.util.UUID

class MusicError(val code: String) : Exception()

// A continuation is meaningful only in the same session, and may cover more than one UI page.
internal data class Batch(val items: List<JsonObject>, val next: String?, val title: String?)

internal fun parseBatch(data: JsonElement): Batch {
    val content = data.field("continuationContents") ?: data.field("onResponseReceivedActions")
        ?: data.field("contents") ?: throw MusicError("collection_unavailable")
    val shelves = listOf("appendContinuationItemsAction","musicPlaylistShelfContinuation","musicShelfContinuation",
        "gridContinuation","musicPlaylistShelfRenderer","musicShelfRenderer","gridRenderer")
        .firstNotNullOfOrNull { content.nodes(it).toList().takeIf { found -> found.isNotEmpty() } }
    val shelf = shelves?.lastOrNull()
    val rows = shelves.orEmpty().flatMap { row ->
        (row.field("continuationItems") ?: row.field("contents") ?: row.field("items")).list()
    }
    val next = shelf.field("continuations").nodes("nextContinuationData").firstOrNull().field("continuation").str()
        ?: rows.lastOrNull().field("continuationItemRenderer").nodes("continuationCommand").firstOrNull().field("token").str()
    val title = data.nodes("musicResponsiveHeaderRenderer").firstOrNull().field("title").nodes("text").firstOrNull().str()
    return Batch(rows.mapNotNull(::card), next, title)
}

private val releases = mapOf("albums" to "FEmusic_new_releases_albums",
    "videos" to "FEmusic_new_releases_videos","episodes" to "FEmusic_top_non_music_audio_episodes")

class Pages {
    private data class Cursor(val owner: String, val id: String, val batch: Batch, val deadline: Long)
    private val cursors = linkedMapOf<String,Cursor>()
    fun clear() = synchronized(cursors) { cursors.clear() }

    suspend fun read(api: InnerTube, req: JsonObject, limit: Int, owner: String): JsonElement {
        val playlist = req["op"].str()=="playlist" || req["playlistId"] != null
        val release = req["op"].str()=="releases"
        val kind = req["section"].str() ?: "albums"
        val id = if (release) requireNotNull(releases[kind]) else if (playlist) {
            val key = req["playlistId"].str().orEmpty()
            require(key.matches(Regex("[a-zA-Z0-9_-]{2,180}")))
            "VL$key"
        } else requireNotNull(libraryIds[req["section"].str() ?: "songs"])
        val paged = release || req["op"].str()=="page"
        val cursor = req["cursor"].str()
        require(paged || cursor == null)
        val batch = slice(owner,id,cursor,limit,paged) { token ->
            val response = api.browse(YouTubeClient.WEB_REMIX,if(token==null) id else null,
                continuation=token,setLogin=api.hasSapCookieAuth())
            response.verify()
            parseBatch(Json.parseToJsonElement(response.bodyAsText()))
        }
        val items = JsonArray(if (release && kind=="videos") batch.items.map {
            JsonObject(it + ("type" to JsonPrimitive("video")))
        } else batch.items)
        return when {
            paged -> buildJsonObject {
                put("title",batch.title); put("items",items)
                put("cursor",batch.next); put("hasMore",batch.next!=null)
            }
            playlist -> buildJsonObject { put("title",batch.title); put("tracks",items) }
            else -> items
        }
    }

    internal suspend fun slice(owner: String, id: String, cursor: String?, limit: Int, paged: Boolean,
                               fetch: suspend (String?) -> Batch): Batch {
        // Sections are read two at a time: the map is shared, a fetch never holds it.
        val saved = synchronized(cursors) {
            cursors.entries.removeIf { it.value.deadline < System.nanoTime() }
            cursor?.let { cursors[it]?.takeIf { state -> state.owner==owner && state.id==id }
                ?: throw MusicError("cursor_expired") }
        }
        var batch = saved?.batch ?: fetch(null)
        val title = batch.title
        val items = mutableListOf<JsonObject>()
        val seen = mutableSetOf<String>()
        while (true) {
            val count = minOf(limit-items.size,batch.items.size)
            items.addAll(batch.items.take(count))
            batch = batch.copy(items=batch.items.drop(count),title=title)
            val token = batch.next ?: break
            if (items.size==limit || seen.size>=5) break
            if (!seen.add(token)) throw MusicError("invalid_continuation")
            batch = fetch(token)
        }
        val next = synchronized(cursors) {
            cursors.remove(cursor)
            if (paged && (batch.items.isNotEmpty() || batch.next!=null)) {
                if (cursors.size>=8) cursors.remove(cursors.keys.first())
                UUID.randomUUID().toString().also {
                    cursors[it]=Cursor(owner,id,batch,System.nanoTime()+300_000_000_000L)
                }
            } else null
        }
        return Batch(items,next,title)
    }
}
