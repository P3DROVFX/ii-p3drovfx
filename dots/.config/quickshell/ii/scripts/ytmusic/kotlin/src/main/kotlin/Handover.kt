import java.io.BufferedReader
import java.io.PrintStream
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.nio.channels.Channels
import java.nio.channels.ServerSocketChannel
import java.nio.file.Files
import java.nio.file.Path
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

/** Lets another process of the app take this backend over while the music plays: the app does
 *  it to drop the memory of its window. The owner asks for a socket; whoever connects gets the
 *  output at once and the input as soon as the old owner is gone. */
internal class Handover(private val folder: Path, private val waitMs: Long = 25_000) {
    private class Offer(val path: Path, val server: ServerSocketChannel) {
        val taken = CompletableFuture<BufferedReader?>()
    }
    private val offer = AtomicReference<Offer?>()

    /** Opens the socket and answers its path. A second call replaces an offer nobody took. */
    fun open(): String {
        offer.getAndSet(null)?.let(::withdraw)
        val path = folder.resolve("ii-music-${ProcessHandle.current().pid()}.sock")
        Files.deleteIfExists(path)
        val server = ServerSocketChannel.open(StandardProtocolFamily.UNIX)
        server.bind(UnixDomainSocketAddress.of(path))
        val mine = Offer(path, server)
        offer.set(mine)
        thread(isDaemon = true, name = "handover-timeout") {
            runCatching { mine.taken.get(waitMs, TimeUnit.MILLISECONDS) }.onFailure { withdraw(mine) }
        }
        thread(isDaemon = true, name = "handover") {
            runCatching {
                val channel = server.accept()
                val out = PrintStream(Channels.newOutputStream(channel), true, Charsets.UTF_8)
                println("""{"event":"detached"}""")
                System.out.flush()
                System.setOut(out)
                mine.taken.complete(Channels.newInputStream(channel).bufferedReader())
            }
            withdraw(mine)
        }
        return path.toString()
    }

    /** The old owner closed its end: the next one's input, or null when there is none. */
    fun next(): BufferedReader? {
        val mine = offer.getAndSet(null) ?: return null
        val input = runCatching { mine.taken.get(waitMs, TimeUnit.MILLISECONDS) }.getOrNull() ?: return null
        println("""{"event":"attached"}""")
        return input
    }

    private fun withdraw(old: Offer) {
        runCatching { old.server.close() }
        runCatching { Files.deleteIfExists(old.path) }
        old.taken.complete(null)
    }
}
