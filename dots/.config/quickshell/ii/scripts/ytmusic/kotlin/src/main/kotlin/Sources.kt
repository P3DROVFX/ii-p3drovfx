// SPDX-License-Identifier: GPL-3.0
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import java.nio.file.Files
import java.nio.file.Path
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

private val sourceIdRegex = Regex("""^(?:local:[A-Za-z0-9_-]{8,64}|jf-[A-Za-z0-9_-]+:[A-Za-z0-9_-]+)$""")
private val ytIdRegex = Regex("""^[A-Za-z0-9_-]{11}$""")

internal fun isSourceId(id: String): Boolean = sourceIdRegex.matches(id)
internal fun isYtId(id: String): Boolean = ytIdRegex.matches(id)
internal fun isPlayableId(id: String): Boolean = isYtId(id) || isSourceId(id)

internal data class SourceStream(
    val url: String,
    val isLocal: Boolean,
    val videoId: String,
    val title: String,
    val artist: String,
    val album: String,
    val cover: String,
    val durationSeconds: Double?,
    val format: String,
    val liked: Boolean,
    val headers: Map<String, String>,
    val report: Boolean,
    val gainDb: Double = 0.0,
    val startSeconds: Double? = null,
    val endSeconds: Double? = null,
)

/** Persistent JSONL bridge to sources.py for local indexing and Jellyfin. */
internal class Sources(private val workerPath: String) : AutoCloseable {
    private val scriptPath: Path = run {
        val env = System.getenv("II_MUSIC_SOURCES_SCRIPT")?.takeIf { it.isNotBlank() }
        if (env != null) Path.of(env)
        else Path.of(workerPath).toAbsolutePath().normalize().parent.resolve("sources.py")
    }
    private val pythonBin: String = System.getenv("II_MUSIC_SOURCES_PYTHON")?.takeIf { it.isNotBlank() } ?: "python3"
    private val serial = AtomicLong()
    private val pending = ConcurrentHashMap<Long, CompletableDeferred<JsonObject>>()
    private val processLock = Any()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO + CoroutineExceptionHandler { _, _ -> })

    @Volatile private var child: Process? = null
    @Volatile private var input: java.io.BufferedWriter? = null
    @Volatile private var reader: Thread? = null

    private fun ensureProcess(): Pair<Process, java.io.BufferedWriter> = synchronized(processLock) {
        val existing = child
        val writer = input
        if (existing != null && existing.isAlive && writer != null) return existing to writer
        check(Files.isRegularFile(scriptPath)) { "sources_script_missing" }
        val proc = ProcessBuilder(listOf(pythonBin, scriptPath.toString()))
            .redirectError(ProcessBuilder.Redirect.INHERIT)
            .start()
        val w = proc.outputStream.bufferedWriter()
        child = proc
        input = w
        reader = thread(isDaemon = true, name = "ii-sources-reader") {
            try {
                proc.inputStream.bufferedReader().forEachLine { line ->
                    val msg = runCatching { Json.parseToJsonElement(line).jsonObject }.getOrNull() ?: return@forEachLine
                    val id = msg["id"].str()?.toLongOrNull()
                    if (id != null) {
                        pending[id]?.complete(msg)
                    } else if ("event" in msg) {
                        println(msg)
                    }
                }
            } finally {
                pending.values.forEach { it.completeExceptionally(IllegalStateException("sources_disconnected")) }
            }
        }
        proc to w
    }

    suspend fun request(req: JsonObject, timeoutMs: Long = 30_000L): JsonObject {
        val id = serial.incrementAndGet()
        val reply = CompletableDeferred<JsonObject>()
        pending[id] = reply
        try {
            val (_, writer) = ensureProcess()
            val payload = JsonObject(req + ("id" to JsonPrimitive(id))).toString()
            withContext(Dispatchers.IO) {
                synchronized(writer) {
                    writer.write(payload)
                    writer.newLine()
                    writer.flush()
                }
            }
            return withTimeout(timeoutMs) { reply.await() }
        } finally {
            pending.remove(id)
        }
    }

    suspend fun command(req: JsonObject): JsonObject {
        val reply = request(req)
        val err = reply["error"].str()
        if (err != null) return buildJsonObject { put("error", err) }
        val res = reply["result"] ?: JsonNull
        return buildJsonObject { put("result", res) }
    }

    suspend fun resolvePlay(videoId: String, measure: Boolean = false): SourceStream {
        require(isSourceId(videoId))
        val reply = request(buildJsonObject {
            put("op", "_sourceResolvePlay")
            put("videoId", videoId)
            put("measure", measure)
        })
        val err = reply["error"].str()
        if (err != null) throw MusicError(err)
        val res = reply["result"]?.jsonObject ?: throw MusicError("playback_failed")
        val url = res["url"].str().orEmpty()
        check(url.isNotBlank())
        val headersObj = res["headers"] as? JsonObject
        val headers = headersObj?.entries?.mapNotNull { (k, v) ->
            v.str()?.let { k to it }
        }?.toMap().orEmpty()
        val dur = res["durationSeconds"]?.jsonPrimitive?.doubleOrNull?.takeIf { it > 0 }
        val startSec = res["startSeconds"]?.jsonPrimitive?.doubleOrNull?.takeIf { it.isFinite() && it >= 0.0 }
        val endSec = res["endSeconds"]?.jsonPrimitive?.doubleOrNull?.takeIf { it.isFinite() && it > 0.0 }
        return SourceStream(
            url = url,
            isLocal = res["isLocal"] == JsonPrimitive(true),
            videoId = res["videoId"].str() ?: videoId,
            title = res["title"].str().orEmpty(),
            artist = res["artist"].str().orEmpty(),
            album = res["album"].str().orEmpty(),
            cover = res["cover"].str().orEmpty(),
            durationSeconds = dur,
            format = res["format"].str().orEmpty(),
            liked = res["liked"] == JsonPrimitive(true),
            headers = headers,
            report = res["report"] == JsonPrimitive(true),
            gainDb = res["gainDb"]?.jsonPrimitive?.doubleOrNull?.coerceIn(-20.0, 12.0) ?: 0.0,
            startSeconds = startSec,
            endSeconds = endSec,
        )
    }

    suspend fun setLike(videoId: String, enabled: Boolean): JsonObject {
        val reply = request(buildJsonObject {
            put("op", "_sourceLike")
            put("videoId", videoId)
            put("enabled", enabled)
        })
        val err = reply["error"].str()
        if (err != null) return buildJsonObject { put("error", err) }
        return buildJsonObject { put("result", reply["result"] ?: JsonPrimitive(enabled)) }
    }

    suspend fun lyrics(videoId: String): JsonObject {
        val reply = request(buildJsonObject {
            put("op", "sourceLyrics")
            put("videoId", videoId)
        })
        val err = reply["error"].str()
        if (err != null) return buildJsonObject { put("kind", "unavailable"); put("lyrics", "") }
        return reply["result"]?.jsonObject ?: buildJsonObject { put("kind", "unavailable"); put("lyrics", "") }
    }

    suspend fun related(videoId: String): JsonArray {
        val reply = request(buildJsonObject {
            put("op", "sourceRelated")
            put("videoId", videoId)
        })
        return reply["result"]?.jsonObject?.get("tracks") as? JsonArray ?: JsonArray(emptyList())
    }

    fun reportPlayback(videoId: String, event: String, position: Double, paused: Boolean) {
        if (!isSourceId(videoId)) return
        scope.launch {
            runCatching {
                request(buildJsonObject {
                    put("op", "_sourceReport")
                    put("videoId", videoId)
                    put("event", event)
                    put("position", position)
                    put("paused", paused)
                }, timeoutMs = 8_000L)
            }
        }
    }

    override fun close() {
        scope.cancel()
        synchronized(processLock) {
            runCatching { input?.close() }
            input = null
            val proc = child
            child = null
            if (proc != null && !proc.waitFor(2, TimeUnit.SECONDS)) {
                proc.destroyForcibly()
            }
            reader = null
        }
    }

    companion object {
        val operations = setOf(
            "sources",
            "sourceAddFolder",
            "sourceRemoveFolder",
            "sourceScan",
            "sourceSettings",
            "sourceProbe",
            "sourceLogin",
            "sourceQuick",
            "sourceRemoveServer",
            "sourceReconnect",
            "sourceCatalog",
            "sourcePlaylist",
            "sourceLyrics",
            "sourceLyricsSet",
            "sourceRelated",
        )
    }
}
