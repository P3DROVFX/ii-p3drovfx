import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

// One request per helper for OAuth and remaining catalogue operations.
class Bridge(path: String, silent: Boolean) : AutoCloseable {
    private val child = ProcessBuilder(listOf(path) + if (silent) listOf("--silent") else emptyList())
        .redirectError(ProcessBuilder.Redirect.INHERIT).start()
    private val input = child.outputStream.bufferedWriter()
    private val serial = AtomicLong()
    private val pending = ConcurrentHashMap<Long, CompletableDeferred<JsonObject>>()
    private val reader = thread(isDaemon = true) {
        try {
            child.inputStream.bufferedReader().forEachLine { line ->
                val msg = Json.parseToJsonElement(line).jsonObject
                val id = msg["id"].str()?.toLongOrNull()
                if (id != null) pending[id]?.complete(msg)
                else if ("event" in msg) println(msg)
            }
        } finally {
            pending.values.forEach { it.completeExceptionally(IllegalStateException()) }
        }
    }

    suspend fun send(req: JsonObject): JsonObject {
        val id = serial.incrementAndGet()
        val reply = CompletableDeferred<JsonObject>()
        pending[id] = reply
        try {
            synchronized(input) {
                check(reader.isAlive)
                input.write(JsonObject(req + ("id" to JsonPrimitive(id))).toString())
                input.newLine()
                input.flush()
            }
            return withTimeout(45000) { reply.await() }
        } finally {
            pending.remove(id)
        }
    }

    override fun close() {
        runCatching { input.close() }
        if (!child.waitFor(3, TimeUnit.SECONDS)) child.destroyForcibly()
    }
}
