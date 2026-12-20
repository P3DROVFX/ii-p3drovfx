import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeClient
import com.metrolist.innertubex.models.YouTubeLocale
import io.ktor.client.HttpClient
import io.ktor.client.engine.java.Java
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.statement.bodyAsText
import io.ktor.serialization.kotlinx.json.json
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.*

class Music : AutoCloseable {
    private val http = HttpClient(Java) {
        install(ContentNegotiation) { json(Json { encodeDefaults = true; explicitNulls = false }) }
        install(HttpTimeout) { requestTimeoutMillis = 15000; connectTimeoutMillis = 5000 }
    }
    internal val tube = InnerTube(http).apply { locale = YouTubeLocale("BR","pt") }
    val resolver by lazy { Resolver(tube) }

    fun webSession() = WebSession.open(tube)

    suspend fun browse(id: String?, continuation: String? = null, client: InnerTube = tube, params: String? = null): JsonObject {
        val response = client.browse(YouTubeClient.WEB_REMIX, browseId = id, continuation = continuation, params = params)
        check(response.status.value == 200)
        val data = Json.parseToJsonElement(response.bodyAsText()).jsonObject
        if (id == "FEmusic_home") client.visitorData = data["responseContext"].field("visitorData").str()
        return data
    }

    suspend fun search(query: String, limit: Int): JsonArray {
        val response = tube.search(YouTubeClient.WEB_REMIX, query, params = "EgWKAQIIAWoMEA4QChADEAQQCRAF", setLogin = false)
        check(response.status.value == 200)
        return songs(Json.parseToJsonElement(response.bodyAsText()).jsonObject,limit)
    }

    override fun close() {
        tube.close()
        http.close()
    }
}

internal val remoteChanges = setOf("like","saveAlbum","savePlaylist","subscribe","playlistCreate","playlistEdit",
    "playlistDelete","playlistAdd","playlistRemove")

private class Backend(private val args: Array<String>) : AutoCloseable {
    private val music = lazy { Music() }
    private val integrations = Integrations("--silent" in args,"--settings" in args)
    private val sources = Sources(args.first())
    private val player = Player("--silent" in args,args.first(),integrations,sources) { music.value }
    private val pages = Pages()
    private val cache = PageCache()
    private var profileOwner = ""
    private var profileUntil = 0L
    private var profileData: JsonObject? = null

    private val profileLock = Mutex()
    private suspend fun profile(session: WebSession.Session, refresh: Boolean): JsonObject = profileLock.withLock {
        if (!refresh && session.owner==profileOwner && System.nanoTime()<profileUntil) return profileData!!
        profileData = null
        profileUntil = 0
        session.api.profile().also {
            profileData = it
            profileOwner = session.owner
            profileUntil = System.nanoTime()+60_000_000_000L
        }
    }
    private val actions = HomeActions()
    private val changes = remoteChanges

    private suspend fun remote(req: JsonObject): JsonObject =
        Bridge(args.first(), true).use { it.send(req) }

    private suspend fun discovery(rows: Int, session: WebSession.Session? = null, params: String? = null,
                                  preview: (suspend (List<JsonObject>)->Unit)? = null, onFilters: (JsonArray)->Unit = {}): List<JsonObject> {
        val result = mutableListOf<JsonObject>()
        var next: String? = null
        repeat(4) {
            val id = if (next == null) "FEmusic_home" else null
            val data = music.value.browse(id,next,session?.api ?: music.value.tube, if (id!=null) params else null)
            if (id!=null) onFilters(filters(data))
            result += shelves(data) { raw,item ->
                if (session==null) item else actions.decorate(session.owner,raw,item)
            }
            if (id!=null && result.isNotEmpty()) preview?.invoke(result)
            val section = data.nodes("sectionListContinuation").firstOrNull()
                ?: data.nodes("sectionListRenderer").firstOrNull()
            next = section.field("continuations").nodes("nextContinuationData")
                .firstOrNull().field("continuation").str()
            if (next == null || result.size >= rows) return result
        }
        return result
    }

    // Cache only public, normalized cards. Account data always comes from the current session.
    private var publicRows: List<JsonObject> = emptyList()
    private var expiresAt = 0L
    private var cachedCount = 0

    private suspend fun publicFeed(rows: Int, refresh: Boolean): List<JsonObject> = coroutineScope {
        if (!refresh && rows <= cachedCount && System.nanoTime() < expiresAt) {
            return@coroutineScope publicRows
        }
        val explore = async { runCatching { shelves(music.value.browse("FEmusic_explore")) }.getOrDefault(emptyList()) }
        val primary = runCatching { discovery(rows) }.getOrDefault(emptyList())
        val extra = explore.await()
        val feed = primary.take(2) + extra + primary.drop(2)
        if (primary.isNotEmpty() && extra.isNotEmpty()) {
            publicRows = feed
            cachedCount = rows
            expiresAt = System.nanoTime() + 120_000_000_000L
        }
        feed.ifEmpty { publicRows }
    }

    private suspend fun home(req: JsonObject, limit: Int): JsonObject = coroutineScope {
        val rows = req["rows"]?.jsonPrimitive?.int ?: 8
        require(rows in 1..20)
        val guest = req["guest"] == JsonPrimitive(true)
        val personal = async {
            if (guest) null else remote(JsonObject(req + ("op" to JsonPrimitive("personal"))))
        }
        val feed = publicFeed(rows, req["refresh"] == JsonPrimitive(true))
        val privateReply = personal.await()
        val picks = privateReply.field("result").field("sections").list()
        val warning = privateReply.field("error") ?: privateReply.field("result").field("warning")
        val sections = merge(picks + feed, rows, limit)
        check(sections.isNotEmpty())
        buildJsonObject {
            put("source", if (picks.isEmpty()) "innertubex" else "innertubex_library_radio")
            put("personalized", picks.isNotEmpty())
            put("sections",sections)
            if (warning != null) put("warning",warning)
            if (feed.isEmpty()) put("partial",true)
        }
    }

    private suspend fun webResult(session: WebSession.Session, req: JsonObject, limit: Int): JsonElement {
        val web = session.api
        return when (req["op"].str()) {
            "account" -> buildJsonObject { put("signedIn",true); put("mode","web") }
            "profile" -> profile(session,req["refresh"]==JsonPrimitive(true))
            "feedback" -> actions.submit(session,requireNotNull(req["feedbackId"].str()))
            "recap" -> {
                profile(session,false)
                val data = music.value.browse("FEmusic_listening_review",client=web)
                val sections = merge(shelves(data),20,limit)
                val items = data.nodes("musicTwoRowItemRenderer").mapNotNull {
                    card(buildJsonObject { put("musicTwoRowItemRenderer",it) })
                }.distinctBy(::identity).take(limit).toList()
                buildJsonObject {
                    put("available",items.isNotEmpty() || sections.isNotEmpty())
                    put("items",JsonArray(items)); put("sections",sections)
                }
            }
            "home" -> coroutineScope {
                val rows = req["rows"]?.jsonPrimitive?.int ?: 8
                require(rows in 1..20)
                val params = req["filter"].str()?.takeIf { it.isNotBlank() }
                require(params==null || params.length<=4096)
                val validation = async { profile(session,req["refresh"]==JsonPrimitive(true)) }
                val extra = async {
                    if (params!=null) emptyList() else runCatching {
                        shelves(music.value.browse("FEmusic_explore"))
                    }.getOrDefault(emptyList())
                }
                var chips = JsonArray(emptyList())
                fun render(parts: List<JsonObject>) = buildJsonObject {
                    put("source","innertubex_web")
                    put("personalized",true)
                    put("filters",chips)
                    put("sections",merge(parts,rows,limit))
                }
                val primary = discovery(rows,session,params,preview = { parts ->
                    validation.await()
                    val first = render(parts)
                    player.warm(first)
                    if (req["progressive"]==JsonPrimitive(true)) {
                        println(buildJsonObject {
                            put("event","homePreview"); put("id",req.getValue("id")); put("result",first)
                        })
                    }
                }) { chips=it }
                validation.await()
                val combined = primary.take(4) + extra.await() + primary.drop(4)
                check(combined.isNotEmpty())
                render(combined)
            }
            else -> pages.read(web,req,limit,session.owner)
        }
    }

    suspend fun handle(req: JsonObject): JsonObject {
        val op=req["op"].str()
        if (op in Integrations.operations) return buildJsonObject { put("result",integrations.command(op!!,req)) }
        if (op in Sources.operations) return sources.command(req)
        val response=dispatch(req)
        if (op in setOf("home","page","search","album","artist","playlist","library","explore","related","radio","podcast","episode","uploads"))
            integrations.index.collect(response["result"])
        return response
    }

    private suspend fun dispatch(req: JsonObject): JsonObject {
        val op = req["op"].str() ?: throw IllegalArgumentException()
        val limit = req["limit"]?.jsonPrimitive?.int ?: 20
        require(limit in 1..50)
        if (op == "login" || op == "poll") {
            return buildJsonObject { put("error","use_login_script") }
        }
        require(!op.startsWith("_"))
        if (op in changes) {
            val targetId = req["videoId"].str()
            if (op == "like" && targetId != null && isSourceId(targetId)) {
                val enabled = req["enabled"] == JsonPrimitive(true)
                val reply = sources.setLike(targetId, enabled)
                if ("result" in reply) player.liked(targetId, enabled)
                return reply
            }
            require(req["guest"]!=JsonPrimitive(true))
            val reply = remote(req)
            if ("result" in reply) {
                cache.clear()
                pages.clear()
                if (op=="like") player.liked(req["videoId"].str(),req["enabled"]==JsonPrimitive(true))
            }
            return reply
        }
        if (op == "webLogout" || op == "logout") {
            pages.clear()
            cache.clear()
            profileUntil = 0
            profileData = null
            actions.clear()
            integrations.index.clear()
            player.forgetAccount()
            WebSession.clear()
            if (op == "webLogout") return buildJsonObject { put("result",JsonPrimitive(true)) }
        }
        if (req["guest"] != JsonPrimitive(true) && op in setOf("home","library","account","profile","playlist","page","feedback","recap")) {
            val web = music.value.webSession()
            if (web != null) {
                try {
                    val data = cache.load(web.owner,req) { webResult(web,req,limit) }
                    if (op=="feedback") cache.clear()
                    if (op=="home") {
                        // A disk hit must still belong to a valid web session.
                        profile(web,false)
                        player.warm(data)
                    }
                    return buildJsonObject { put("result",data) }
                } catch (e: CancellationException) { throw e } catch (e: IllegalStateException) {
                    return buildJsonObject { put("error","web_session_unavailable") }
                } finally {
                    web.close()
                }
            }
        }
        val result = when {
            op in Player.controls -> player.handle(req)
            op in setOf("feedback","recap") || (op=="home" && !req["filter"].str().isNullOrBlank()) ->
                throw MusicError("web_login_required")
            op=="downloads" -> buildJsonObject { put("available",false); put("reason","offline_unsupported") }
            op=="releases" -> cache.load("public",req) { pages.read(music.value.tube,req,limit,"guest") }
            op=="album" || op=="artist" -> cache.load("public",req) {
                val response = remote(req)
                response["result"] ?: throw MusicError(response["error"].str() ?: "request_failed")
            }
            op == "page" -> {
                if ("playlistId" !in req) throw MusicError("web_login_required")
                pages.read(music.value.tube,req,limit,"guest")
            }
            op == "related" -> {
                val id = req["videoId"].str() ?: player.now()
                if (isSourceId(id)) sources.related(id) else music.value.related(id,limit)
            }
            op == "lyrics" -> {
                val id = req["videoId"].str() ?: player.now()
                val res = if (isSourceId(id)) sources.lyrics(id) else music.value.lyrics(id)
                res.also { player.remember(id,it) }
            }
            op == "ping" -> JsonPrimitive("innertubex")
            op == "home" -> home(req,limit)
            op == "explore" -> cache.load("public",req) { merge(shelves(music.value.browse("FEmusic_explore")),20,limit) }
            op == "search" && (req["filter"].str() ?: "songs") == "songs" -> {
                val query = req["query"].str()?.trim().orEmpty()
                require(query.length in 1..300)
                music.value.search(query,limit)
            }
            else -> return remote(req)
        }
        return buildJsonObject { put("result",result) }
    }

    override fun close() {
        player.close()
        sources.close()
        integrations.close()
        if (music.isInitialized()) music.value.close()
    }
}

fun main(args: Array<String>) = runBlocking {
    val backend = Backend(args)
    val catalog = Catalog()
    val running = mutableMapOf<JsonPrimitive,Job>()
    val latest = mutableMapOf<String,Job>()
    val playback = Mutex()
    val social = Mutex()
    val sourcesLock = Mutex()
    val controls = Player.controls + "ping"
    val backlog = kotlinx.coroutines.sync.Semaphore(16)
    try {
        coroutineScope {
            val input = System.`in`.bufferedReader()
            while (true) {
                val line = withContext(Dispatchers.IO) { input.readLine() } ?: break
                val req = runCatching { Json.parseToJsonElement(line).jsonObject }.getOrNull()
                val id = req?.get("id") ?: JsonNull
                if (req == null || id !is JsonPrimitive || req["op"]?.let { (it as? JsonPrimitive)?.isString } != true) {
                    println("""{"id":null,"error":"invalid_request"}""")
                    continue
                }
                val op = req["op"].str()!!
                if (op=="cancel") {
                    val target = running[req["target"]]
                    target?.cancel()
                    println(buildJsonObject { put("id",id); put("result",target!=null) })
                    continue
                }
                val group = req["scope"].str()?.takeIf { op in catalog.reads && it.length in 1..80 }
                    ?: when {
                        id.isString -> null
                        op=="search" -> "search:" + (req["filter"].str() ?: "songs")
                        op=="home" -> "home"
                        else -> null
                    }
                group?.let { latest[it]?.cancel() }
                if (!backlog.tryAcquire()) {
                    println(buildJsonObject { put("id",id); put("error","busy") })
                    continue
                }
                launch(start = CoroutineStart.UNDISPATCHED) {
                    val task = coroutineContext.job
                    if (op in catalog.reads) running[id] = task
                    if (group!=null) latest[group] = task
                    val response = try {
                        suspend fun work() = withContext(Dispatchers.IO) { backend.handle(req) }
                        when (op) {
                            in controls -> playback.withLock { work() }
                            in Integrations.operations -> social.withLock { work() }
                            in Sources.operations -> sourcesLock.withLock { work() }
                            else -> catalog.run(op) { work() }
                        }
                    } catch (e: CancellationException) {
                        buildJsonObject { put("error",if (task.isCancelled) "cancelled" else "request_failed") }
                    } catch (e: MusicError) {
                        buildJsonObject { put("error",e.code) }
                    } catch (_: IllegalArgumentException) {
                        buildJsonObject { put("error","invalid_request") }
                    } catch (_: Exception) {
                        buildJsonObject { put("error","request_failed") }
                    }
                    println(JsonObject(response + ("id" to id)))
                    running.remove(id,task)
                    if (group!=null) latest.remove(group,task)
                    backlog.release()
                }
            }
        }
    } finally {
        backend.close()
    }
}
