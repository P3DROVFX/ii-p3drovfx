// SPDX-License-Identifier: GPL-3.0
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.net.URI
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.SocketChannel
import java.nio.file.Files
import java.nio.file.Path
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.serialization.json.*

internal fun activity(p: Playing, prefs: JsonObject, now: Long): JsonObject = buildJsonObject {
    val song = p.track
    put("type",2)
    // 2 = show `details` (the song) in the member list instead of the app name.
    put("status_display_type",2)
    put("details",song.title.take(128))
    val state = listOfNotNull(if (p.paused) "Pausado" else null,song.artist,
        song.album.takeIf { prefs.on("album") }).filter { it.isNotBlank() }.joinToString(" · ")
    if (state.isNotEmpty()) put("state",state.take(128))
    if (!p.paused && prefs.on("progress")) putJsonObject("timestamps") {
        val start = now-p.position.toLong()
        put("start",start)
        song.seconds?.let { if (it>p.position) put("end",start+it.toLong()) }
    }
    val image = runCatching { URI(song.cover) }.getOrNull()
    if (prefs.on("cover") && image?.scheme=="https" && image.userInfo==null &&
        image.host in setOf("i.ytimg.com","i1.ytimg.com","lh3.googleusercontent.com","yt3.googleusercontent.com"))
        putJsonObject("assets") {
            put("large_image",song.cover)
            put("large_text",(if (prefs.on("album")) song.album.ifBlank { song.title } else song.title).take(128))
        }
    if (prefs.on("button") && song.kind!="upload" && isYtId(song.id)) putJsonArray("buttons") {
        addJsonObject {
            put("label","Ouvir no YouTube Music")
            put("url","https://music.youtube.com/watch?v="+validId(song.id))
        }
    }
}

internal class DiscordRpc(private val socket: SocketChannel): AutoCloseable {
    private suspend fun transfer(buf: ByteBuffer, write: Boolean) {
        while (buf.hasRemaining()) {
            currentCoroutineContext().ensureActive()
            val size = if (write) socket.write(buf) else socket.read(buf)
            check(size>=0)
            if (size==0) delay(20)
        }
    }
    private fun buffer(size: Int) = ByteBuffer.allocate(size).order(ByteOrder.LITTLE_ENDIAN)
    private suspend fun send(op: Int, data: ByteArray) {
        transfer(buffer(8+data.size).putInt(op).putInt(data.size).put(data).flip(),true)
    }
    private suspend fun response(nonce: String?) {
        while (true) {
            val header=buffer(8)
            transfer(header,false)
            header.flip()
            val op=header.int
            val size=header.int
            require(size in 0..1_048_576)
            val data=buffer(size)
            transfer(data,false)
            when(op) {
                1 -> {
                    val msg=Json.parseToJsonElement(data.array().decodeToString()).jsonObject
                    check(msg["evt"].str()!="ERROR")
                    if (nonce==null && msg["evt"].str()=="READY" || nonce!=null && msg["nonce"].str()==nonce) return
                }
                3 -> send(4,data.array())
                4 -> Unit
                else -> error("disconnected")
            }
        }
    }
    suspend fun open(path: Path, app: String) = withTimeout(3000) {
        socket.configureBlocking(false)
        socket.connect(UnixDomainSocketAddress.of(path))
        while (!socket.finishConnect()) delay(20)
        send(0,buildJsonObject { put("v",1); put("client_id",app) }.toString().toByteArray())
        response(null)
    }
    suspend fun publish(value: JsonElement) = withTimeout(3000) {
        val nonce=UUID.randomUUID().toString()
        send(1,buildJsonObject {
            put("cmd","SET_ACTIVITY")
            put("nonce",nonce)
            putJsonObject("args") {
                put("pid",ProcessHandle.current().pid())
                put("activity",value)
            }
        }.toString().toByteArray())
        response(nonce)
    }
    suspend fun poll() {
        val first=buffer(8)
        val size=socket.read(first)
        check(size>=0)
        if (size==0) return
        withTimeout(2000) {
            transfer(first,false)
            first.flip()
            val op=first.int
            val data=buffer(first.int.also { require(it in 0..1_048_576) })
            transfer(data,false)
            check(op!=2)
            if (op==3) send(4,data.array())
        }
    }
    override fun close() = socket.close()
}

internal class DiscordPresence(private val scope: CoroutineScope, private val endpoint: Path?=null) {
    private data class Update(val app: String,val value: JsonObject)
    @Volatile private var target: Update? = null
    @Volatile var status = "idle"
        private set
    private val wake = Channel<Unit>(Channel.CONFLATED)
    private var job: Job? = null

    @Synchronized fun set(p: Playing?, prefs: JsonObject) {
        val app=prefs["discordId"].str().orEmpty()
        val now=System.currentTimeMillis()/1000
        target = if (p!=null && app.isNotBlank()) Update(app,activity(p,prefs,now)) else null
        if (job==null && target!=null) job=scope.launch { run() }
        wake.trySend(Unit)
    }

    private fun path(): Path {
        val dirs = listOfNotNull(System.getenv("XDG_RUNTIME_DIR"),System.getenv("TMPDIR"),"/tmp")
        for (dir in dirs) for (sub in listOf("","app/com.discordapp.Discord","app/dev.vencord.Vesktop")) {
            for (i in 0..9) {
                val p=Path.of(dir,sub,"discord-ipc-$i")
                if (Files.exists(p) && Files.getOwner(p).name==System.getProperty("user.name")) return p
            }
        }
        error("unavailable")
    }

    private suspend fun run() {
        var retry=1000L
        while (currentCoroutineContext().isActive) {
            val initial=target
            if (initial==null) {
                status="idle"
                wake.receive()
                continue
            }
            try {
                status="connecting"
                DiscordRpc(SocketChannel.open(StandardProtocolFamily.UNIX)).use { client ->
                    client.open(endpoint ?: path(),initial.app)
                    var sent: Update?=null
                    while (true) {
                        val next=target
                        if (next==null || next.app!=initial.app) {
                            if (sent!=null) client.publish(JsonNull)
                            break
                        }
                        if (next!==sent) {
                            client.publish(next.value)
                            status="connected"
                            sent=next
                            retry=1000
                        }
                        withTimeoutOrNull(1000) { wake.receive() }
                        client.poll()
                    }
                }
            } catch (_: Exception) {
                currentCoroutineContext().ensureActive()
                status="unavailable"
                withTimeoutOrNull(retry) { wake.receive() }
                retry=minOf(30000,retry*2)
            }
        }
    }
}
