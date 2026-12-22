// SPDX-License-Identifier: GPL-3.0
import java.io.IOException
import java.net.URI
import java.net.URLEncoder
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.nio.file.Files
import java.nio.file.Path
import java.security.MessageDigest
import java.time.Duration
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.*

internal data class LastAccount(val key: String,val secret: String,val name: String="",val session: String="")

internal object LastSecrets {
    internal fun command(
        action: String,
        data: String?=null,
        executable: String="secret-tool",
        timeoutMs: Long=10_000L
    ): String {
        val cmd=mutableListOf(executable,action)
        if (action=="store") cmd.add("--label=ii Music - Last.fm")
        cmd.addAll(listOf("application","ii-music","type","lastfm"))
        val proc=try {
            ProcessBuilder(cmd).start()
        } catch (_: IOException) {
            throw MusicError("keyring_unavailable")
        }
        val stdout=StringBuilder()
        val hasStderr=AtomicBoolean(false)
        val outReader=Thread {
            runCatching { proc.inputStream.bufferedReader().use { stdout.append(it.readText()) } }
        }.apply { isDaemon=true; start() }
        val errReader=Thread {
            runCatching {
                val buf=ByteArray(256)
                val err=proc.errorStream
                while (true) {
                    val n=err.read(buf)
                    if (n<=0) break
                    if (!hasStderr.get()) {
                        for (i in 0 until n) {
                            if (!buf[i].toInt().toChar().isWhitespace()) { hasStderr.set(true); break }
                        }
                    }
                }
            }
        }.apply { isDaemon=true; start() }
        try {
            runCatching { proc.outputStream.use { if (data!=null) it.write(data.toByteArray()) } }
            if (!proc.waitFor(timeoutMs,TimeUnit.MILLISECONDS)) throw MusicError("keyring_unavailable")
            outReader.join(1000)
            errReader.join(1000)
            val exit=proc.exitValue()
            if (exit!=0) {
                if (action=="lookup" && exit==1 && !hasStderr.get()) throw MusicError("lastfm_not_configured")
                throw MusicError("keyring_unavailable")
            }
            if (hasStderr.get()) throw MusicError("keyring_unavailable")
            return stdout.toString().trim()
        } finally {
            if (proc.isAlive) proc.destroyForcibly()
            outReader.join(200)
            errReader.join(200)
        }
    }
    internal fun parse(raw: String): LastAccount {
        if (raw.isBlank()) throw MusicError("lastfm_not_configured")
        val obj=try {
            Json.parseToJsonElement(raw).jsonObject
        } catch (_: Exception) {
            throw MusicError("invalid_credentials")
        }
        fun text(name: String): String {
            val el=obj[name] ?: return ""
            if (el is JsonNull) return ""
            return (el as? JsonPrimitive)?.takeIf { it.isString }?.content
                ?: throw MusicError("invalid_credentials")
        }
        val key=text("key")
        val secret=text("secret")
        if (key.isBlank() && secret.isBlank()) throw MusicError("lastfm_not_configured")
        if (key.isBlank() || secret.isBlank()) throw MusicError("invalid_credentials")
        return LastAccount(key,secret,obj["name"].str().orEmpty(),obj["session"].str().orEmpty())
    }
    fun read(): LastAccount = parse(command("lookup"))
    internal fun read(executable: String, timeoutMs: Long=10_000L): LastAccount =
        parse(command("lookup",executable=executable,timeoutMs=timeoutMs))
    fun save(a: LastAccount) {
        command("store",buildJsonObject {
            put("key",a.key); put("secret",a.secret); put("name",a.name); put("session",a.session)
        }.toString())
    }
}

internal class LastError(val code: Int): Exception()
internal class LastApi(private val transport: (suspend (String)->JsonObject)?=null) {
    private val http by lazy {
        HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build()
    }
    suspend fun call(a: LastAccount, method: String, fields: Map<String,String> = emptyMap()): JsonObject {
        val params=fields.toSortedMap()
        params["api_key"]=a.key
        params["method"]=method
        if (method.startsWith("track.")) {
            if (a.session.isBlank()) throw LastError(9)
            params["sk"]=a.session
        }
        // Last.fm's API signature excludes format and uses the original UTF-8 values.
        val signature=params.entries.joinToString("") { it.key+it.value } + a.secret
        params["api_sig"]=MessageDigest.getInstance("MD5").digest(signature.toByteArray()).toHexString()
        params["format"]="json"
        fun encode(s: String)=URLEncoder.encode(s,Charsets.UTF_8)
        val body=params.entries.joinToString("&") { encode(it.key)+"="+encode(it.value) }
        val result=transport?.invoke(body) ?: runInterruptible {
            val req=HttpRequest.newBuilder(URI.create("https://ws.audioscrobbler.com/2.0/"))
                .timeout(Duration.ofSeconds(12)).header("Content-Type","application/x-www-form-urlencoded")
                .header("User-Agent","ii-Music/1.0 (Linux)")
                .POST(HttpRequest.BodyPublishers.ofString(body)).build()
            val res=http.send(req,HttpResponse.BodyHandlers.ofString())
            if (res.statusCode()==429 || res.statusCode()>=500) throw LastError(11)
            val json=Json.parseToJsonElement(res.body()).jsonObject
            if (res.statusCode()!=200 && "error" !in json) throw LastError(6)
            json
        }
        result["error"].str()?.toIntOrNull()?.let { throw LastError(it) }
        return result
    }
}

// No API or session keys on disk. Queue entries contain only scrobble parameters.
internal class ScrobbleQueue(private val dir: Path, owner: String) {
    private val key=MessageDigest.getInstance("SHA-256").digest(owner.lowercase().toByteArray()).toHexString()
    private val file=dir.resolve("pending-$key.json")
    private fun read(): List<JsonElement> = if (Files.exists(file)) Json.parseToJsonElement(Files.readString(file)).jsonArray else emptyList()
    private fun write(items: List<JsonElement>) {
        if (items.isEmpty()) Files.deleteIfExists(file)
        else writePrivate(file,JsonArray(items.takeLast(1000)).toString())
    }
    fun clear() = write(emptyList())
    fun size() = read().size
    fun add(item: JsonObject) = write(read()+listOf(item))
    fun batch() = read().take(50)
    fun remove(n: Int) = write(read().drop(n))
}

internal fun lastFields(p: Playing, scrobble: Boolean): JsonObject = buildJsonObject {
    put("artist",p.track.artist)
    put("track",p.track.title)
    if (p.track.album.isNotBlank()) put("album",p.track.album)
    p.track.seconds?.let { put("duration",it.toLong().toString()) }
    if (scrobble) {
        put("timestamp",p.timestamp.toString())
        put("chosenByUser",if (p.chosen) "1" else "0")
    }
}

internal fun batchFields(items: List<JsonElement>): Map<String,String> = buildMap {
    items.forEachIndexed { i, item ->
        for ((k,v) in item.jsonObject) put("$k[$i]",v.jsonPrimitive.content)
    }
}

internal class LastFm(
    private val scope: CoroutineScope,
    private val api: LastApi=LastApi(),
    private val dir: Path=stateDir(),
    private val fetch: ()->LastAccount=LastSecrets::read,
    private val save: (LastAccount)->Unit=LastSecrets::save,
    private val openBrowser: (String)->Unit={ url ->
        val proc=ProcessBuilder("xdg-open",url).redirectOutput(ProcessBuilder.Redirect.DISCARD)
            .redirectError(ProcessBuilder.Redirect.DISCARD).start()
        proc.outputStream.close()
        if (proc.waitFor(500,TimeUnit.MILLISECONDS) && proc.exitValue()!=0) throw MusicError("browser_unavailable")
    }
) {
    private val lock=kotlinx.coroutines.sync.Mutex()
    private var account: LastAccount?=null
    private var auth: Pair<LastAccount,String>?=null
    private var queue: ScrobbleQueue?=null
    @Volatile private var retry: Job?=null
    @Volatile private var revision=0L
    private var delayMs=15000L
    @Volatile var state="idle"
        private set
    @Volatile var name=""
        private set
    @Volatile var pending=0
        private set
    @Volatile var lastSync=0L
        private set
    @Volatile var ignored=0
        private set
    @Volatile var enabled=false
    @Volatile var offline=true
    @Volatile private var nowJob: Job?=null
    @Volatile private var sending: Job?=null

    private fun install(a: LastAccount) {
        account=a
        name=a.name
        queue=if (a.session.isEmpty()) null else ScrobbleQueue(dir,name)
        pending=queue?.size() ?: 0
        state=if (queue==null) "signedOut" else "ready"
    }
    private fun current(): LastAccount {
        if (account==null) install(fetch())
        return account!!.also { if (it.session.isEmpty()) throw LastError(9) }
    }

    private fun schedule() {
        if (!enabled || !offline || retry?.isActive==true) return
        val wait=delayMs
        delayMs=minOf(900000L,delayMs*2)
        retry=scope.launch { delay(wait); retry=null; flush() }
    }
    private fun failure(e: Exception): Boolean {
        val code=(e as? LastError)?.code
        val retryable=e !is MusicError && (code==null || code in listOf(11,16,29))
        state=when {
            e is MusicError -> e.code
            code==9 -> "authRequired"
            retryable -> "offline"
            else -> "rejected"
        }
        return retryable
    }

    suspend fun login(start: Boolean) = lock.withLock {
        try {
            if (start) {
                val a=fetch()
                val token=api.call(a,"auth.getToken").getValue("token").jsonPrimitive.content
                require(token.matches(Regex("[a-zA-Z0-9_-]{1,128}")) && a.key.matches(Regex("[a-zA-Z0-9]+")))
                openBrowser("https://www.last.fm/api/auth/?api_key="+a.key+"&token="+token)
                auth=a to token
                state="authorizing"
            } else {
                val (a,token)=auth ?: throw MusicError("login_required")
                val session=api.call(a,"auth.getSession",mapOf("token" to token)).getValue("session").jsonObject
                val next=a.copy(name=session.getValue("name").jsonPrimitive.content,session=session.getValue("key").jsonPrimitive.content)
                require(next.name.isNotBlank() && next.session.isNotBlank())
                save(next)
                auth=null
                install(next)
            }
        } catch (e: LastError) {
            throw MusicError(when(e.code) {
                14 -> "authorization_pending"
                15 -> "token_expired"
                10,13,26 -> "invalid_credentials"
                else -> "lastfm_error"
            })
        }
    }

    suspend fun logout() = lock.withLock {
        val a=account ?: fetch()
        val empty=a.copy(name="",session="")
        save(empty)
        queue?.clear() ?: if (a.name.isNotBlank()) ScrobbleQueue(dir,a.name).clear() else Unit
        auth=null
        install(empty)
        lastSync=0
    }

    fun halt() {
        revision++
        enabled=false
        nowJob?.cancel()
        sending?.cancel()
        retry?.cancel()
    }
    fun now(p: Playing?) {
        nowJob?.cancel()
        if (p==null || !enabled) return
        nowJob=scope.launch {
            delay(600)
            lock.withLock {
                if (!enabled) return@withLock
                try {
                    val fields=lastFields(p,false).mapValues { it.value.jsonPrimitive.content }
                    api.call(current(),"track.updateNowPlaying",fields)
                    state="ready"
                } catch (e: Exception) {
                    ensureActive()
                    failure(e)
                }
            }
        }
    }
    fun flush(item: Playing?=null, generation: Long=revision) = scope.launch {
        lock.withLock {
            if (!enabled || generation!=revision) return@withLock
            sending=coroutineContext.job
            var count=0
            try {
                val a=current()
                val q=queue!!
                if (item!=null && offline) q.add(lastFields(item,true))
                pending=q.size()
                while (enabled && generation==revision) {
                    ensureActive()
                    val batch=if (offline) q.batch() else if (item!=null) listOf(lastFields(item,true)) else emptyList()
                    if (batch.isEmpty()) { state="ready"; break }
                    count=batch.size
                    val reply=api.call(a,"track.scrobble",batchFields(batch))
                    val attr=reply.field("scrobbles").field("@attr")
                    val accepted=attr.field("accepted").str()?.toIntOrNull() ?: throw LastError(11)
                    val filtered=attr.field("ignored").str()?.toIntOrNull() ?: throw LastError(11)
                    if (accepted+filtered!=count) throw LastError(11)
                    ignored+=filtered
                    lastSync=System.currentTimeMillis()/1000
                    state="ready"
                    delayMs=15000L
                    if (!offline) break
                    q.remove(count)
                    count=0
                    pending=q.size()
                    if (pending==0) break
                    delay(1000)
                }
            } catch (e: Exception) {
                ensureActive()
                if (failure(e)) schedule()
                else if (e is LastError && e.code==6 && count>0 && offline) {
                    queue?.remove(count)
                    pending=queue?.size() ?: 0
                }
            } finally { sending=null }
        }
    }
}
