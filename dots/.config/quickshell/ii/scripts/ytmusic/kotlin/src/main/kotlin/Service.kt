// SPDX-License-Identifier: GPL-3.0
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.models.YouTubeLocale
import io.ktor.client.statement.HttpResponse
import kotlinx.coroutines.TimeoutCancellationException

/** Language and country asked of the service. env.sh works them out before the backend starts. */
internal object Region {
    val language = languageTag(System.getenv("II_MUSIC_LANG"))
    val country = System.getenv("II_MUSIC_COUNTRY")?.takeIf { it.matches(Regex("[A-Z]{2}")) } ?: "US"
    val locale get() = YouTubeLocale(country,language)
    override fun toString() = "$language-$country"
}

/** "pt_BR" as the service spells it. Only these languages change with the region. */
internal fun languageTag(raw: String?): String {
    val parts = raw.orEmpty().substringBefore('.').split('_','-')
    val language = parts[0].lowercase().takeIf { it.matches(Regex("[a-z]{2,3}")) } ?: return "en"
    val region = parts.getOrNull(1)?.uppercase().orEmpty()
    return when (language) {
        "zh" -> if (region in setOf("TW","HK","HANT")) "zh-TW" else "zh-CN"
        "pt" -> if (region=="PT") "pt-PT" else "pt"
        else -> language
    }
}

/** Only a refused login is an expired session: a service in trouble must not ask for a new one. */
internal fun statusError(status: Int): String? = when (status) {
    200 -> null
    401,403 -> "web_session_unavailable"
    429 -> "rate_limited"
    in 500..599 -> "server_error"
    else -> "request_failed"
}

internal fun HttpResponse.verify() { statusError(status.value)?.let { throw MusicError(it) } }

/** What went wrong with a request, for the app to say. */
internal fun requestError(e: Throwable): String {
    var t: Throwable? = e
    while (t != null) {
        when (t) {
            is MusicError -> return t.code
            is TimeoutCancellationException, is java.io.IOException, is java.nio.channels.UnresolvedAddressException -> return "network_error"
            is IllegalArgumentException -> return "invalid_request"
        }
        t = t.cause
    }
    return "request_failed"
}
