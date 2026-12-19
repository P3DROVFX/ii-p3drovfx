import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import kotlin.test.*

class PlayerTest {
    private fun request(json: String) = Json.parseToJsonElement(json).jsonObject

    @Test fun idleAndInvalidInputsNeverResolve() = runBlocking {
        Player(true) { error("resolver must be lazy") }.use { player ->
            assertTrue(player.handle(request("""{"op":"status"}""")).getValue("idle").jsonPrimitive.boolean)
            assertFailsWith<IllegalArgumentException> {
                player.handle(request("""{"op":"play","videoId":"http://invalid"}"""))
            }
            assertFailsWith<IllegalArgumentException> {
                player.handle(request("""{"op":"volume","value":101}"""))
            }
            repeat(2) { player.handle(request("""{"op":"stop"}""")) }
        }
    }
}
