// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.cipher.*
import com.metrolist.innertubex.extraction.*
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.*
import kotlinx.coroutines.selects.select

/** The sound of a track: where it is and what is known about it. */
internal class Sound(
    val url: String, val headers: Map<String,String> = emptyMap(), val loudnessDb: Double? = null,
    val expiresAtMs: Long? = null, val title: String = "", val author: String = "", val cover: String = "",
    val seconds: Double? = null,
)

internal fun ExtractedStream.sound() = Sound(audioUrl,headers,loudnessDb,expiresAt?.toEpochMilliseconds(),
    mediaMetadata?.title.orEmpty(),mediaMetadata?.author.orEmpty().removeSuffix(" - Topic"),
    mediaMetadata?.thumbnails?.lastOrNull()?.url.orEmpty(),mediaMetadata?.durationSeconds?.toDouble())

/** visitor: gives the client a visitor id; `true` asks for a new one. Without it the service refuses most requests. */
class Resolver(tube: InnerTube, private val visitor: suspend (Boolean) -> Unit = {}) {
    private val config = RemotePlayerConfigStore(tube.httpClient, PlayerConfigRepository.disabled())
    private val cipher = YouTubeCipherService(tube.httpClient, config)
    private val extractor = InnerTubeExtractor(
        configParser = YtConfigParserImpl(tube.httpClient, tube, config, cipherService = cipher),
        cipherService = cipher, innerTube = tube
    )
    suspend fun resolve(id: String, video: Boolean = false, uploaded: Boolean = false,
                        progressive: Boolean = false, budgetMs: Long = 20_000): ExtractedStream {
        visitor(false)
        return withTimeout(budgetMs) {
            val hints = ContentHints(isUploaded=if (uploaded) true else null,wantVideo=video,maxVideoHeight=720)
                .withStreamCapabilities(allowSabr = false, allowBoundedRange = video, allowProgressive = progressive)
            checkNotNull(extractor.extract(id, hints, audioQuality = AudioQuality.HIGH))
        }
    }

    /**
     * One client of the service gives nearly every stream, and now and then it refuses the visitor
     * id this session was given. The extractor then spends ten seconds on other clients and ends in
     * "unavailable", of a song that plays at once with another id. So the first try is short, the
     * second brings a new visitor, and yt-dlp, which asks in another way, has the last word.
     */
    internal suspend fun sound(id: String, worker: String): Sound = orSigned({
        firstThatPlays(listOf(
            { resolve(id,budgetMs=2500).sound() },
            { visitor(true); resolve(id,progressive=true,budgetMs=12_000).sound() },
        )) { external(id,worker) }
    }) { external(id,worker,"--audio-signed") }
}

/** The worker found no web session in the keyring. */
internal class NoWebSession : Exception()

/**
 * Songs are asked for anonymously; one with an age limit is asked again as the listener's own
 * account, which is who YouTube delivers it to. Without an account the limit stands, and with one
 * whose age YouTube does not know the listener has to confirm it there.
 */
internal suspend fun <T> orSigned(anonymous: suspend () -> T, signed: suspend () -> T): T {
    val limited = attempt(anonymous)
    val e = limited.exceptionOrNull() ?: return limited.getOrThrow()
    if (streamReason(e)!=StreamResolveException.Reason.AGE_RESTRICTED) throw e
    return attempt(signed).getOrElse {
        throw when {
            it is NoWebSession -> e
            streamReason(it)==StreamResolveException.Reason.AGE_RESTRICTED -> MusicError("age_unconfirmed")
            else -> it
        }
    }
}

/**
 * Tries `ways` in order, and `backup` once they all failed or are taking too long: whichever plays
 * first. When none does, the first failure is the one that explains it.
 */
internal suspend fun <T> firstThatPlays(ways: List<suspend () -> T>, patienceMs: Long = 6000, backup: suspend () -> T): T = coroutineScope {
    val main = async {
        var first: Throwable? = null
        for (way in ways) {
            val got = attempt(way)
            if (got.isSuccess) return@async got
            val e = got.exceptionOrNull()!!
            if (first==null) first = e
            if (streamReason(e)==StreamResolveException.Reason.AGE_RESTRICTED) return@async got
        }
        Result.failure(first!!)
    }
    val early = withTimeoutOrNull(patienceMs) { main.await() }
    if (early!=null && (early.isSuccess || streamReason(early.exceptionOrNull()!!)==StreamResolveException.Reason.AGE_RESTRICTED))
        return@coroutineScope early.getOrThrow()
    val other = async { attempt(backup) }
    val winner = if (early!=null) other.await() else select {
        main.onAwait { it }
        other.onAwait { it }
    }
    if (winner.isSuccess) {
        coroutineContext.cancelChildren()
        return@coroutineScope winner.getOrThrow()
    }
    // yt-dlp says plainly that a song is gone: no need to wait for the others.
    if (streamReason(winner.exceptionOrNull()!!) in verdicts) {
        coroutineContext.cancelChildren()
        winner.getOrThrow()
    }
    val told = main.await()
    if (told.isSuccess) told.getOrThrow().also { other.cancel() } else other.await().getOrElse { told.getOrThrow() }
}

/** A timeout of the attempt is a failure like others; a cancelled caller is not. */
private suspend fun <T> attempt(way: suspend () -> T): Result<T> = try { Result.success(way()) } catch (e: Exception) {
    currentCoroutineContext().ensureActive()
    Result.failure(e)
}

private val verdicts = setOf(StreamResolveException.Reason.UNAVAILABLE,StreamResolveException.Reason.AGE_RESTRICTED)

internal fun streamFailure(e: Throwable): StreamResolveException? =
    generateSequence(e) { it.cause }.take(8).filterIsInstance<StreamResolveException>().firstOrNull()
internal fun streamReason(e: Throwable) = streamFailure(e)?.reason

/** What yt-dlp says of a song nobody will get, or null when it only failed. */
internal fun verdict(message: String): StreamResolveException.Reason? = when {
    Regex("confirm your age|age.restricted",RegexOption.IGNORE_CASE).containsMatchIn(message) -> StreamResolveException.Reason.AGE_RESTRICTED
    Regex("video is (unavailable|private|not available)|private video|has been removed|no longer available|not made this video available|account .*terminated",
        RegexOption.IGNORE_CASE).containsMatchIn(message) -> StreamResolveException.Reason.UNAVAILABLE
    else -> null
}

/** Last resort: slower (about 3 s), and needs uv. */
private suspend fun external(id: String, worker: String, mode: String = "--audio"): Sound {
    val lines = workerLines(worker,mode,id,25)
    fun line(i: Int) = lines.getOrNull(i)?.takeIf { it!="NA" }.orEmpty()
    check(line(0).startsWith("https://"))
    return Sound(line(0),title=line(1),author=line(2).removeSuffix(" - Topic"),seconds=line(3).toDoubleOrNull(),cover=line(4))
}

private suspend fun workerLines(worker: String, mode: String, id: String, seconds: Long): List<String> {
    val child = ProcessBuilder(worker,mode,validId(id)).start()
    try {
        val ok = runInterruptible(Dispatchers.IO) { child.waitFor(seconds,TimeUnit.SECONDS) }
        if (ok && mode=="--audio-signed" && child.exitValue()==3) throw NoWebSession()
        if (ok && child.exitValue()!=0) verdict(child.errorStream.bufferedReader().use { it.readText() })
            ?.let { throw StreamResolveException(it,"yt-dlp") }
        check(ok && child.exitValue()==0)
        return child.inputStream.bufferedReader().use { it.readLines() }
    } finally {
        if (child.isAlive) {
            child.descendants().forEach { it.destroyForcibly() }
            child.destroyForcibly()
        }
    }
}

internal suspend fun Resolver.videoUrl(id: String, worker: String): String {
    val direct = try { resolve(id,true).videoUrl } catch (_: Exception) {
        currentCoroutineContext().ensureActive()
        null
    }
    if (direct != null && direct.startsWith("https://")) return direct
    return workerLines(worker,"--clip",id,45).first().also { check(it.startsWith("https://")) }
}
