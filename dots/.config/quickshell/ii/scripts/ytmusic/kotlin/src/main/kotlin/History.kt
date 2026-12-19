// SPDX-License-Identifier: GPL-3.0
import kotlinx.serialization.json.*

// Count actual playback, excluding pauses, buffering and discontinuities.
class HistoryProgress {
    private var last: Double? = null
    private var listened = 0.0
    private var submitted = false

    fun interrupt() { last=null }

    internal fun accumulate(position: Double?): Double {
        val previous = last
        last = position
        if (position==null || previous==null) return listened
        val delta = position-previous
        if (delta>0 && delta<=2) listened+=delta
        return listened
    }

    fun observe(position: Double?, duration: Double?): Boolean {
        if (submitted) return false
        accumulate(position)
        val threshold = if (duration!=null && duration>0) minOf(30.0,duration/2) else 30.0
        if (listened<threshold) return false
        submitted=true
        return true
    }
}

internal suspend fun recordPlay(worker: String, id: String): Boolean =
    Bridge(worker,true).use { bridge ->
        val result = bridge.send(buildJsonObject { put("op","_recordHistory"); put("videoId",id) })
        result.field("result").field("accepted")==JsonPrimitive(true)
    }
