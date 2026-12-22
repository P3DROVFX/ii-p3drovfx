// SPDX-License-Identifier: GPL-3.0
import kotlinx.serialization.json.*
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.nio.file.attribute.PosixFilePermissions

internal fun stateDir(): Path = Path.of(System.getenv("XDG_STATE_HOME")?.takeIf { it.isNotBlank() }
    ?: (System.getProperty("user.home")+"/.local/state"),"ii-music","integrations")

internal fun writePrivate(file: Path, data: String) {
    Files.createDirectories(file.parent, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")))
    val tmp = Files.createTempFile(file.parent,".update-",".tmp")
    try {
        Files.writeString(tmp,data)
        Files.move(tmp,file,StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING)
    } finally { Files.deleteIfExists(tmp) }
}

internal data class TrackInfo(
    val id: String, val title: String, val artist: String, val album: String = "",
    val cover: String = "", val seconds: Double? = null, val kind: String = "song"
) {
    fun enrich(other: TrackInfo?): TrackInfo {
        if (other==null || other.id!=id) return this
        return copy(title=other.title.ifBlank { title },artist=other.artist.ifBlank { artist },
            album=other.album.ifBlank { album },cover=other.cover.ifBlank { cover },
            seconds=other.seconds ?: seconds,kind=if (kind=="song") other.kind else kind)
    }

    companion object {
        fun parse(data: JsonObject): TrackInfo {
            fun text(key: String) = data[key].str().orEmpty().trim().take(512)
            val artist = data["artists"].list().firstOrNull().str() ?: text("artist")
            return TrackInfo(validPlayableId(text("videoId")),text("title"),artist.trim().take(512),text("album"),
                text("thumbnail").ifEmpty { text("coverUrl") },
                text("duration").toDoubleOrNull()?.takeIf { it in 0.1..86400.0 },
                when(text("type")) { "episode","podcast" -> "episode"; "upload" -> "upload"; else -> "song" })
        }
    }
}

// Store only a small set of normalized display fields, never raw service replies.
internal class TrackIndex {
    private val items = linkedMapOf<String,TrackInfo>()
    @Synchronized fun get(id: String) = items[id]
    @Synchronized fun clear() = items.clear()
    @Synchronized fun put(info: TrackInfo) {
        items[info.id] = items.remove(info.id)?.enrich(info) ?: info
        if (items.size>160) items.remove(items.keys.first())
    }

    fun collect(value: JsonElement?) {
        when(value) {
            is JsonArray -> value.take(50).forEach { collect(it) }
            is JsonObject -> {
                if (value["videoId"].str()!=null && value["title"].str()!=null)
                    runCatching { put(TrackInfo.parse(value)) }
                for (key in listOf("tracks","sections","items","episodes")) collect(value[key])
            }
            else -> Unit
        }
    }
}

internal data class Playing(val track: TrackInfo, val timestamp: Long, val position: Double,
                            val paused: Boolean, val chosen: Boolean)

internal class PlaybackTracker {
    private val progress = HistoryProgress()
    private var since = 0L
    private var submitted = false

    fun interrupt() = progress.interrupt()
    fun start(now: Long) { if (since==0L) since=now }
    fun timestamp() = since
    fun observe(position: Double?, duration: Double?): Boolean {
        if (submitted || since==0L) return false
        val seconds = progress.accumulate(position)
        if (duration==null || !duration.isFinite() || duration<=30 || seconds<minOf(duration/2,240.0)) return false
        submitted=true
        return true
    }
}
