import kotlinx.serialization.json.*

// Index-based operations preserve duplicate tracks and their order.
class TrackQueue {
    private val ids = mutableListOf<String>()
    var index = -1
        private set
    var autoplay = false
    var repeatMode = "off"
        private set
    val current get() = ids.getOrNull(index)
    val nextId get() = when {
        size == 0 -> null
        repeatMode == "one" && index in ids.indices -> null
        index + 1 < size -> ids[index + 1]
        repeatMode == "all" -> ids[0]
        else -> null
    }
    val size get() = ids.size
    fun idAt(at: Int): String = ids[at]
    fun contains(id: String) = id in ids

    fun setRepeatMode(mode: String) {
        require(mode in REPEAT_MODES)
        repeatMode = mode
    }

    fun nextTarget(automatic: Boolean): Int? = when {
        size == 0 -> null
        automatic && repeatMode == "one" && index in ids.indices -> index
        index + 1 < size -> index + 1
        repeatMode == "all" -> 0
        else -> null
    }

    fun previousTarget(): Int? = when {
        size == 0 -> null
        index > 0 -> index - 1
        repeatMode == "all" -> size - 1
        else -> 0
    }

    fun replace(values: List<String>, start: Int) {
        require(values.size<=2000 && start in values.indices)
        values.forEach(::validPlayableId)
        ids.clear()
        ids.addAll(values)
        index=start
    }
    fun replaceWindow(values: List<String>, start: Int, expectedIndex: Int) {
        require(values.size<=2000 && start in values.indices)
        require(index==expectedIndex && values[start]==current)
        values.forEach(::validPlayableId)
        ids.clear()
        ids.addAll(values)
        index=start
    }
    fun restore(values: List<String>, start: Int) {
        if (values.isEmpty()) {
            require(start == -1)
            ids.clear()
            index = -1
            return
        }
        replace(values, start)
    }
    fun insert(id: String, next: Boolean) {
        require(size<2000)
        ids.add(if(next) index+1 else size,validPlayableId(id))
    }
    fun select(target: Int): String {
        require(target in ids.indices)
        index=target
        return ids[target]
    }
    fun move(from: Int,to: Int) {
        require(from in ids.indices && to in ids.indices)
        ids.add(to,ids.removeAt(from))
        index = when {
            index==from -> to
            from<index && to>=index -> index-1
            from>index && to<=index -> index+1
            else -> index
        }
    }
    fun reorder(order: List<Int>) {
        require(order.size == ids.size)
        val seen = BooleanArray(ids.size)
        for (old in order) {
            require(old in ids.indices && !seen[old])
            seen[old] = true
        }
        val reordered = ArrayList<String>(ids.size)
        var nextIndex = -1
        for ((newPos, oldPos) in order.withIndex()) {
            reordered.add(ids[oldPos])
            if (oldPos == index) nextIndex = newPos
        }
        ids.clear()
        ids.addAll(reordered)
        index = nextIndex
    }
    fun remove(at: Int): Boolean {
        require(at in ids.indices)
        ids.removeAt(at)
        val changed = at==index
        if(at<index || index==size) index--
        return changed
    }
    fun state() = buildJsonObject {
        put("ids",JsonArray(ids.map(::JsonPrimitive))); put("index",index)
        put("autoplay",autoplay); put("repeatMode",repeatMode)
    }

    companion object {
        val REPEAT_MODES = setOf("off", "one", "all")
    }
}
