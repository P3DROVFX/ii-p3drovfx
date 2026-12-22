import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeClient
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
        // Not HTTP/2: Java's client loses a little of the shared connection with every answer
        // that is not read to its last byte, until pages hang halfway for good.
        engine { protocolVersion = java.net.http.HttpClient.Version.HTTP_1_1 }
        install(ContentNegotiation) { json(Json { encodeDefaults = true; explicitNulls = false }) }
        install(HttpTimeout) { requestTimeoutMillis = 15000; connectTimeoutMillis = 5000 }
    }
    internal val tube = InnerTube(http).apply { locale = Region.locale }
    val resolver by lazy { Resolver(tube,::visitor) }
    private val visiting = Mutex()

    /** The home page brings it, but the first song may be asked for before any page. */
    private suspend fun visitor(renew: Boolean) {
        val had = tube.visitorData
        if (had!=null && !renew) return
        visiting.withLock {
            if (tube.visitorData!=had) return
            if (renew) tube.visitorData = null
            for (budget in longArrayOf(2500,6000)) {
                try { withTimeout(budget) { browse("FEmusic_home") } } catch (_: Exception) { currentCoroutineContext().ensureActive() }
                if (tube.visitorData!=null) break
            }
            if (tube.visitorData==null) tube.visitorData = had
        }
    }

    fun webSession() = WebSession.open(tube)

    suspend fun browse(id: String?, continuation: String? = null, client: InnerTube = tube, params: String? = null): JsonObject {
        val response = client.browse(YouTubeClient.WEB_REMIX, browseId = id, continuation = continuation, params = params)
        response.verify()
        val data = Json.parseToJsonElement(response.bodyAsText()).jsonObject
        if (id == "FEmusic_home") client.visitorData = data["responseContext"].field("visitorData").str()
        return data
    }

    suspend fun search(query: String, limit: Int): JsonArray {
        val response = tube.search(YouTubeClient.WEB_REMIX, query, params = "EgWKAQIIAWoMEA4QChADEAQQCRAF", setLogin = false)
        response.verify()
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
    private val radio = Radio { music.value }
    init { player.relatedFetcher = { id,limit ->
        if (integrations.privateMode) music.value.related(id,limit) else radio.onward(id,limit,player::queued)
    } }
    private val pages = Pages()
    private val feed = Feed()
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
                                  preview: (suspend (List<JsonObject>)->Unit)? = null, onNext: (String?)->Unit = {},
                                  onFilters: (JsonArray)->Unit = {}): List<JsonObject> {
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
            next = nextSections(data)
            onNext(next)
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
        var failure: Throwable? = null
        val primary = runCatching { discovery(rows) }.onFailure { failure = it }.getOrDefault(emptyList())
        val extra = explore.await()
        // Nothing at all: say why instead of answering an empty home.
        if (primary.isEmpty() && extra.isEmpty() && publicRows.isEmpty()) failure?.let { throw it }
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
            // Only an older OAuth login has anything to add, and its helper takes seconds to start.
            // The public home stands without it.
            if (guest || !WebSession.oauth()) null else try {
                remote(JsonObject(req + ("op" to JsonPrimitive("personal"))))
            } catch (e: TimeoutCancellationException) { null } catch (e: CancellationException) { throw e } catch (_: Exception) {
                buildJsonObject { put("error","recommendations_unavailable") }
            }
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
            "account" -> buildJsonObject { put("signedIn",true); put("mode",if (WebSession.oauth()) "both" else "web") }
            "profile" -> profile(session,req["refresh"]==JsonPrimitive(true))
            "feed" -> feed.home(music.value,web,session.owner,req["cursor"].str(),limit) { raw,item ->
                actions.decorate(session.owner,raw,item)
            }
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
                    // A complement: the home does not wait long for it.
                    if (params!=null) emptyList() else withTimeoutOrNull(4000) { runCatching {
                        shelves(music.value.browse("FEmusic_explore"))
                    }.getOrDefault(emptyList()) }.orEmpty()
                }
                var chips = JsonArray(emptyList())
                var token: String? = null
                // `whole` keeps every section already fetched: the feed continues after them.
                val count = if (req["whole"]==JsonPrimitive(true)) 40 else rows
                fun render(parts: List<JsonObject>) = buildJsonObject {
                    put("source","innertubex_web")
                    put("personalized",true)
                    put("filters",chips)
                    put("sections",merge(parts,count,limit))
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
                },onNext={ token=it }) { chips=it }
                validation.await()
                val combined = primary.take(4) + extra.await() + primary.drop(4)
                check(combined.isNotEmpty())
                val next = token?.let { feed.save(session.owner,it,web.visitorData) }
                JsonObject(render(combined) + ("feedCursor" to JsonPrimitive(next)))
            }
            else -> pages.read(web,req,limit,session.owner)
        }
    }

    suspend fun handle(req: JsonObject): JsonObject {
        val op=req["op"].str()
        if (op in Integrations.operations) return buildJsonObject { put("result",integrations.command(op!!,req)) }
        if (op in Sources.operations) return sources.command(req)
        val response=dispatch(req)
        if (op in setOf("home","page","search","album","artist","playlist","library","explore","feed","related","radio","podcast","episode","uploads"))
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
                cache.expire()
                pages.clear()
                if (op=="like") player.liked(req["videoId"].str(),req["enabled"]==JsonPrimitive(true))
            }
            return reply
        }
        if (op == "webLogout" || op == "logout") {
            pages.clear()
            feed.clear()
            cache.clear()
            profileUntil = 0
            profileData = null
            actions.clear()
            integrations.index.clear()
            radio.clear()
            player.forgetAccount()
            val other = op=="logout" && WebSession.oauth()
            WebSession.clear()
            if (!other) return buildJsonObject { putJsonObject("result") { put("signedIn",false) } }
        }
        if (req["guest"] != JsonPrimitive(true) && (op in setOf("home","library","account","profile","playlist","page","feedback","recap") ||
                op=="feed" && req["source"].str()=="home")) {
            val web = try { music.value.webSession() } catch (e: MusicError) {
                // Without a keyring there is no account to use, and a guest needs none. `account`
                // is where the app learns the difference.
                if (op=="account" || req["section"]!=null) throw e
                null
            }
            if (web != null) {
                try {
                    if (req["stale"]==JsonPrimitive(true)) {
                        val saved = cache.last(web.owner,req) ?: throw MusicError("not_cached")
                        return buildJsonObject { put("result",saved) }
                    }
                    val data = cache.load(web.owner,req) { webResult(web,req,limit) }
                    if (op=="feedback") cache.expire()
                    if (op=="home") {
                        // A disk hit must still belong to a valid web session.
                        profile(web,false)
                        player.warm(data)
                    }
                    return buildJsonObject { put("result",data) }
                } finally {
                    web.close()
                }
            }
        }
        if (req["stale"]==JsonPrimitive(true)) {
            val saved = if (op=="home") cache.last("guest",req) else null
            return buildJsonObject { put("result",saved ?: throw MusicError("not_cached")) }
        }
        val result = when {
            op=="account" -> buildJsonObject {
                val oauth = WebSession.oauth()
                put("signedIn",oauth); if (oauth) put("mode","oauth")
            }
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
                if (isSourceId(id)) sources.related(id)
                // The queue: signed in when possible, with the filters of the song's radio.
                else if (req["queue"]==JsonPrimitive(true))
                    radio.read(id,req["filter"].str().orEmpty(),req["more"]==JsonPrimitive(true),limit)
                else music.value.related(id,limit)
            }
            op == "lyrics" -> {
                val id = req["videoId"].str() ?: player.now()
                val res = if (isSourceId(id)) sources.lyrics(id) else music.value.lyrics(id)
                res.also { player.remember(id,it) }
            }
            op == "ping" -> JsonPrimitive("innertubex")
            op == "home" -> cache.load("guest",req) { home(req,limit) }
            op == "feed" && req["source"].str()=="home" ->
                feed.home(music.value,music.value.tube,"guest",req["cursor"].str(),limit) { _,item -> item }
            op == "feed" -> cache.load("public",req) { feed.public(music.value,req,limit) }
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
            var input = System.`in`.bufferedReader()
            val handover = Handover(java.nio.file.Path.of(System.getenv("XDG_RUNTIME_DIR") ?: System.getProperty("java.io.tmpdir")))
            while (true) {
                val line = withContext(Dispatchers.IO) { runCatching { input.readLine() }.getOrNull() }
                if (line == null) {
                    input = withContext(Dispatchers.IO) { handover.next() } ?: break
                    continue
                }
                val req = runCatching { Json.parseToJsonElement(line).jsonObject }.getOrNull()
                val id = req?.get("id") ?: JsonNull
                if (req == null || id !is JsonPrimitive || req["op"]?.let { (it as? JsonPrimitive)?.isString } != true) {
                    println("""{"id":null,"error":"invalid_request"}""")
                    continue
                }
                val op = req["op"].str()!!
                if (op=="detach") {
                    val path = runCatching { handover.open() }.getOrNull()
                    println(buildJsonObject {
                        put("id",id)
                        if (path!=null) putJsonObject("result") { put("socket",path) } else put("error","request_failed")
                    })
                    continue
                }
                if (op=="cancel") {
                    val target = running[req["target"]]
                    target?.cancel()
                    println(buildJsonObject { put("id",id); put("result",target!=null) })
                    continue
                }
                val saved = req["stale"]==JsonPrimitive(true)
                val group = cancelGroup(req,catalog.reads)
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
                        if (saved) work() else when (op) {
                            in controls -> playback.withLock { work() }
                            in Integrations.operations -> social.withLock { work() }
                            in Sources.operations -> sourcesLock.withLock { work() }
                            else -> catalog.run(op) { work() }
                        }
                    } catch (e: Exception) {
                        buildJsonObject { put("error",if (task.isCancelled) "cancelled" else requestError(e)) }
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
