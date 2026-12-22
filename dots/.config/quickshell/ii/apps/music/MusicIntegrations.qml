pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.music

// State adapter for Discord and Last.fm integrations.
// No timers live here; the Preferences page calls refresh() on enter and periodically.
Singleton {
    id: root

    readonly property var defaultPrefs: ({
        discord: false,
        lastfm: false,
        private: false,
        podcasts: false,
        uploads: false,
        cover: true,
        album: true,
        progress: true,
        button: true,
        hidePaused: true,
        nowPlaying: true,
        scrobble: true,
        offline: true,
        discordId: ""
    })

    property var prefs: Object.assign({}, defaultPrefs)
    property var info: ({
        preferences: Object.assign({}, defaultPrefs),
        discordStatus: "off",
        lastfmStatus: "off",
        username: "",
        pending: 0,
        lastSync: 0,
        ignored: 0,
        silent: false
    })

    property bool ready: false
    property bool busy: false
    property bool awaitingAuthorization: false
    property string error: ""
    property string errorAction: ""
    property string action: ""

    property int _epoch: 0
    property int _refreshSeq: 0
    property bool _refreshing: false

    function _sanitizePrefs(raw) {
        const next = Object.assign({}, defaultPrefs);
        if (!raw || typeof raw !== "object")
            return next;
        for (const key of Object.keys(defaultPrefs)) {
            if (key === "discordId") {
                if (typeof raw[key] === "string")
                    next[key] = raw[key];
            } else if (typeof raw[key] === "boolean") {
                next[key] = raw[key];
            }
        }
        return next;
    }

    function _applyState(data) {
        if (!data || typeof data !== "object")
            return;
        const nextPrefs = _sanitizePrefs(data.preferences);
        prefs = nextPrefs;
        info = {
            preferences: nextPrefs,
            discordStatus: typeof data.discordStatus === "string" ? data.discordStatus : "off",
            lastfmStatus: typeof data.lastfmStatus === "string" ? data.lastfmStatus : "off",
            username: typeof data.username === "string" ? data.username : "",
            pending: typeof data.pending === "number" ? data.pending : 0,
            lastSync: typeof data.lastSync === "number" ? data.lastSync : 0,
            ignored: typeof data.ignored === "number" ? data.ignored : 0,
            silent: !!data.silent
        };
        ready = true;
    }

    function _setError(err, who) {
        error = typeof err === "string" && err.length > 0 ? err : "unknown";
        errorAction = who || "";
    }

    function _beginAction(name) {
        clearError();
        busy = true;
        action = name;
        return ++_epoch;
    }

    function _endAction(epoch) {
        if (epoch !== _epoch)
            return false;
        busy = false;
        action = "";
        return true;
    }

    function clearError(): void {
        error = "";
        errorAction = "";
    }

    function refresh(): void {
        if (busy || _refreshing)
            return;
        const epoch = _epoch;
        const seq = ++_refreshSeq;
        _refreshing = true;
        MusicStore.backend.call({ op: "integrations" }, result => {
            if (seq === _refreshSeq)
                _refreshing = false;
            if (busy || epoch !== _epoch || seq !== _refreshSeq)
                return;
            if (result?.ok) {
                _applyState(result.data);
                if (errorAction === "refresh")
                    clearError();
            } else if (!error || errorAction === "refresh") {
                _setError(result?.error, "refresh");
            }
        });
    }

    function save(changes): void {
        if (busy || !changes || typeof changes !== "object")
            return;
        const payload = {};
        for (const key of Object.keys(changes)) {
            if (!Object.prototype.hasOwnProperty.call(defaultPrefs, key))
                continue;
            const value = changes[key];
            if (key === "discordId") {
                if (typeof value !== "string")
                    continue;
                payload[key] = value.trim();
            } else if (typeof value === "boolean") {
                payload[key] = value;
            }
        }
        if (!Object.keys(payload).length)
            return;
        const failAction = Object.prototype.hasOwnProperty.call(payload, "lastfm") ? "lastfmSave" : "save";
        const epoch = _beginAction("save");
        MusicStore.backend.call({ op: "integrationsSet", preferences: payload }, result => {
            if (!_endAction(epoch))
                return;
            if (result?.ok)
                _applyState(result.data);
            else
                _setError(result?.error, failAction);
        });
    }

    function login(): void {
        if (busy)
            return;
        const epoch = _beginAction("login");
        MusicStore.backend.call({ op: "lastfmLogin" }, result => {
            if (!_endAction(epoch))
                return;
            if (result?.ok) {
                _applyState(result.data);
                awaitingAuthorization = true;
            } else {
                awaitingAuthorization = false;
                _setError(result?.error, "login");
            }
        });
    }

    function finish(): void {
        if (busy)
            return;
        const epoch = _beginAction("finish");
        MusicStore.backend.call({ op: "lastfmFinish" }, result => {
            if (epoch !== _epoch)
                return;
            if (!result?.ok) {
                _endAction(epoch);
                const code = typeof result?.error === "string" && result.error.length > 0 ? result.error : "unknown";
                if (code === "token_expired"
                        || code === "lastfm_not_configured"
                        || code === "invalid_credentials"
                        || code === "keyring_unavailable"
                        || code === "login_required"
                        || code === "silent_mode") {
                    awaitingAuthorization = false;
                }
                _setError(code, "finish");
                return;
            }
            _applyState(result.data);
            awaitingAuthorization = false;
            MusicStore.backend.call({ op: "integrationsSet", preferences: { lastfm: true } }, saveResult => {
                if (!_endAction(epoch))
                    return;
                if (saveResult?.ok)
                    _applyState(saveResult.data);
                else
                    _setError(saveResult?.error, "lastfmSave");
            });
        });
    }

    function cancelLogin(): void {
        if (action === "login" || action === "finish") {
            ++_epoch;
            busy = false;
            action = "";
        }
        if (errorAction === "login" || errorAction === "finish")
            clearError();
        awaitingAuthorization = false;
    }

    function logout(): void {
        if (busy)
            return;
        const epoch = _beginAction("logout");
        MusicStore.backend.call({ op: "lastfmLogout" }, result => {
            if (!_endAction(epoch))
                return;
            if (result?.ok) {
                awaitingAuthorization = false;
                _applyState(result.data);
            } else {
                _setError(result?.error, "logout");
            }
        });
    }

    function sync(): void {
        if (busy)
            return;
        const epoch = _beginAction("sync");
        MusicStore.backend.call({ op: "lastfmSync" }, result => {
            if (!_endAction(epoch))
                return;
            if (result?.ok)
                _applyState(result.data);
            else
                _setError(result?.error, "sync");
        });
    }
}
