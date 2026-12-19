// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.models.YouTubeClient
import io.ktor.client.statement.bodyAsText
import kotlinx.serialization.json.*
import java.util.UUID

internal fun filters(data: JsonElement) = JsonArray(data.nodes("chipCloudChipRenderer").mapNotNull { chip ->
    val endpoint = chip.field("navigationEndpoint").field("browseEndpoint")
    if (endpoint.field("browseId").str() != "FEmusic_home") return@mapNotNull null
    val params = endpoint.field("params").str() ?: return@mapNotNull null
    buildJsonObject {
        put("title",chip.field("text").label())
        put("params",params)
        put("selected",chip.field("isSelected")==JsonPrimitive(true))
    }
}.toList())

// Keep service tokens out of QML. An action belongs to one login and one video.
class HomeActions {
    private data class Action(val owner: String, val id: String, val token: String,
                              val undo: String?, val deadline: Long)
    private val actions = linkedMapOf<String,Action>()
    fun clear() = actions.clear()

    private fun save(value: Action): String {
        if (actions.size>=512) actions.remove(actions.keys.first())
        return UUID.randomUUID().toString().also { actions[it]=value }
    }

    fun decorate(owner: String, raw: JsonElement, item: JsonObject): JsonObject {
        val id = item["videoId"].str() ?: return item
        val menu = raw.nodes("menuServiceItemRenderer").firstOrNull {
            it.field("icon").field("iconType").str()=="NOT_INTERESTED"
        }
        val endpoint = menu.field("serviceEndpoint").field("feedbackEndpoint")
        val token = endpoint.field("feedbackToken").str() ?: return item
        val undo = endpoint.field("actions").nodes("feedbackEndpoint").firstOrNull().field("feedbackToken").str()
        val key = save(Action(owner,id,token,undo,System.nanoTime()+600_000_000_000L))
        return JsonObject(item + ("feedbackId" to JsonPrimitive(key)))
    }

    internal suspend fun apply(owner: String, key: String, send: suspend (String)->Boolean): JsonObject {
        val action = actions[key]?.takeIf { it.owner==owner && it.deadline>System.nanoTime() }
            ?: throw MusicError("feedback_expired")
        actions.remove(key)
        if (!send(action.token)) throw MusicError("change_unconfirmed")
        return buildJsonObject {
            put("videoId",action.id)
            action.undo?.let { put("undoId",save(action.copy(token=it,undo=null))) }
        }
    }

    suspend fun submit(session: WebSession.Session, key: String) = apply(session.owner,key) { token ->
        val res = session.api.feedback(YouTubeClient.WEB_REMIX,listOf(token))
        val data = Json.parseToJsonElement(res.bodyAsText())
        res.status.value==200 && data.field("error")==null &&
            data.nodes("isProcessed").any { it==JsonPrimitive(true) }
    }
}
