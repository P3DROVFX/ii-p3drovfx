import com.metrolist.innertubex.extraction.*
import kotlin.test.*
import kotlinx.coroutines.*

class ResolverTest {
    private fun refused(reason: StreamResolveException.Reason, vararg outcomes: String) = StreamResolveException(reason,"no",
        diagnostics=StreamDiagnostics(outcomes.map { StreamAttemptDiagnostic("C",null,"",it) },false))

    @Test fun unavailableIsNotBelievedAtFirst() = runBlocking {
        var tries = 0
        val got = firstThatPlays(listOf(
            { tries++; throw refused(StreamResolveException.Reason.UNAVAILABLE) },
            { tries++; error("still no") })) { tries++; "sound" }
        assertEquals("sound",got)
        assertEquals(3,tries)
    }

    @Test fun backupOnlyRunsWhenNeeded() = runBlocking {
        var backup = 0
        assertEquals("a",firstThatPlays(listOf({ "a" })) { backup++; "b" })
        assertEquals(0,backup)
        withTimeout(2000) {
            assertEquals("b",firstThatPlays(listOf({ delay(60_000); "a" }),50) { "b" })
            // The slow one may still win when the backup cannot help.
            assertEquals("a",firstThatPlays(listOf({ delay(200); "a" }),50) { error("no uv") })
        }
    }

    @Test fun ageLimitEndsItAndFirstFailureExplains() = runBlocking {
        var tries = 0
        assertFailsWith<StreamResolveException> { firstThatPlays<String>(listOf(
            { throw refused(StreamResolveException.Reason.AGE_RESTRICTED) }, { tries++; "x" })) { tries++; "y" } }
        assertEquals(0,tries)
        val e = assertFails { firstThatPlays<String>(listOf({ throw java.net.ConnectException() })) { error("no uv") } }
        assertEquals("network",failureCode(e))
    }

    @Test fun ageLimitIsAskedAgainWithTheAccount() = runBlocking {
        val limit = refused(StreamResolveException.Reason.AGE_RESTRICTED)
        var signed = 0
        assertEquals("a",orSigned({ "a" }) { signed++; "b" })
        assertFails { orSigned<String>({ throw refused(StreamResolveException.Reason.UNAVAILABLE) }) { signed++; "b" } }
        assertEquals(0,signed)
        assertEquals("b",orSigned({ throw limit }) { "b" })
        assertEquals("age_restricted",failureCode(assertFails { orSigned<String>({ throw limit }) { throw NoWebSession() } }))
        assertEquals("age_unconfirmed",failureCode(assertFails { orSigned<String>({ throw limit }) { throw limit } }))
    }

    @Test fun ytDlpVerdictEndsTheWait() = runBlocking {
        val gone = StreamResolveException.Reason.UNAVAILABLE
        assertEquals(gone,verdict("ERROR: [youtube] aaaaaaaaaaa: This video is unavailable"))
        assertEquals(StreamResolveException.Reason.AGE_RESTRICTED,verdict("Sign in to confirm your age"))
        assertNull(verdict("Sign in to confirm you're not a bot"))
        withTimeout(2000) {
            val e = assertFails { firstThatPlays<String>(listOf({ delay(60_000); "x" }),50) { throw refused(gone) } }
            assertEquals("unavailable",failureCode(e))
        }
    }

    @Test fun cancellingStopsTrying() = runBlocking {
        var tries = 0
        val job = launch { firstThatPlays<String>(listOf({ delay(10_000); "x" }, { tries++; "y" })) { tries++; "z" } }
        delay(50); job.cancelAndJoin()
        assertEquals(0,tries)
    }

    @Test fun removedOnlyWhenEveryClientWasHeard() {
        val gone = StreamResolveException.Reason.UNAVAILABLE
        assertEquals("unavailable",failureCode(refused(gone,"playability:UNPLAYABLE")))
        assertEquals("not_delivered",failureCode(refused(gone,"playability:UNPLAYABLE","request:InnerTubeHttpException")))
        assertEquals("age_restricted",failureCode(refused(StreamResolveException.Reason.AGE_RESTRICTED)))
        assertEquals("not_delivered",failureCode(IllegalStateException()))
    }
}
