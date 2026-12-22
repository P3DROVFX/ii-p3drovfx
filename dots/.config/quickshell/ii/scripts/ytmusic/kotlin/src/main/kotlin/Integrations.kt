// SPDX-License-Identifier: GPL-3.0
import java.nio.file.Files
import java.nio.file.Path
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

internal fun JsonObject.on(key: String) = this[key]==JsonPrimitive(true)

internal class Integrations(private val silent: Boolean, private val setup: Boolean=false,
                            private val dir: Path=stateDir()) : AutoCloseable {
    private val scope=CoroutineScope(SupervisorJob()+Dispatchers.IO+CoroutineExceptionHandler { _,_ -> })
    private val discord=DiscordPresence(scope)
    private val last=LastFm(scope,dir=dir)
    private val file=dir.resolve("settings.json")
    private val defaults=buildJsonObject {
        for (key in listOf("discord","lastfm","private","podcasts","uploads")) put(key,false)
        for (key in listOf("cover","album","progress","button","hidePaused","nowPlaying","scrobble","offline")) put(key,true)
        put("discordId",DEFAULT_DISCORD_ID)
    }
    private fun validate(base: JsonObject, changes: JsonObject): JsonObject {
        val normalized=changes.toMutableMap()
        for ((k,v) in changes) {
            require(k in defaults)
            if (k=="discordId") {
                require(v.jsonPrimitive.isString && v.str().orEmpty().matches(Regex("([0-9]{16,20})?")))
                if (v.str().isNullOrBlank()) normalized[k]=JsonPrimitive(DEFAULT_DISCORD_ID)
            } else require(v==JsonPrimitive(true) || v==JsonPrimitive(false))
        }
        return JsonObject(base+normalized)
    }
    private fun persisted(value: JsonObject): JsonObject =
        if (value["discordId"].str()==DEFAULT_DISCORD_ID) JsonObject(value-"discordId") else value
    @Volatile private var prefs=runCatching {
        validate(defaults,Json.parseToJsonElement(Files.readString(file)).jsonObject)
    }.getOrDefault(defaults)
    val privateMode get()=prefs.on("private")
    private val disabled get()=silent || setup || privateMode
    val index=TrackIndex()
    private var tracker=PlaybackTracker()
    private var current: Playing?=null
    private var shared: Playing?=null
    private var recorded=false

    init { applyPrefs() }
    private fun allowed(t: TrackInfo) = !disabled && t.title.isNotBlank() && when(t.kind) {
        "episode" -> prefs.on("podcasts")
        "upload" -> prefs.on("uploads")
        else -> true
    }

    private fun applyPrefs() {
        last.halt()
        shared=null
        last.offline=prefs.on("offline")
        last.enabled=!disabled && prefs.on("lastfm")
        if (last.enabled && prefs.on("scrobble")) last.flush()
        publish()
    }

    fun save(changes: JsonObject) {
        val next=validate(prefs,changes)
        writePrivate(file,persisted(next).toString())
        synchronized(this) {
            if (listOf("private","lastfm","scrobble","podcasts","uploads").any { next[it]!=prefs[it] }) tracker=PlaybackTracker()
            prefs=next
            applyPrefs()
        }
    }
    @Synchronized fun status() = buildJsonObject {
        put("preferences",prefs)
        put("discordStatus",discord.status)
        put("lastfmStatus",last.state)
        put("username",last.name)
        put("pending",last.pending)
        put("lastSync",last.lastSync)
        put("ignored",last.ignored)
        put("silent",silent)
    }
    suspend fun command(op: String,req: JsonObject): JsonObject {
        when(op) {
            "integrationsSet" -> save(requireNotNull(req["preferences"] as? JsonObject))
            "lastfmLogin","lastfmFinish" -> {
                if (silent) throw MusicError("silent_mode")
                last.login(op=="lastfmLogin")
                if (op=="lastfmFinish") synchronized(this) {
                    tracker=PlaybackTracker()
                    applyPrefs()
                }
            }
            "lastfmLogout" -> {
                if (silent) throw MusicError("silent_mode")
                save(buildJsonObject { put("lastfm",false) })
                last.logout()
            }
            "lastfmSync" -> {
                if (!last.enabled || !prefs.on("scrobble")) throw MusicError("integration_disabled")
                last.flush()
            }
        }
        return status()
    }

    @Synchronized fun begin(info: TrackInfo, selected: Boolean) {
        tracker=PlaybackTracker()
        recorded=false
        current=Playing(info.enrich(index.get(info.id)),0,0.0,false,selected)
    }
    @Synchronized fun metadata(info: TrackInfo) {
        index.put(info)
        val p=current ?: return
        if (info.id==p.track.id) {
            current=p.copy(track=p.track.enrich(info))
            publish()
        }
    }
    @Synchronized fun observe(position: Double?, duration: Double?, paused: Boolean) {
        val p=current ?: return
        if (paused || position==null || position<=0 || !position.isFinite()) return
        val now=System.currentTimeMillis()/1000
        val song=if (duration!=null && duration.isFinite() && duration>0) p.track.copy(seconds=duration) else p.track
        val updated=p.copy(track=song,timestamp=p.timestamp.takeIf { it>0 } ?: now,position=position,paused=false)
        current=updated
        if (p.timestamp==0L || p.track!=song || p.paused || kotlin.math.abs(position-p.position)>2) publish()
        if (!recorded && last.enabled && prefs.on("scrobble") && allowed(song) && song.artist.isNotBlank()) {
            tracker.start(now)
            if (tracker.observe(position,song.seconds)) {
                recorded=true
                last.flush(updated.copy(timestamp=tracker.timestamp()))
            }
        }
    }
    @Synchronized fun interrupt(paused: Boolean, position: Double?=null) {
        tracker.interrupt()
        val p=current ?: return
        current=p.copy(paused=paused,position=position ?: p.position)
        publish()
    }
    @Synchronized fun end() {
        current=null
        tracker=PlaybackTracker()
        publish()
    }
    private fun publish() {
        val p=current?.takeIf { it.timestamp>0 && allowed(it.track) }
        val previous=shared
        shared=p
        discord.set(p?.takeIf { prefs.on("discord") && !(it.paused && prefs.on("hidePaused")) },prefs)
        val notify=p?.takeIf { !it.paused && it.track.artist.isNotBlank() && prefs.on("nowPlaying") && last.enabled }
        if (notify==null || previous?.track!=p.track || previous.paused || previous.timestamp!=p.timestamp)
            last.now(notify)
    }
    override fun close() {
        last.halt()
        scope.cancel()
    }
    companion object {
        const val DEFAULT_DISCORD_ID="1583727918188601346"
        val operations=setOf("integrations","integrationsSet","lastfmLogin","lastfmFinish","lastfmLogout","lastfmSync")
    }
}
