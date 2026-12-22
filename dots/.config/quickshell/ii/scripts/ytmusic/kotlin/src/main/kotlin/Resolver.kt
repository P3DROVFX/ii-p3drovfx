import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.cipher.*
import com.metrolist.innertubex.extraction.*
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.ensureActive

class Resolver(tube: InnerTube) {
    private val config = RemotePlayerConfigStore(tube.httpClient, PlayerConfigRepository.disabled())
    private val cipher = YouTubeCipherService(tube.httpClient, config)
    private val extractor = InnerTubeExtractor(
        configParser = YtConfigParserImpl(tube.httpClient, tube, config, cipherService = cipher),
        cipherService = cipher, innerTube = tube
    )
    suspend fun resolve(id: String, video: Boolean = false, uploaded: Boolean = false): ExtractedStream = withTimeout(40000) {
        val hints = ContentHints(isUploaded=if (uploaded) true else null,wantVideo=video,maxVideoHeight=720).withStreamCapabilities(allowSabr = false, allowBoundedRange = video)
        checkNotNull(extractor.extract(id, hints, audioQuality = AudioQuality.HIGH))
    }
}

internal suspend fun Resolver.videoUrl(id: String, worker: String): String {
    val direct = try { resolve(id,true).videoUrl } catch (_: Exception) {
        kotlinx.coroutines.currentCoroutineContext().ensureActive()
        null
    }
    if (direct != null && direct.startsWith("https://")) return direct
    val child = ProcessBuilder(worker,"--clip",validId(id)).redirectError(ProcessBuilder.Redirect.DISCARD).start()
    try {
        val ok = kotlinx.coroutines.runInterruptible {
            child.waitFor(45,java.util.concurrent.TimeUnit.SECONDS)
        }
        check(ok && child.exitValue()==0)
        return child.inputStream.bufferedReader().use { it.readLine() }.also { check(it.startsWith("https://")) }
    } finally {
        if (child.isAlive) {
            child.descendants().forEach { it.destroyForcibly() }
            child.destroyForcibly()
        }
    }
}
