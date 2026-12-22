// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeClient
import io.ktor.client.request.*
import io.ktor.client.statement.bodyAsText
import io.ktor.http.*
import kotlinx.serialization.json.*

private val videoKey = Regex("[a-zA-Z0-9_-]{11}")
fun validId(value: String) = value.also { require(it.matches(videoKey)) }
fun validPlayableId(value: String) = value.also { require(isPlayableId(it)) }

private suspend fun InnerTube.watch(id: String, radio: Boolean = false): JsonElement {
    val response = next(YouTubeClient.WEB_REMIX,videoId=validId(id),
        playlistId=if (radio) "RDAMVM$id" else null)
    response.verify()
    return Json.parseToJsonElement(response.bodyAsText())
}

/** "3:45" or "1:02:03" in seconds. */
internal fun clockSeconds(text: String?): Int? = text?.split(":")?.map { it.trim().toIntOrNull() ?: return null }
    ?.takeIf { it.size in 2..3 }?.fold(0) { all,part -> all*60+part }

internal fun parseRelated(data: JsonElement, id: String, limit: Int): JsonArray {
    val panel = data.nodes("playlistPanelRenderer").firstOrNull() ?: data.nodes("playlistPanelContinuation").firstOrNull()
    val items = panel.field("contents").list().mapNotNull { wrapper ->
        val item = wrapper.field("playlistPanelVideoRenderer")
            ?: wrapper.field("playlistPanelVideoWrapperRenderer").field("primaryRenderer")
                .field("playlistPanelVideoRenderer") ?: return@mapNotNull null
        val key = item.field("videoId").str() ?: return@mapNotNull null
        if (key==id || !videoKey.matches(key) || item.field("unplayableText")!=null) return@mapNotNull null
        val bylineRuns = item.field("longBylineText").field("runs").list() +
            item.field("shortBylineText").field("runs").list()
        val artistRuns = bylineRuns.filter { it.browseId()?.let(::isArtistId) == true }
            .distinctBy { it.browseId() }
        val artists = if (artistRuns.isNotEmpty()) artistRuns.mapNotNull { it.field("text") }
            else item.field("shortBylineText").field("runs").list()
                .filter { it.field("navigationEndpoint")!=null }.mapNotNull { it.field("text") }
        val album = bylineRuns.firstOrNull { it.browseId()?.startsWith("MPRE") == true }
        val albumId = album.browseId() ?: item.field("menu").nodes("menuNavigationItemRenderer")
            .mapNotNull { it.browseId() }.firstOrNull { it.startsWith("MPRE") }
        buildJsonObject {
            put("type","song"); put("videoId",key); put("title",item.field("title").label())
            put("thumbnail",item.field("thumbnail").field("thumbnails").list().lastOrNull().field("url").str())
            put("artists",JsonArray(artists))
            put("artistIds",JsonArray(artistRuns.mapNotNull { it.browseId()?.let(::JsonPrimitive) }))
            put("album",album.field("text").str())
            put("albumId",albumId)
            clockSeconds(item.field("lengthText").label())?.let { put("duration",it) }
        }
    }
    return JsonArray(items.distinctBy(::identity).take(limit))
}

suspend fun Music.related(id: String, limit: Int): JsonArray =
    parseRelated(tube.watch(id,true),id,limit)

// The "Related" tab of a song: shelves of songs, playlists, artists and more by the artist.
internal suspend fun Music.relatedPage(id: String): String? = tube.watch(id).nodes("tabRenderer")
    .flatMap { it.nodes("browseId") }.mapNotNull { it.str() }.firstOrNull { it.startsWith("MPTR") }

internal fun parseLyrics(data: JsonElement): JsonObject {
    val timed = data.nodes("timedLyricsData").firstOrNull().list()
    val lines = timed.mapNotNull { line ->
        val range = line.field("cueRange")
        val start = range.field("startTimeMilliseconds").str()?.toLongOrNull() ?: return@mapNotNull null
        val end = range.field("endTimeMilliseconds").str()?.toLongOrNull() ?: return@mapNotNull null
        if (end <= start) return@mapNotNull null
        buildJsonObject {
            put("startMs",start); put("endMs",end); put("text",line.field("lyricLine").str().orEmpty())
        }
    }
    val plain = if (timed.isNotEmpty()) timed.joinToString("\n") { it.field("lyricLine").str().orEmpty() }
        else data.nodes("musicDescriptionShelfRenderer").firstOrNull().field("description").label()
    return buildJsonObject {
        when {
            lines.isNotEmpty() && lines.size==timed.size -> {
                put("kind","synced"); put("lines",JsonArray(lines))
            }
            plain.isNotBlank() -> { put("kind","plain"); put("text",plain) }
            else -> put("kind","unavailable")
        }
    }
}

fun JsonObject.lineAt(ms: Long): Int {
    val lines = get("lines").list()
    val found = lines.binarySearch { it.field("startMs").str()!!.toLong().compareTo(ms) }
    val index = if(found >= 0) found else -found-2
    return if(index>=0 && ms < lines[index].field("endMs").str()!!.toLong()) index else -1
}

suspend fun Music.lyrics(id: String): JsonObject {
    val browseId = tube.watch(id).nodes("tabRenderer").flatMap { it.nodes("browseId") }
        .mapNotNull { it.str() }.firstOrNull { it.startsWith("MPLY") }
        ?: return parseLyrics(JsonNull)
    // Timed lines are provided by the mobile Music endpoint.
    val timed = runCatching {
        val response = tube.httpClient.post("https://music.youtube.com/youtubei/v1/browse") {
            contentType(ContentType.Application.Json)
            setBody(buildJsonObject {
                put("browseId",browseId)
                putJsonObject("context") {
                    putJsonObject("client") {
                        put("clientName","ANDROID_MUSIC"); put("clientVersion","7.21.50")
                        put("hl",Region.language); put("gl",Region.country)
                    }
                }
            }.toString())
        }
        response.verify()
        parseLyrics(Json.parseToJsonElement(response.bodyAsText()))
    }.getOrNull()
    if (timed != null && timed["kind"].str()!="unavailable") return timed
    return parseLyrics(browse(browseId))
}

data class Clip(val id: String)

internal fun counterpart(data: JsonElement,id: String): Clip? {
    for (wrapper in data.nodes("playlistPanelVideoWrapperRenderer")) {
        val primary = wrapper.field("primaryRenderer").field("playlistPanelVideoRenderer")
        if (primary.field("videoId").str()!=id) continue
        for (entry in wrapper.field("counterpart").list()) {
            val target = entry.field("counterpartRenderer").field("playlistPanelVideoRenderer")
            val key = target.field("videoId").str() ?: continue
            if (!videoKey.matches(key) || target.nodes("musicVideoType").firstOrNull().str()=="MUSIC_VIDEO_TYPE_ATV") continue
            return Clip(key)
        }
    }
    val first = data.nodes("playlistPanelVideoRenderer").firstOrNull()
    if (first.field("videoId").str()==id && first.nodes("musicVideoType").firstOrNull().str()=="MUSIC_VIDEO_TYPE_OMV")
        return Clip(id)
    return null
}

suspend fun Music.clip(id: String): Clip? {
    val web = webSession()
    return try { counterpart((web?.api ?: tube).watch(id),id) } finally { web?.close() }
}
