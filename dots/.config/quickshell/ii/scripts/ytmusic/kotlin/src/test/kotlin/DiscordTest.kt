// SPDX-License-Identifier: GPL-3.0
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.ServerSocketChannel
import java.nio.channels.SocketChannel
import java.nio.file.Files
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import kotlin.test.*

class DiscordTest {
    private fun bytes(n: Int) = ByteBuffer.allocate(n).order(ByteOrder.LITTLE_ENDIAN)
    private fun SocketChannel.receive(op: Int): JsonObject {
        fun read(n: Int): ByteBuffer {
            val b=bytes(n)
            while(b.hasRemaining()) check(read(b)>=0)
            return b.flip()
        }
        val h=read(8)
        assertEquals(op,h.int)
        return Json.parseToJsonElement(read(h.int).array().decodeToString()).jsonObject
    }
    private fun SocketChannel.reply(op: Int,data: String) {
        val body=data.toByteArray()
        val buf=bytes(8+body.size).putInt(op).putInt(body.size).put(body).flip()
        while (buf.hasRemaining()) write(buf)
    }
    private fun SocketChannel.expectActivity(): JsonElement {
        val msg=receive(1)
        assertEquals("SET_ACTIVITY",msg["cmd"].str())
        reply(1,buildJsonObject { put("nonce",msg.getValue("nonce")) }.toString())
        return msg.getValue("args").jsonObject.getValue("activity")
    }
    @Test fun rpcPingReconnectAndClear() = runBlocking {
        val dir=Files.createTempDirectory("mock-discord")
        val address=dir.resolve("ipc")
        val scope=CoroutineScope(SupervisorJob()+Dispatchers.IO)
        val client=DiscordPresence(scope,address)
        val prefs=buildJsonObject { put("discordId","123456789012345678") }
        val p=Playing(TrackInfo("abcdefghijk","Test","Example"),100,1.0,false,true)
        try {
            ServerSocketChannel.open(StandardProtocolFamily.UNIX).use { server ->
                server.bind(UnixDomainSocketAddress.of(address))
                client.set(p,prefs)
                withTimeout(9000) {
                    runInterruptible(Dispatchers.IO) {
                        repeat(2) { attempt ->
                            server.accept().use { socket ->
                                assertEquals(prefs["discordId"],socket.receive(0)["client_id"])
                                socket.reply(3,"{}")
                                assertEquals(0,socket.receive(4).size)
                                socket.reply(1,"""{"evt":"READY"}""")
                                assertEquals("Test",socket.expectActivity().field("details").str())
                                if (attempt==1) {
                                    client.set(null,prefs)
                                    assertEquals(JsonNull,socket.expectActivity())
                                }
                            }
                        }
                    }
                }
            }
        } finally {
            scope.cancel()
            dir.toFile().deleteRecursively()
        }
    }
}
