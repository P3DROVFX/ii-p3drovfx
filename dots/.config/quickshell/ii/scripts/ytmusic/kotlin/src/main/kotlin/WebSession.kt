// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeClient
import io.ktor.client.statement.bodyAsText
import kotlinx.serialization.json.*
import java.util.concurrent.TimeUnit
import java.security.MessageDigest

/** Only the dedicated login window writes this Secret Service item. */
object WebSession {
    private fun keyring(action: String): String? {
        val process = ProcessBuilder("secret-tool",action,"application","ii-ytmusic","type","web")
            .redirectError(ProcessBuilder.Redirect.DISCARD).start()
        process.outputStream.close()
        try {
            check(process.waitFor(12,TimeUnit.SECONDS))
            if (process.exitValue() == 1) return null
            check(process.exitValue() == 0)
            return process.inputStream.bufferedReader().use { it.readLine() }
        } finally {
            if (process.isAlive) process.destroyForcibly()
        }
    }

    fun clear() { keyring("clear") }

    class Session(val api: InnerTube, val owner: String) : AutoCloseable {
        override fun close() { api.close() }
    }

    fun open(public: InnerTube): Session? {
        val session = keyring("lookup")?.takeIf { it.isNotBlank() } ?: return null
        val api = public.createIsolatedSession(false).apply {
            replaceSession(session,null,null,"0",true)
            if (!hasSapCookieAuth()) {
                close()
                error("invalid_session")
            }
        }
        // Identify the saved login, independent of cookies updated by individual HTTP calls.
        val owner = MessageDigest.getInstance("SHA-256").digest(session.toByteArray()).toHexString()
        return Session(api, owner)
    }
}

suspend fun InnerTube.profile(): JsonObject {
    val response = accountMenu(YouTubeClient.WEB_REMIX)
    check(response.status.value == 200)
    val data = Json.parseToJsonElement(response.bodyAsText())
    val account = data.nodes("activeAccountHeaderRenderer").firstOrNull() ?: error("login_required")
    return buildJsonObject {
        put("accountName", account.field("accountName").nodes("text").firstOrNull().str())
        put("channelHandle",account.field("channelHandle").nodes("text").firstOrNull().str())
        put("accountPhotoUrl",account.field("accountPhoto").field("thumbnails").list().lastOrNull().field("url").str())
    }
}

internal val libraryIds = mapOf(
    "songs" to "FEmusic_liked_videos", "liked" to "VLLM",
    "playlists" to "FEmusic_liked_playlists", "albums" to "FEmusic_liked_albums",
    "artists" to "FEmusic_library_corpus_artists",
    "trackArtists" to "FEmusic_library_corpus_track_artists", "history" to "FEmusic_history"
)

