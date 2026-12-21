// SPDX-License-Identifier: GPL-3.0
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.nio.ByteBuffer
import java.nio.channels.Channels
import java.nio.channels.SocketChannel
import java.nio.file.Files
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.*

/** A dedicated mpv only while a track is active. No signed URL in argv, stdout or files. */
private class AudioSession(private val silent: Boolean) : AutoCloseable {
    private val dir = Files.createTempDirectory("ii-mpv-")
    private val socket = dir.resolve("audio")
    private var process: Process? = null
    private val channel = SocketChannel.open(StandardProtocolFamily.UNIX)

    suspend fun open() {
        val args = mutableListOf("mpv","--no-config","--idle=yes","--no-video","--no-terminal",
            "--audio-display=no","--ytdl=no","--cache-secs=12","--demuxer-max-bytes=2MiB",
            "--demuxer-max-back-bytes=512KiB","--input-ipc-server=$socket","--input-ipc-client=fd://0",
            // The audio stream's identity in PipeWire: its own app id (stream-restore and
            // EasyEffects' app list see "ii Music", not any mpv) and a fixed media name
            // (by default mpv names the stream after the signed stream URL).
            // Keep feeding silence on pause so PipeWire doesn't suspend EasyEffects' sink
            // immediately and chop off reverb/delay tails.
            "--audio-client-name=ii-music","--force-media-title=ii Music","--audio-stream-silence=yes")
        if (silent) args.addAll(listOf("--ao=null","--vo=null"))
        val proc = ProcessBuilder(args).redirectOutput(ProcessBuilder.Redirect.DISCARD)
            .redirectError(ProcessBuilder.Redirect.DISCARD).start()
        process = proc
        withTimeout(5000) {
            while (!Files.exists(socket)) {
                check(proc.isAlive)
                delay(20)
            }
        }
        channel.connect(UnixDomainSocketAddress.of(socket))
        Files.deleteIfExists(socket)
    }

    @Synchronized fun command(vararg params: JsonPrimitive) {
        val line = buildJsonObject { put("command", JsonArray(params.toList())); if(params.first().content=="video-add") put("request_id",42) }.toString()
        val bytes = ByteBuffer.wrap((line+"\n").toByteArray())
        while (bytes.hasRemaining()) channel.write(bytes)
    }

    fun set(key: String, value: JsonPrimitive) = command(JsonPrimitive("set_property"),JsonPrimitive(key),value)

    fun read(callback: (JsonObject) -> Unit) {
        Channels.newInputStream(channel).bufferedReader().forEachLine { line ->
            callback(Json.parseToJsonElement(line).jsonObject)
        }
    }

    override fun close() {
        channel.close()
        process?.let {
            it.outputStream.close()
            if (!it.waitFor(500,TimeUnit.MILLISECONDS)) it.destroyForcibly()
        }
        Files.deleteIfExists(socket)
        Files.deleteIfExists(dir)
    }
}

internal class Player(private val silent: Boolean, private val worker: String = "", private val integrations: Integrations?=null, private val sources: Sources?=null, private val music: () -> Music) : AutoCloseable {
    private val scope = CoroutineScope(SupervisorJob()+Dispatchers.IO)
    private val queue = TrackQueue()
    private val streams = Streams(scope,music)
    private var reader: Job? = null
    private var audio: AudioSession? = null
    private var started = false
    private var warmed = false

    suspend fun warm(home: JsonElement) = commands.withLock {
        if (warmed || synchronized(this) { current!=null } || System.getenv("II_MUSIC_PRELOAD")=="0") return@withLock
        val id = home.field("sections").list().asSequence().flatMap { it.field("items").list() }
            .firstOrNull { it.field("type").str()=="song" }?.field("videoId").str() ?: return@withLock
        warmed = true
        streams.prepare(id)
    }

    private fun prepareNext() {
        if (queue.repeatMode == "all" && windowHead && queue.size > 0 && queue.index == queue.size - 1) return
        val next = queue.nextId ?: return
        if (System.getenv("II_MUSIC_PRELOAD")!="0" && isYtId(next) && synchronized(this) { loaded && current!=null && uploadId==null && !isSourceTrack })
            streams.prepare(next)
    }
    private val commands = Mutex()
    private var generation = 0L
    private var job: Job? = null
    private var clipJob: Job? = null
    private var clip: Clip? = null
    private var video = false
    private var liked: Boolean? = null
    private var history = HistoryProgress()
    private var syncHistory = false
    private var uploadId: String? = null
    private var isSourceTrack = false
    private var sourceFormat: String? = null
    private var reportSource = false
    private var lastReportPos = -1.0
    private var pendingSeek: Double? = null
    private var windowHead = false
    private val recommendations = ArrayDeque<JsonObject>()
    private val localPlay = LocalPlayTracker()
    internal var eventSink: (JsonObject) -> Unit = { println(it) }
    internal var relatedFetcher: suspend (String, Int) -> JsonArray = { id, limit -> music().related(id, limit) }
    internal var sourceReporter: (String, String, Double, Boolean) -> Unit = { id, ev, pos, paused ->
        sources?.reportPlayback(id, ev, pos, paused)
    }

    private fun emit(msg: JsonObject) = eventSink(msg)
    private fun emitAdvanced(index: Int, track: JsonObject? = null) {
        emit(buildJsonObject {
            put("event", "advanced")
            put("index", index)
            if (track != null) put("track", track)
        })
    }

    @Synchronized fun liked(id: String?, value: Boolean) {
        if (current==id) liked=value
    }

    @Synchronized fun forgetAccount() {
        streams.clear()
        liked=null
        syncHistory=false
        history=HistoryProgress()
        localPlay.reset()
        uploadId=null
    }

    private fun observeHistory() {
        val id = current ?: return
        if (isSourceTrack) {
            if (id.startsWith("local:")) {
                localPlay.onPosition(
                    id = id,
                    isSourceTrack = true,
                    position = position.str()?.toDoubleOrNull(),
                    duration = duration.str()?.toDoubleOrNull(),
                    loaded = loaded,
                    paused = paused,
                    privateMode = integrations?.privateMode == true,
                    history = history,
                    report = sourceReporter,
                    emit = ::emit,
                )
                return
            }
            if (reportSource && loaded && !paused) {
                val pos = position.str()?.toDoubleOrNull() ?: return
                if (lastReportPos < 0 || kotlin.math.abs(pos - lastReportPos) >= 10.0) {
                    lastReportPos = pos
                    sourceReporter(id, "progress", pos, false)
                }
            }
            return
        }
        if (integrations?.privateMode==true || !syncHistory || paused || !loaded || uploadId==id) return
        if (!history.observe(position.str()?.toDoubleOrNull(), duration.str()?.toDoubleOrNull())) return
        scope.launch {
            val accepted = runCatching { recordPlay(worker,id) }.getOrDefault(false)
            println(buildJsonObject { put("event","history"); put("videoId",id); put("accepted",accepted) })
        }
    }

    private var lyrics: JsonObject? = null

    @Synchronized fun now() = current ?: throw MusicError("no_track")
    @Synchronized fun remember(id: String, result: JsonObject) {
        if (current == id) lyrics = result
    }

    private fun isValidRecommendation(candidate: JsonObject): Boolean {
        val vid = candidate["videoId"].str() ?: return false
        return isYtId(vid) && candidate["available"] != JsonPrimitive(false) && !queue.contains(vid)
    }

    private fun nextRecommendation(): JsonObject? {
        while (recommendations.isNotEmpty()) {
            val candidate = recommendations.removeFirst()
            if (isValidRecommendation(candidate)) {
                return candidate
            }
        }
        return null
    }

    private suspend fun playRecommendation(next: JsonObject) {
        queue.insert(next["videoId"].str()!!, false)
        val id = queue.select(queue.size - 1)
        emitAdvanced(queue.index, next)
        play(id, false)
    }

    internal suspend fun advance(automatic: Boolean) {
        if (automatic && queue.repeatMode == "all" && windowHead && queue.size > 0 && queue.index == queue.size - 1) {
            val finishedIndex = queue.index
            val finishedId = queue.current
            stop()
            emit(buildJsonObject {
                put("event", "rewindowRequested")
                put("targetGlobalIndex", 0)
                put("index", finishedIndex)
                if (finishedId != null) put("videoId", finishedId)
            })
            return
        }
        val target = queue.nextTarget(automatic)
        if (target != null) {
            val id = queue.select(target)
            if (automatic) emitAdvanced(queue.index)
            play(id, !automatic)
        } else if (queue.autoplay && queue.current != null && isYtId(queue.current!!) && queue.size < 2000) {
            val queuedNext = nextRecommendation()
            if (queuedNext != null) {
                playRecommendation(queuedNext)
                return
            }
            val seed = queue.current!!
            stop()
            val revision = generation
            scope.launch {
                val tracks = runCatching { relatedFetcher(seed, 25) }.getOrNull()
                commands.withLock {
                    if (revision != generation || queue.current != seed) return@withLock
                    if (!queue.autoplay || queue.size >= 2000) {
                        emit(buildJsonObject { put("event", "ended") })
                        return@withLock
                    }
                    if (queue.index + 1 < queue.size) {
                        advance(true)
                        return@withLock
                    }
                    val next = nextRecommendation() ?: tracks?.asSequence()
                        ?.mapNotNull { it as? JsonObject }
                        ?.firstOrNull(::isValidRecommendation)
                    if (next == null) {
                        emit(buildJsonObject { put("event", "ended") })
                    } else {
                        playRecommendation(next)
                    }
                }
            }
        } else {
            stop()
            if (automatic) emit(buildJsonObject { put("event", "ended") })
        }
    }

    private fun toggleVideo(enable: Boolean) {
        val session = active ?: throw MusicError("no_track")
        if (!loaded) throw MusicError("not_loaded")
        if (!enable) {
            clipJob?.cancel()
            clipJob = null
            if (clip!=null) session.command(JsonPrimitive("video-remove"))
            session.set("vid",JsonPrimitive("no"))
            video=false
            clip=null
            return
        }
        if (clip!=null || clipJob?.isActive==true) return
        val id=now()
        clipJob=scope.launch {
            try {
                val match = music().clip(id) ?: throw MusicError("no_video")
                val url = music().resolver.videoUrl(match.id,worker)
                synchronized(this@Player) {
                    ensureActive()
                    if (active !== session) return@launch
                    clip=match
                    session.command(JsonPrimitive("video-add"),JsonPrimitive(url),JsonPrimitive("select"))
                }
                delay(20000)
                synchronized(this@Player) {
                    if (active===session && clip===match && !video) {
                        toggleVideo(false)
                        println("""{"event":"video_unavailable"}""")
                    }
                }
            } catch (_: Exception) {
                if (isActive && active===session) println("""{"event":"video_unavailable"}""")
            }
        }
    }

    @Volatile private var active: AudioSession? = null
    private var current: String? = null
    private var volume = 100.0
    private var paused = false
    private var position: JsonElement = JsonNull
    private var duration: JsonElement = JsonNull
    private var title: String? = null
    private var loaded = false

    private fun clear() {
        val prevId = current
        val prevReport = reportSource
        val prevPos = position.str()?.toDoubleOrNull() ?: 0.0
        if (prevReport && prevId != null) {
            sourceReporter(prevId, "stop", prevPos, paused)
        }
        integrations?.end()
        clipJob?.cancel()
        clipJob = null
        clip = null
        video = false
        lyrics = null
        liked = null
        history = HistoryProgress()
        localPlay.reset()
        active = null
        current = null
        isSourceTrack = false
        sourceFormat = null
        reportSource = false
        lastReportPos = -1.0
        pendingSeek = null
        loaded = false
        started = false
        position = JsonNull
        duration = JsonNull
        title = null
        paused = false
    }

    private suspend fun stop(reuse: Boolean = false) {
        val previous = synchronized(this) {
            generation++
            job?.cancel()
            clear()
            job.also { job = null }
        }
        previous?.join()
        if (!reuse) streams.cancel()
        val session = audio ?: return
        if (reuse && reader?.isActive==true && runCatching {
            session.command(JsonPrimitive("stop"))
        }.isSuccess) return
        audio=null
        session.close()
        reader?.join()
        reader=null
    }

    // The reader lives as long as mpv. Ignore trailing events of the previous file.
    private suspend fun openSession(): AudioSession {
        audio?.let { return it }
        val session = AudioSession(silent)
        try {
            session.open()
            currentCoroutineContext().ensureActive()
            audio=session
            reader=scope.launch {
                try {
                    session.read { event(session,it) }
                } catch (_: Exception) {
                    // The socket also closes on stop.
                } finally {
                    synchronized(this@Player) {
                        if (active===session) {
                            clear()
                            playError("player_stopped")
                        }
                    }
                }
            }
            listOf("time-pos","duration","width").forEachIndexed { i, name ->
                session.command(JsonPrimitive("observe_property"),JsonPrimitive(i),JsonPrimitive(name))
            }
            return session
        } catch (e: Exception) {
            session.close()
            audio=null
            throw e
        }
    }

    @Synchronized private fun event(session: AudioSession, msg: JsonObject) {
        if (active !== session) return
        if (msg["event"].str()=="start-file") started=true
        if (!started) return
        if (msg["request_id"].str()=="42" && clip!=null) {
            if (msg["error"].str()!="success") {
                clip=null
                println("""{"event":"video_unavailable"}""")
            }
        }
        when (msg["event"].str()) {
            "file-loaded" -> {
                loaded = true
                val seekTo = pendingSeek
                pendingSeek = null
                if (seekTo != null && seekTo > 0.0) {
                    position = JsonPrimitive(seekTo)
                    history.interrupt()
                    integrations?.interrupt(paused, seekTo)
                    runCatching {
                        session.command(JsonPrimitive("seek"), JsonPrimitive(seekTo), JsonPrimitive("absolute"))
                    }
                }
                scope.launch { commands.withLock { prepareNext() } }
                localPlay.onLoaded(
                    id = current,
                    isSourceTrack = isSourceTrack,
                    paused = paused,
                    privateMode = integrations?.privateMode == true,
                    report = sourceReporter,
                )
                emit(buildJsonObject { put("event", "loaded") })
            }
            "property-change" -> when (msg["name"].str()) {
                "width" -> if (clip!=null && !video && (msg["data"].str()?.toIntOrNull() ?: 0)>0) {
                    video=true
                    println("""{"event":"video_loaded"}""")
                }
                "time-pos" -> {
                    position = msg["data"] ?: JsonNull
                    if (loaded) integrations?.observe(position.str()?.toDoubleOrNull(),duration.str()?.toDoubleOrNull(),paused)
                    observeHistory()
                }
                "duration" -> duration = msg["data"] ?: JsonNull
            }
            "end-file" -> if (msg["reason"].str() != "redirect") {
                if (msg["reason"].str()=="stop") return
                val fileError = msg["file_error"].str().orEmpty()
                if (msg["reason"].str()=="error") streams.invalidate(current)
                clear()
                val revision = generation
                if (msg["reason"].str() == "eof") scope.launch {
                    commands.withLock { if (generation==revision) advance(true) }
                }
                else scope.launch {
                    commands.withLock {
                        if (generation==revision) {
                            stop()
                            playError("stream_failed", fileError)
                        }
                    }
                }
            }
        }
    }

    private suspend fun play(id: String, selected: Boolean=true, startPosition: Double? = null) {
        require(isPlayableId(id))
        stop(reuse=true)
        synchronized(this) { pendingSeek = startPosition }
        if (isSourceId(id)) {
            playSource(id, selected)
            return
        }
        synchronized(this) { current = id }
        val upload = uploadId==id
        val revision = generation
        job = scope.launch {
            try {
                val (session,stream) = coroutineScope {
                    val opening = async { openSession() }
                    val resolved = if (upload) {
                        streams.cancel()
                        val web = music().webSession() ?: throw MusicError("web_login_required")
                        web.use { Resolver(it.api).resolve(id,uploaded=true) }
                    } else streams.get(id)
                    opening.await() to resolved
                }
                ensureActive()
                check(stream.audioUrl.startsWith("https://"))
                synchronized(this@Player) {
                    ensureActive()
                    active = session
                    val meta=stream.mediaMetadata
                    title = meta?.title
                    integrations?.begin(TrackInfo(id,title.orEmpty(),meta?.author.orEmpty().removeSuffix(" - Topic"),
                        cover=meta?.thumbnails?.lastOrNull()?.url.orEmpty(),seconds=meta?.durationSeconds?.toDouble(),
                        kind=if (upload) "upload" else "song"),selected)
                    session.set("volume",JsonPrimitive(volume))
                    session.set("pause",JsonPrimitive(paused))
                    session.set("vid",JsonPrimitive("no"))
                    fun header(name: String) = stream.headers.entries.firstOrNull { it.key.equals(name,true) }?.value.orEmpty()
                    session.set("http-header-fields",JsonPrimitive(""))
                    session.set("user-agent",JsonPrimitive(header("User-Agent")))
                    session.set("referrer",JsonPrimitive(header("Referer")))
                    session.command(JsonPrimitive("loadfile"), JsonPrimitive(stream.audioUrl))
                }
            } catch (e: Exception) {
                if (isActive) scope.launch {
                    commands.withLock {
                        if (generation==revision) {
                            streams.invalidate(id)
                            stop()
                            playError(failureCode(e))
                        }
                    }
                }
            }
        }
    }

    private suspend fun playSource(id: String, selected: Boolean=true) {
        val src = sources ?: throw MusicError("sources_unavailable")
        synchronized(this) {
            current = id
            isSourceTrack = true
            uploadId = null
        }
        val revision = generation
        job = scope.launch {
            try {
                val (session, stream) = coroutineScope {
                    val opening = async { openSession() }
                    val resolved = src.resolvePlay(id)
                    opening.await() to resolved
                }
                ensureActive()
                check(stream.isLocal || stream.url.startsWith("http://") || stream.url.startsWith("https://"))
                synchronized(this@Player) {
                    ensureActive()
                    active = session
                    title = stream.title
                    liked = stream.liked
                    sourceFormat = stream.format.ifBlank { null }
                    reportSource = stream.report && !stream.isLocal
                    lastReportPos = 0.0
                    integrations?.begin(
                        TrackInfo(
                            id,
                            stream.title,
                            stream.artist,
                            stream.album,
                            stream.cover,
                            stream.durationSeconds,
                            kind = if (stream.isLocal) "local" else "jellyfin"
                        ),
                        selected
                    )
                    session.set("volume", JsonPrimitive(volume))
                    session.set("pause", JsonPrimitive(paused))
                    session.set("vid", JsonPrimitive("no"))
                    session.set("user-agent", JsonPrimitive("ii-Music/1.0"))
                    session.set("referrer", JsonPrimitive(""))
                    // Pass Jellyfin auth token strictly over mpv IPC socket, never argv.
                    val hdr = stream.headers.entries.joinToString(",") { "${it.key}: ${it.value}" }
                    session.set("http-header-fields", JsonPrimitive(hdr))
                    session.command(JsonPrimitive("loadfile"), JsonPrimitive(stream.url))
                    if (reportSource) {
                        sourceReporter(id, "start", 0.0, paused)
                    }
                }
            } catch (e: Exception) {
                if (isActive) scope.launch {
                    commands.withLock {
                        if (generation == revision) {
                            stop()
                            playError(failureCode(e))
                        }
                    }
                }
            }
        }
    }

    suspend fun handle(req: JsonObject): JsonObject = commands.withLock { execute(req) }

    private suspend fun execute(req: JsonObject): JsonObject {
        fun index(key:String) = req[key]?.jsonPrimitive?.intOrNull ?: throw IllegalArgumentException()
        fun optionalFlag(key: String, default: Boolean): Boolean = req[key]?.let {
            require(it == JsonPrimitive(true) || it == JsonPrimitive(false))
            it.jsonPrimitive.boolean
        } ?: default
        when (val operation = req["op"].str()) {
            "historySync" -> {
                val enabled = req["enabled"]
                require(enabled==JsonPrimitive(true) || enabled==JsonPrimitive(false))
                return synchronized(this) {
                    syncHistory=enabled==JsonPrimitive(true)
                    history.interrupt()
                    buildJsonObject { put("enabled",syncHistory) }
                }
            }
            "trackMetadata" -> {
                integrations?.metadata(TrackInfo.parse(req))
                return buildJsonObject { put("accepted",true) }
            }
            "queue" -> return queue.state()
            "queueSet" -> {
                val nextWindowHead = optionalFlag("hasWindowHead", false)
                queue.replace(req["ids"].list().map { it.str().orEmpty() },if ("index" in req) index("index") else 0)
                recommendations.clear()
                windowHead = nextWindowHead
                uploadId=null
                play(queue.current!!)
            }
            "queueInsert" -> queue.insert(req["videoId"].str().orEmpty(),req["next"]==JsonPrimitive(true))
            "queueMove" -> queue.move(index("from"),index("to"))
            "queueReorder" -> {
                val arr = req["order"] as? JsonArray ?: throw IllegalArgumentException()
                val order = arr.map { it.jsonPrimitive.intOrNull ?: throw IllegalArgumentException() }
                queue.reorder(order)
            }
            "queueRestore" -> {
                val arr = req["ids"] as? JsonArray ?: throw IllegalArgumentException()
                val ids = arr.map { it.str().orEmpty() }
                val idx = if ("index" in req && req["index"] !is JsonNull) index("index") else if (ids.isEmpty()) -1 else 0
                val nextWindowHead = if (ids.isEmpty()) false else optionalFlag("hasWindowHead", false)
                queue.restore(ids, idx)
                recommendations.clear()
                windowHead = nextWindowHead
                uploadId = null
                stop()
                return queue.state()
            }
            "queueRecommendations" -> {
                val currentId = req["currentId"].str() ?: throw IllegalArgumentException()
                val arr = req["tracks"] as? JsonArray ?: throw IllegalArgumentException()
                require(queue.current == currentId)
                val items = arr.map { it as? JsonObject ?: throw IllegalArgumentException() }
                recommendations.clear()
                recommendations.addAll(items)
                return queue.state()
            }
            "queueWindow" -> {
                val arr = req["ids"] as? JsonArray ?: throw IllegalArgumentException()
                val ids = arr.map { it.str() ?: throw IllegalArgumentException() }
                val nextWindowHead = optionalFlag("hasWindowHead", windowHead)
                queue.replaceWindow(ids, index("index"), index("previousIndex"))
                windowHead = nextWindowHead
            }
            "queueRemove" -> {
                val at = index("index")
                val playing = synchronized(this) { current!=null }
                val removedCurrent = queue.remove(at)
                if (queue.size == 0) recommendations.clear()
                if (removedCurrent && playing) {
                    if (at < queue.size) play(queue.current!!) else stop()
                }
            }
            "queueSelect" -> {
                val pos = req["position"]?.takeIf { it !is JsonNull }?.let {
                    val v = it.jsonPrimitive.doubleOrNull ?: throw IllegalArgumentException()
                    require(v.isFinite() && v in 0.0..86400.0)
                    v
                }
                play(queue.select(index("index")), selected = true, startPosition = pos)
            }
            "repeatMode" -> {
                val mode = req["mode"].str() ?: throw IllegalArgumentException()
                queue.setRepeatMode(mode)
                return queue.state()
            }
            "next" -> advance(false)
            "previous" -> {
                val target = queue.previousTarget() ?: throw IllegalArgumentException()
                play(queue.select(target))
            }
            "autoplay","video" -> {
                val enabled = req["enabled"]
                require(enabled==JsonPrimitive(true) || enabled==JsonPrimitive(false))
                if (operation=="autoplay") queue.autoplay=enabled.jsonPrimitive.boolean
                else {
                    synchronized(this) { toggleVideo(enabled.jsonPrimitive.boolean) }
                    return buildJsonObject { put("video",video);put("loading",enabled.jsonPrimitive.boolean && !video) }
                }
            }
            else -> return playback(req)
        }
        prepareNext()
        return queue.state()
    }

    private suspend fun playback(req: JsonObject): JsonObject {
        when (val op = req["op"].str()) {
            "stop" -> stop()
            "play","playUpload" -> {
                val id = req["videoId"].str().orEmpty()
                queue.replace(listOf(id),0)
                recommendations.clear()
                windowHead = false
                uploadId=if (req["op"].str()=="playUpload") id else null
                play(id)
                return buildJsonObject { put("loading", true); put("videoId", id) }
            }
            else -> synchronized(this) {
                when (op) {
                    "status" -> return buildJsonObject {
                        put("idle",current == null)
                        put("historySync",syncHistory)
                        put("liked",liked)
                        put("index",queue.index)
                        put("video",video)
                        put("repeatMode",queue.repeatMode)
                        val seconds = position.str()?.toDoubleOrNull()
                        put("lineIndex",if(seconds==null) -1 else lyrics?.lineAt((seconds*1000).toLong()) ?: -1)
                        if (current != null) {
                            put("videoId",current); put("title",title); put("loading",!loaded)
                            put("paused",paused); put("volume",volume)
                            put("position",position); put("duration",duration)
                            if (sourceFormat != null) put("format", sourceFormat)
                        }
                    }
                    "pause","resume" -> {
                        check(current != null)
                        history.interrupt()
                        paused = op == "pause"
                        integrations?.interrupt(paused)
                        active?.set("pause",JsonPrimitive(paused))
                        if (reportSource && current != null) {
                            sourceReporter(current!!, "progress", position.str()?.toDoubleOrNull() ?: 0.0, paused)
                        }
                    }
                    "seek","volume" -> {
                        val value = req.getValue("value").jsonPrimitive.double
                        if (op == "volume") {
                            require(value in 0.0..100.0)
                            volume = value
                            active?.set("volume",JsonPrimitive(volume))
                        } else {
                            require(value in 0.0..86400.0 && loaded)
                            history.interrupt()
                            integrations?.interrupt(paused,value)
                            active?.command(JsonPrimitive("seek"),JsonPrimitive(value),JsonPrimitive("absolute"))
                        }
                    }
                }
            }
        }
        return JsonObject(emptyMap())
    }

    override fun close() {
        runBlocking { stop() }
        scope.cancel()
    }

    companion object {
        val controls = setOf("trackMetadata","historySync","playUpload","queue","queueSet","queueInsert","queueMove","queueReorder","queueRestore","queueRecommendations","queueWindow","queueRemove","queueSelect","repeatMode","next","previous","autoplay","video","play","stop","pause","resume","volume","seek","status")
    }
}

internal class LocalPlayTracker {
    private var startReported = false

    fun reset() {
        startReported = false
    }

    fun onLoaded(
        id: String?,
        isSourceTrack: Boolean,
        paused: Boolean,
        privateMode: Boolean,
        report: (String, String, Double, Boolean) -> Unit,
    ) {
        if (!isSourceTrack || id == null || !id.startsWith("local:") || startReported || privateMode) return
        startReported = true
        report(id, "start", 0.0, paused)
    }

    fun onPosition(
        id: String?,
        isSourceTrack: Boolean,
        position: Double?,
        duration: Double?,
        loaded: Boolean,
        paused: Boolean,
        privateMode: Boolean,
        history: HistoryProgress,
        report: (String, String, Double, Boolean) -> Unit,
        emit: (JsonObject) -> Unit,
    ) {
        if (!isSourceTrack || id == null || !id.startsWith("local:")) return
        if (privateMode || paused || !loaded || position == null) return
        if (!history.observe(position, duration)) return
        report(id, "played", position, false)
        emit(buildJsonObject {
            put("event", "sourcePlayed")
            put("videoId", id)
        })
    }
}

/** A playback failure with its reason: `error` is a code the app translates, `message` an
 *  optional detail (mpv's file_error). Never a URL: details pass through [safeDetail]. */
internal fun playError(code: String, detail: String = "") {
    println(buildJsonObject {
        put("event","error")
        put("error",code)
        val safe = safeDetail(detail)
        if (safe.isNotEmpty()) put("message",safe)
    }.toString())
}

internal fun safeDetail(detail: String): String =
    detail.replace(Regex("""\S+://\S+"""),"").trim().take(160)

internal fun failureCode(e: Throwable): String {
    var t: Throwable? = e
    while (t != null) {
        when (t) {
            is MusicError -> return t.code
            is TimeoutCancellationException -> return "timeout"
            is java.io.IOException -> return "network"
        }
        t = t.cause
    }
    // The extractor answers null (checkNotNull) when YouTube offers no playable stream.
    return "unavailable"
}
