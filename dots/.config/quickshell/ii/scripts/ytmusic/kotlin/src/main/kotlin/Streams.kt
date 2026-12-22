// SPDX-License-Identifier: GPL-3.0
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** One speculative resolution at a time. Never persist credentials or URLs. */
internal class Streams(private val scope: CoroutineScope, private val worker: String, private val music: () -> Music) {
    private data class Entry(val stream: Sound, val until: Long)
    private val entries = linkedMapOf<String,Entry>()
    private val serial = Mutex()
    private var future: Deferred<Sound>? = null
    private var target: String? = null

    @Synchronized private fun cached(id: String): Sound? {
        entries.entries.removeIf { it.value.until <= System.currentTimeMillis() }
        return entries[id]?.stream
    }

    private suspend fun fetch(id: String): Sound = serial.withLock {
        cached(id)?.let { return@withLock it }
        val stream = music().resolver.sound(id,worker)
        val deadline = minOf(stream.expiresAtMs?.minus(60_000) ?: (System.currentTimeMillis()+120_000), System.currentTimeMillis()+600_000)
        val context = currentCoroutineContext()
        synchronized(this) {
            context.ensureActive()
            if (entries.size>=4) entries.remove(entries.keys.first())
            entries[id] = Entry(stream,deadline)
        }
        stream
    }

    @Synchronized fun prepare(id: String?) {
        if (target==id && future?.isActive==true) return
        cancel()
        if (id==null || cached(id)!=null) return
        target=id
        future=scope.async { fetch(id) }
    }

    suspend fun get(id: String): Sound {
        val pending = synchronized(this) {
            if (target!=id) cancel()
            future
        }
        if (pending!=null) {
            try { pending.await() } catch (_: Exception) { currentCoroutineContext().ensureActive() }
        }
        return fetch(id)
    }

    @Synchronized fun invalidate(id: String?) { entries.remove(id) }

    @Synchronized fun cancel() {
        future?.cancel()
        future=null
        target=null
    }

    @Synchronized fun clear() {
        cancel()
        entries.clear()
    }
}
