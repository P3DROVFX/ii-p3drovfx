// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeClient
import io.ktor.client.statement.bodyAsText
import kotlinx.serialization.json.*
import java.util.concurrent.TimeUnit
import java.security.MessageDigest

/** Only the dedicated login window writes this Secret Service item. */
object WebSession {
    private fun keyring(action: String, type: String = "web"): String? {
        val process = try {
            ProcessBuilder("secret-tool",action,"application","ii-ytmusic","type",type).start()
        } catch (_: java.io.IOException) { throw MusicError("keyring_unavailable") }
        process.outputStream.close()
        try {
            // Long enough to type the password of a locked keyring.
            if (!process.waitFor(30,TimeUnit.SECONDS)) throw MusicError("keyring_unavailable")
            if (process.exitValue() == 0) return process.inputStream.bufferedReader().use { it.readLine() }
            // Nothing saved and no keyring at all exit alike: only the second one says something.
            if (process.exitValue() == 1 && process.errorStream.bufferedReader().use { it.readText() }.isBlank()) return null
            throw MusicError("keyring_unavailable")
        } finally {
            if (process.isAlive) process.destroyForcibly()
        }
    }

    fun clear() { keyring("clear") }

    /** The other way in (login.py), kept apart from this one. */
    fun oauth(): Boolean = runCatching {
        val token = Json.parseToJsonElement(keyring("lookup","oauth").orEmpty()).field("token")
        token.field("refresh_token").str()!=null && token.field("scope").str()?.endsWith("youtube.readonly")!=true
    }.getOrDefault(false)

    class Session(val api: InnerTube, val owner: String) : AutoCloseable {
        override fun close() { api.close() }
    }

    fun open(public: InnerTube): Session? {
        val session = keyring("lookup")?.takeIf { it.isNotBlank() } ?: return null
        val api = public.createIsolatedSession(false).apply {
            replaceSession(session,null,null,"0",true)
            if (!hasSapCookieAuth()) {
                close()
                throw MusicError("web_session_unavailable")
            }
        }
        // Identify the saved login, independent of cookies updated by individual HTTP calls.
        val owner = MessageDigest.getInstance("SHA-256").digest(session.toByteArray()).toHexString()
        return Session(api, owner)
    }
}

suspend fun InnerTube.profile(): JsonObject {
    val response = accountMenu(YouTubeClient.WEB_REMIX)
    response.verify()
    val data = Json.parseToJsonElement(response.bodyAsText())
    val account = data.nodes("activeAccountHeaderRenderer").firstOrNull() ?: throw MusicError("web_session_unavailable")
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
    "trackArtists" to "FEmusic_library_corpus_track_artists", "history" to "FEmusic_history",
    "listenAgain" to "FEmusic_listen_again"
)

