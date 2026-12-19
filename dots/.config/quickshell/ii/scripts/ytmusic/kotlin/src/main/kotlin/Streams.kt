// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.extraction.ExtractedStream
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** One speculative resolution at a time. Never persist credentials or URLs. */
internal class Streams(private val scope: CoroutineScope, private val music: () -> Music) {
    private data class Entry(val stream: ExtractedStream, val until: Long)
    private val entries = linkedMapOf<String,Entry>()
    private val serial = Mutex()
    private var future: Deferred<ExtractedStream>? = null
    private var target: String? = null

    @Synchronized private fun cached(id: String): ExtractedStream? {
        entries.entries.removeIf { it.value.until <= System.currentTimeMillis() }
        return entries[id]?.stream
    }

    private suspend fun fetch(id: String): ExtractedStream = serial.withLock {
        cached(id)?.let { return@withLock it }
        val stream = music().resolver.resolve(id)
        val deadline = minOf(stream.expiresAt?.toEpochMilliseconds()?.minus(60_000) ?: (System.currentTimeMillis()+120_000), System.currentTimeMillis()+600_000)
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

    suspend fun get(id: String): ExtractedStream {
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
