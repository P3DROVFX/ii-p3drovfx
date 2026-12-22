// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeClient
import io.ktor.client.statement.bodyAsText
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.*

/** One of the filters YouTube Music offers over a song's radio. `key` is what the app sees. */
internal data class RadioFilter(val key: String, val kind: String, val title: String, val playlistId: String, val params: String?)

private val radioKinds = listOf("RDATiY" to "familiar","RDATiX" to "discover","RDATpY" to "popular","RDATpX" to "deep")

/** The playlist ids say what each filter is in any language: RDAT + filter + song. */
internal fun radioFilters(data: JsonElement, seed: String): List<RadioFilter> {
    val found = data.nodes("subHeaderChipCloud").firstOrNull()?.nodes("chipCloudChipRenderer").orEmpty().mapNotNull { chip ->
        val watch = chip.nodes("watchEndpoint").firstOrNull() ?: return@mapNotNull null
        val list = watch.field("playlistId").str()?.takeIf { it.startsWith("RDAT") } ?: return@mapNotNull null
        val title = chip.field("text").label()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
        val kind = radioKinds.firstOrNull { list.startsWith(it.first) }?.second ?: "style"
        RadioFilter(if (kind=="style") list.removeSuffix(seed) else kind,kind,title,list,watch.field("params").str())
    }.distinctBy { it.key }.toList()
    val order = radioKinds.map { it.second }
    return found.sortedBy { f -> order.indexOf(f.kind).let { if (it<0) order.size else it } }
}

/** A few songs the listener knows among the new ones: one after every `gap`. */
internal fun mixFamiliar(fresh: List<JsonObject>, known: List<JsonObject>, gap: Int = 3): List<JsonObject> {
    val ids = fresh.mapNotNull { it["videoId"].str() }.toSet()
    val rest = known.filter { it["videoId"].str() !in ids }.iterator()
    return buildList {
        fresh.forEachIndexed { i,song ->
            add(song)
            if (i%gap==gap-1 && rest.hasNext()) add(rest.next())
        }
    }
}

/** The songs that carry on after the queue. Signed in, YouTube Music leaves what was heard lately
 *  out of its plain radio and offers it as a filter, so the plain one is mixed here. */
internal class Radio(private val music: () -> Music) {
    private class Lane(val owner: String, val seed: String, val filters: List<RadioFilter>) {
        val next = mutableMapOf<String,String>()      // continuation of each filter
        val left = mutableMapOf<String,List<JsonObject>>()     // received and not given yet
    }
    private val lock = Mutex()
    private var lane: Lane? = null
    @Volatile private var chosen: Pair<String,String>? = null     // seed and filter in use

    fun clear() { chosen = null; lane = null }

    /** `more`: the ones after those already given for this song and filter. */
    suspend fun read(seed: String, filter: String, more: Boolean, limit: Int): JsonObject = lock.withLock {
        val session = try { music().webSession() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
        try {
            if (session!=null) try {
                return@withLock load(session.api,session.owner,seed,filter,more,limit)
            } catch (e: CancellationException) { throw e } catch (e: MusicError) { throw e } catch (_: Exception) {}
            load(music().tube,"",seed,filter,more,limit)
        } finally { session?.close() }
    }

    /** For the player, when nobody asked in time (the app is in the tray): the filter goes on
     *  while the song it was chosen for is still in the queue. */
    suspend fun onward(current: String, limit: Int, queued: (String) -> Boolean): JsonArray {
        val (seed,filter) = chosen?.takeIf { it.second.isNotEmpty() && queued(it.first) }
            ?: return read(current,"",false,limit)["tracks"] as JsonArray
        return read(seed,filter,true,limit)["tracks"] as JsonArray
    }

    private suspend fun load(api: InnerTube, owner: String, seed: String, filter: String, more: Boolean, limit: Int): JsonObject {
        validId(seed)
        var known = lane?.takeIf { it.seed==seed && it.owner==owner }
        var tracks: List<JsonObject>? = null
        if (more && known!=null) {
            tracks = known.left[filter]
            if (tracks.isNullOrEmpty()) known.next[filter]?.let { token ->
                tracks = take(api.ask(continuation=token),known!!,filter)
                if (filter.isEmpty()) tracks = mixFamiliar(tracks!!,heard(api,known!!))
            }
        }
        if (tracks.isNullOrEmpty()) {
            if (known==null || filter.isEmpty()) {
                val data = api.ask(id=seed,playlist="RDAMVM$seed")
                known = Lane(owner,seed,radioFilters(data,seed))
                lane = known
                if (filter.isEmpty()) {
                    val fresh = take(data,known,"")
                    tracks = mixFamiliar(fresh,heard(api,known))
                }
            }
            if (filter.isNotEmpty()) {
                val f = known.filters.firstOrNull { it.key==filter } ?: throw MusicError("filter_unavailable")
                tracks = take(api.ask(playlist=f.playlistId,params=f.params),known,filter)
            }
        }
        chosen = seed to filter
        val all = tracks.orEmpty()
        known!!.left[filter] = all.drop(limit)
        return buildJsonObject {
            put("tracks",JsonArray(all.take(limit)))
            put("filter",filter)
            putJsonArray("filters") {
                known.filters.forEach { f -> addJsonObject { put("id",f.key); put("kind",f.kind); put("title",f.title) } }
            }
        }
    }

    /** The mix is a plus: without it the plain radio still plays. */
    private suspend fun heard(api: InnerTube, lane: Lane): List<JsonObject> {
        val f = lane.filters.firstOrNull { it.kind=="familiar" } ?: return emptyList()
        return try {
            val token = lane.next["mix"]
            take(if (token!=null) api.ask(continuation=token) else api.ask(playlist=f.playlistId,params=f.params),lane,"mix")
        } catch (e: CancellationException) { throw e } catch (_: Exception) { emptyList() }
    }

    private fun take(data: JsonElement, lane: Lane, filter: String): List<JsonObject> {
        val token = data.nodes("nextRadioContinuationData").firstOrNull().field("continuation").str()
        if (token==null) lane.next.remove(filter) else lane.next[filter]=token
        return parseRelated(data,lane.seed,50).map { it.jsonObject }
    }

    private suspend fun InnerTube.ask(id: String? = null, playlist: String? = null, params: String? = null, continuation: String? = null): JsonElement {
        val response = next(YouTubeClient.WEB_REMIX,videoId=id,playlistId=playlist,params=params,continuation=continuation)
        response.verify()
        return Json.parseToJsonElement(response.bodyAsText())
    }
}
