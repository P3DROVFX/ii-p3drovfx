import kotlinx.serialization.json.*

// Index-based operations preserve duplicate tracks and their order.
class TrackQueue {
    private val ids = mutableListOf<String>()
    var index = -1
        private set
    var autoplay = false
    val current get() = ids.getOrNull(index)
    val nextId get() = ids.getOrNull(index+1)
    val size get() = ids.size
    fun contains(id: String) = id in ids

    fun replace(values: List<String>, start: Int) {
        require(values.size<=2000 && start in values.indices)
        values.forEach(::validPlayableId)
        ids.clear()
        ids.addAll(values)
        index=start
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
    fun remove(at: Int): Boolean {
        require(at in ids.indices)
        ids.removeAt(at)
        val changed = at==index
        if(at<index || index==size) index--
        return changed
    }
    fun state() = buildJsonObject {
        put("ids",JsonArray(ids.map(::JsonPrimitive))); put("index",index)
        put("autoplay",autoplay)
    }
}
