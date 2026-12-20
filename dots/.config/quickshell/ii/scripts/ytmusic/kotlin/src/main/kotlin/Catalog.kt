// SPDX-License-Identifier: GPL-3.0
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.*
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.nio.file.attribute.PosixFilePermissions
import java.security.MessageDigest

// At most three reads at once. Mutations enter in arrival order and drain all readers.
internal class Catalog {
    private val admission = Mutex()
    private val slots = Semaphore(3)
    private val lanes = Array(4) { Mutex() }
    val reads = setOf("account","profile","home","page","library","playlist","releases",
        "search","explore","artist","album","recap","lyrics","related")

    suspend fun <T> run(op: String, task: suspend () -> T): T {
        val lane = when (op) {
            "home","recap" -> 0
            "profile","account" -> 3
            "library","playlist","page","releases" -> 1
            else -> 2
        }
        val count = if (op in reads) 1 else 3
        var held = 0
        try {
            admission.withLock {
                repeat(count) { slots.acquire(); held++ }
            }
            return lanes[lane].withLock { task() }
        } finally {
            repeat(held) { slots.release() }
        }
    }
}

// Only normalized cards. Never serialize stream URLs, auth, continuation or action tokens.
internal class PageCache(private val dir: Path = System.getenv("II_MUSIC_CACHE_DIR")?.let { Path.of(it) }
    ?: Path.of(System.getenv("XDG_CACHE_HOME") ?: (System.getProperty("user.home")+"/.cache"),"ii-music","pages-v1")) {
    private val pattern = Regex("[0-9a-f]{64}\\.json")
    private val maxBytes = 512_000
    private val recent = linkedMapOf<String,Pair<Long,JsonElement>>()

    private val schemaVersion = 2

    private fun key(owner: String, req: JsonObject): String {
        val params = req.filterKeys { it !in setOf("id","refresh","progressive","scope") }.toSortedMap()
        val version = when (req["op"].str()) {
            "artist","album" -> "v$schemaVersion:"
            else -> ""
        }
        return MessageDigest.getInstance("SHA-256").digest((version+owner+JsonObject(params)).toByteArray()).toHexString()+".json"
    }

    private fun shouldCache(op: String?, result: JsonElement): Boolean {
        if (result.field("cursor").str()!=null || result.field("partial")==JsonPrimitive(true)) return false
        if (op=="album") return result.field("tracks").list().isNotEmpty()
        return true
    }

    private fun entries() = dir.toFile().listFiles()?.filter { pattern.matches(it.name) }.orEmpty()

    @Synchronized fun clear() {
        recent.clear()
        entries().forEach { it.delete() }
    }

    private fun portable(data: JsonElement): JsonElement = when (data) {
        is JsonObject -> JsonObject(data.filterKeys { it!="feedbackId" }.mapValues { portable(it.value) })
        is JsonArray -> JsonArray(data.map { portable(it) })
        else -> data
    }

    @Synchronized private fun store(name: String, result: JsonElement) {
        val bytes = portable(result).toString().toByteArray()
        if (bytes.size > maxBytes) return
        if (recent.size>=4) recent.remove(recent.keys.first())
        recent[name] = System.currentTimeMillis() to result
        Files.createDirectories(dir, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")))
        val tmp = Files.createTempFile(dir,"page-", ".tmp")
        try {
            Files.write(tmp,bytes)
            Files.move(tmp,dir.resolve(name),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING)
        } finally { Files.deleteIfExists(tmp) }
        entries().sortedByDescending { it.lastModified() }.drop(32).forEach { it.delete() }
    }

    @Synchronized private fun read(name: String, ttl: Long): JsonElement? {
        val now = System.currentTimeMillis()
        recent[name]?.let { if (now-it.first in 0 until ttl) return it.second }
        val file = dir.resolve(name)
        if (!Files.isRegularFile(file) || Files.size(file)>maxBytes) return null
        if (now-Files.getLastModifiedTime(file).toMillis() !in 0 until ttl) return null
        return Json.parseToJsonElement(Files.readString(file))
    }

    suspend fun load(owner: String, req: JsonObject, fetch: suspend () -> JsonElement): JsonElement {
        val ttl = when(req["op"].str()) {
            "home" -> 480_000L
            "explore" -> 1_800_000L
            "artist","album" -> 86_400_000L
            "playlist","page","library","releases" -> 300_000L
            else -> return fetch()
        }
        if ("cursor" in req || req["section"].str()=="history") return fetch()
        val name = key(owner,req)
        if (req["refresh"]==JsonPrimitive(true)) synchronized(this) {
            recent.remove(name)
            runCatching { Files.deleteIfExists(dir.resolve(name)) }
        }
        if (req["refresh"]!=JsonPrimitive(true)) runCatching { read(name,ttl) }.getOrNull()?.let { return it }
        val result = fetch()
        currentCoroutineContext().ensureActive()
        if (shouldCache(req["op"].str(),result)) {
            runCatching { store(name,result) }
        }
        return result
    }
}
