// SPDX-License-Identifier: GPL-3.0
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.*
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.nio.file.attribute.PosixFilePermissions
import java.security.MessageDigest

// At most four reads at once, two of them pages of the library. A read waits for its lane without
// holding a slot, so a long list never keeps the home waiting. Mutations drain all readers.
internal class Catalog {
    private val admission = Mutex()
    private val slots = Semaphore(SLOTS)
    private val lanes = Array(6) { Semaphore(if (it==LIBRARY) 2 else 1) }
    val reads = setOf("account","profile","home","feed","page","library","playlist","releases",
        "search","explore","artist","album","recap","lyrics","related")

    suspend fun <T> run(op: String, task: suspend () -> T): T {
        val lane = when (op) {
            "home","recap" -> 0
            "library","playlist","page","releases" -> LIBRARY
            "profile","account" -> 3
            "feed" -> 4
            in reads -> 2
            else -> 5
        }
        return lanes[lane].withPermit {
            val count = if (op in reads) 1 else SLOTS
            var held = 0
            try {
                admission.withLock {
                    repeat(count) { slots.acquire(); held++ }
                }
                task()
            } finally {
                repeat(held) { slots.release() }
            }
        }
    }

    private companion object {
        const val SLOTS = 4
        const val LIBRARY = 1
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
        val params = req.filterKeys { it !in setOf("id","refresh","progressive","scope","stale") }.toSortedMap()
        val version = when (req["op"].str()) {
            "artist","album" -> "v$schemaVersion:"
            else -> ""
        }
        return MessageDigest.getInstance("SHA-256").digest((version+Region+owner+JsonObject(params)).toByteArray()).toHexString()+".json"
    }

    private fun shouldCache(op: String?, result: JsonElement): Boolean {
        if (op=="feed" && result.field("sections").list().isEmpty()) return false
        if (result.field("cursor").str()!=null || result.field("partial")==JsonPrimitive(true)) return false
        if (op=="album") return result.field("tracks").list().isNotEmpty()
        return true
    }

    private fun entries() = dir.toFile().listFiles()?.filter { pattern.matches(it.name) }.orEmpty()

    @Synchronized fun clear() {
        recent.clear()
        entries().forEach { it.delete() }
    }

    /** After a change in the account nothing saved is current, but it still opens the app. */
    @Synchronized fun expire() {
        recent.clear()
        entries().forEach { it.setLastModified(it.lastModified()-86_400_000L) }
    }

    /** What the app showed last time, however old: it opens with this while the real one comes. */
    @Synchronized fun last(owner: String, req: JsonObject): JsonElement? = runCatching {
        val file = dir.resolve(key(owner,req))
        if (!Files.isRegularFile(file) || Files.size(file)>maxBytes) null else Json.parseToJsonElement(Files.readString(file))
    }.getOrNull()

    /** Lists that are always read again (history) or have more pages: kept only for `last`. */
    private fun keepForLast(req: JsonObject) =
        req["op"].str()=="page" && "cursor" !in req && req["section"].str() in setOf("liked","history")
    private fun firstPage(result: JsonElement) = (result as? JsonObject)?.let {
        JsonObject(it + mapOf("cursor" to JsonNull,"hasMore" to JsonPrimitive(false)))
    } ?: result

    private fun portable(data: JsonElement): JsonElement = when (data) {
        is JsonObject -> JsonObject(data.filterKeys { it !in setOf("feedbackId","feedCursor") }.mapValues { portable(it.value) })
        is JsonArray -> JsonArray(data.map { portable(it) })
        else -> data
    }

    @Synchronized private fun store(name: String, result: JsonElement, reuse: Boolean = true) {
        val bytes = portable(result).toString().toByteArray()
        if (bytes.size > maxBytes) return
        if (reuse) {
            if (recent.size>=4) recent.remove(recent.keys.first())
            recent[name] = System.currentTimeMillis() to result
        }
        Files.createDirectories(dir, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")))
        val tmp = Files.createTempFile(dir,"page-", ".tmp")
        try {
            Files.write(tmp,bytes)
            Files.move(tmp,dir.resolve(name),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING)
        } finally { Files.deleteIfExists(tmp) }
        entries().sortedByDescending { it.lastModified() }.drop(48).forEach { it.delete() }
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
            "explore","feed" -> 1_800_000L
            "artist","album" -> 86_400_000L
            "playlist","page","library","releases" -> 300_000L
            else -> return fetch()
        }
        if (keepForLast(req)) return fetch().also {
            currentCoroutineContext().ensureActive()
            runCatching { store(key(owner,req),firstPage(it),false) }
        }
        if ("cursor" in req || req["section"].str()=="history") return fetch()
        val name = key(owner,req)
        if (req["refresh"]==JsonPrimitive(true)) synchronized(this) {
            // The file stays until the new one replaces it: the app opens with it meanwhile.
            recent.remove(name)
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

/** A read takes the place of the one before it in the same group. The saved copy is asked for
 *  together with the real one, so it is in none: neither cancels the other. */
internal fun cancelGroup(req: JsonObject, reads: Set<String>): String? {
    val op = req["op"].str()
    if (req["stale"]==JsonPrimitive(true)) return null
    return req["scope"].str()?.takeIf { op in reads && it.length in 1..80 } ?: when {
        req["id"]?.jsonPrimitive?.isString==true -> null
        op=="search" -> "search:" + (req["filter"].str() ?: "songs")
        op=="home" -> "home"
        else -> null
    }
}
