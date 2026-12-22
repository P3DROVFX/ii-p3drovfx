// SPDX-License-Identifier: GPL-3.0
import kotlinx.serialization.json.*

fun JsonElement?.field(key: String) = (this as? JsonObject)?.get(key)
fun JsonElement?.str() = (this as? JsonPrimitive)?.contentOrNull
fun JsonElement?.list() = (this as? JsonArray).orEmpty()

// Walk only to named renderers. Never forward tracking data or raw endpoints to QML.
fun JsonElement?.nodes(name: String): Sequence<JsonElement> = sequence {
    when (val node = this@nodes) {
        is JsonObject -> node[name]?.let { yield(it) }
            ?: node.values.forEach { yieldAll(it.nodes(name)) }
        is JsonArray -> node.forEach { yieldAll(it.nodes(name)) }
        else -> Unit
    }
}

internal fun JsonElement?.label() = field("runs").list()
    .joinToString("") { it.field("text").str().orEmpty() }.trim()

private fun JsonElement?.column() = field("musicResponsiveListItemFlexColumnRenderer").field("text")
internal fun JsonElement?.browseId() = field("navigationEndpoint").field("browseEndpoint").field("browseId").str()
internal fun isArtistId(id: String) = id.startsWith("UC") || id.startsWith("MPLA")

internal fun card(wrapper: JsonElement): JsonObject? {
    val episode = wrapper.field("musicMultiRowListItemRenderer")
    if (episode!=null) {
        val id = episode.field("onTap").field("watchEndpoint").field("videoId").str() ?: return null
        return buildJsonObject {
            put("type","episode"); put("videoId",id); put("title",episode.field("title").label())
            put("browseId",episode.nodes("browseId").mapNotNull { it.str() }.firstOrNull { it.startsWith("MPSP") })
            put("thumbnail",episode.nodes("thumbnails").firstOrNull().list().lastOrNull().field("url").str())
        }
    }
    val item = wrapper.field("musicTwoRowItemRenderer")
        ?: wrapper.field("musicResponsiveListItemRenderer") ?: return null
    val columns = item.field("flexColumns").list()
    val titleNode = item.field("title") ?: columns.firstOrNull().column()
    val title = titleNode.label().ifEmpty { return null }
    val endpoint = item.field("navigationEndpoint") ?: titleNode.nodes("navigationEndpoint").firstOrNull()
    val browse = endpoint.field("browseEndpoint").field("browseId").str()
    val video = item.field("playlistItemData").field("videoId").str()
        ?: endpoint.field("watchEndpoint").field("videoId").str()
        ?: item.field("overlay").nodes("watchEndpoint").firstOrNull().field("videoId").str()
    val kind = when {
        browse?.startsWith("VL") == true -> "playlist"
        browse?.startsWith("MPRE") == true -> "album"
        browse?.startsWith("UC") == true || browse?.startsWith("MPLA") == true -> "artist"
        video != null -> "song"
        else -> return null
    }
    val cover = item.nodes("thumbnails").firstOrNull().list().lastOrNull().field("url").str()
    val details = columns.getOrNull(1).column() ?: item.field("subtitle")
    val runs = details.field("runs").list()
    val detailRuns = if (columns.size > 1) {
        columns.drop(1).flatMap { it.column().field("runs").list() }
    } else runs
    val artists = detailRuns.filter { it.browseId()?.let(::isArtistId) == true }
        .distinctBy { it.browseId() }
    val album = detailRuns.firstOrNull { it.browseId()?.startsWith("MPRE") == true }
    val albumId = album.browseId() ?: if (kind == "song") {
        item.field("menu").nodes("menuNavigationItemRenderer")
            .mapNotNull { it.browseId() }.firstOrNull { it.startsWith("MPRE") }
    } else null
    // Search puts the length in the subtitle; playlists, liked and history in a fixed column.
    val length = (sequenceOf(runs.lastOrNull().field("text").str()) + item.field("fixedColumns").list().asSequence()
        .map { it.field("musicResponsiveListItemFixedColumnRenderer").field("text").label() })
        .filterNotNull().firstOrNull { it.matches(Regex("\\d{1,2}(:\\d{2}){1,2}")) }
    return buildJsonObject {
        put("type",kind)
        put("title",title)
        put("thumbnail",cover)
        put("artists",JsonArray(artists.mapNotNull { it.field("text") }))
        put("artistIds",JsonArray(artists.mapNotNull { it.browseId()?.let(::JsonPrimitive) }))
        when (kind) {
            "song" -> {
                put("videoId", video)
                item.nodes("playlistEditEndpoint").flatMap { it.field("actions").list() }
                    .firstOrNull { it.field("action").str()=="ACTION_REMOVE_VIDEO" }
                    .field("setVideoId").str()?.let { put("setVideoId",it) }
                item.nodes("likeStatus").firstOrNull().str()?.let { put("liked",it=="LIKE") }
                put("album",album.field("text").str())
                put("albumId",albumId)
                put("duration",length?.split(":")?.fold(0) { total, part -> total*60 + part.toInt() })
            }
            "playlist" -> put("playlistId",browse!!.removePrefix("VL"))
            else -> put("browseId",browse)
        }
    }
}

fun identity(item: JsonElement) = item.field("videoId") ?: item.field("playlistId") ?: item.field("browseId")

fun songs(data: JsonObject, limit: Int) = JsonArray(
    data.nodes("musicShelfRenderer").flatMap { it.field("contents").list() }
        .mapNotNull(::card).filter { it["videoId"] != null }.distinctBy(::identity).take(limit).toList()
)

fun shelves(data: JsonObject, decorate: (JsonElement,JsonObject)->JsonObject = { _,item -> item }): List<JsonObject> =
    data.nodes("musicCarouselShelfRenderer").mapNotNull { row ->
        val title = row.field("header").nodes("title").firstOrNull().label()
        val items = row.field("contents").list().mapNotNull { raw -> card(raw)?.let { decorate(raw,it) } }.distinctBy(::identity)
        if (title.isEmpty() || items.isEmpty()) null else buildJsonObject {
            put("title",title)
            put("items",JsonArray(items))
        }
    }.toList()

fun merge(rows: List<JsonElement>, count: Int, limit: Int): JsonArray {
    val titles = mutableSetOf<String>()
    val seen = mutableSetOf<JsonElement>()
    val result = mutableListOf<JsonElement>()
    for (row in rows) {
        val title = row.field("title").str() ?: continue
        if (!titles.add(title.lowercase())) continue
        val items = row.field("items").list().asSequence().filter {
            identity(it)?.let(seen::add) == true
        }.take(limit).toList()
        if (items.isNotEmpty()) result += buildJsonObject {
            put("title", title)
            put("items", JsonArray(items))
        }
        if (result.size == count) break
    }
    return JsonArray(result)
}
