pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

// One JSONL process for the lifetime of the app. Only the adapter knows wire names.
QtObject {
    id: root

    readonly property string fake: Quickshell.env("MUSIC_FAKE") || ""
    // Test-only: MUSIC_FAKE=fixture serves the home from a saved JSON (MUSIC_FIXTURE).
    readonly property var fixture: {
        if (fake !== "fixture") return null;
        try {
            return JSON.parse(fixtureFile.text());
        } catch (_) {
            return null;
        }
    }
    readonly property FileView fixtureFile: FileView {
        path: root.fake === "fixture" ? Quickshell.env("MUSIC_FIXTURE") || "" : ""
        blockLoading: true
        printErrors: false
    }
    readonly property FileView pageFixture: FileView {
        blockLoading: true
        printErrors: false
    }
    // A backend that changed hands may still answer the other process: never reuse its numbers.
    property real serial: MusicHandoff.incoming ? Math.floor(Date.now() / 1000) : 0
    property var pending: ({})
    property bool started: false
    signal playbackEvent(var message)
    signal workerStarted()          // a fresh process: it knows none of the audio settings

    // The first time (and after an update that changed it) the backend is downloaded before it
    // answers: { state: downloading | building | failed, percent, reason }, null otherwise.
    property var setup: null
    readonly property bool preparing: ["downloading", "building"].includes(setup?.state)
    readonly property var region: ({ II_MUSIC_LANG: Translation.languageCode })

    function reply(data, error) {
        return { ok: !error, data: data, error: error || "", cursor: data?.cursor || "" };
    }

    function errorKind(code) {
        switch (code) {
        case "web_session_unavailable":
        case "web_login_required":
        case "login_required":
        case "auth_expired": return "expired";
        case "network_error": return "network";
        case "rate_limited":
        case "server_error": return "server";
        case "keyring_unavailable": return "keyring";
        case "not_cached": return "notCached";
        case "cursor_expired": return "cursor_expired";
        case "feedback_expired": return "feedback_expired";
        case "change_unconfirmed": return "unconfirmed";
        case "not_found": return "notFound";
        case "content_unavailable":
        case "busy": return "unavailable";
        default: return "unknown";
        }
    }

    function isSourceOp(op) {
        switch (op) {
        case "sources":
        case "sourceAddFolder":
        case "sourceRemoveFolder":
        case "sourceScan":
        case "sourceSettings":
        case "sourceProbe":
        case "sourceLogin":
        case "sourceQuick":
        case "sourceRemoveServer":
        case "sourceReconnect":
        case "sourceCatalog":
        case "sourcePlaylist":
        case "sourceLyrics":
        case "sourceRelated":
            return true;
        default:
            return false;
        }
    }

    function sourceErrorKind(code) {
        switch (code) {
        case "server_offline":
        case "offline":
        case "network":
        case "network_error":
        case "connection_error":
        case "connection_refused":
        case "timeout":
        case "invalid_url":
        case "invalid_path":
        case "auth_failed":
        case "invalid_credentials":
        case "unauthorized":
        case "session_expired":
        case "forbidden":
        case "quick_connect_disabled":
        case "quick_pending":
        case "authorization_pending":
        case "not_found":
        case "invalid_request":
        case "server_error":
        case "bad_response":
        case "already_exists":
        case "keyring_unavailable":
        case "unavailable":
            return code;
        default:
            return errorKind(code);
        }
    }

    function isIntegrationOp(op) {
        switch (op) {
        case "integrations":
        case "integrationsSet":
        case "lastfmLogin":
        case "lastfmFinish":
        case "lastfmLogout":
        case "lastfmSync":
            return true;
        default:
            return false;
        }
    }

    function integrationErrorKind(code) {
        switch (code) {
        case "authorization_pending":
        case "token_expired":
        case "lastfm_not_configured":
        case "invalid_credentials":
        case "keyring_unavailable":
        case "browser_unavailable":
        case "lastfm_error":
        case "login_required":
        case "discord_id_required":
        case "silent_mode":
        case "integration_disabled":
            return code;
        default:
            return errorKind(code);
        }
    }

    function session(cb) {
        if (fake) {
            Qt.callLater(() => cb(reply({ signedIn: fake === "expired" || fake === "fixture" })));
            return;
        }
        request({ op: "account" }, cb);
    }

    // stale: what the home showed last time, at once, or an error.
    function home(filterId, cb, refresh, stale) {
        if (typeof filterId === "function") {
            cb = filterId;
            filterId = "";
        }
        if (fake) {
            if (stale) {
                Qt.callLater(() => cb(reply(null, "notCached")));
                return;
            }
            if (fake === "loading") return;
            if (fixture) {
                Qt.callLater(() => cb(reply(fixture)));
                return;
            }
            const error = fake === "expired" ? "expired" : fake === "error" ? "network" : "";
            Qt.callLater(() => cb(reply({ sections: [], filters: [], partial: fake === "partial" }, error)));
            return;
        }
        // whole: every section already fetched; feedCursor continues after them (MusicHomeFeed).
        request(Object.assign({ op: "home", filter: filterId || "", whole: true }, refresh ? { refresh: true } : {}, stale ? { stale: true } : {}), cb);
    }

    function library(section, limit, cb) {
        if (typeof limit === "function") {
            cb = limit;
            limit = 30;
        }
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply([])); });
            return;
        }
        request({ op: "library", section: section || "playlists", limit: limit || 30 }, cb || function() {});
    }

    function browse(page, args, filter, cursor, cb) {
        // Fixture mode serves library/liked/history pages from MUSIC_FIXTURE_DIR (page_<section>).
        if (fake && !(fake === "fixture" && ["library", "liked", "history"].includes(page))) {
            Qt.callLater(() => cb(reply([])));
            return;
        }
        const params = { op: page, limit: 50 };
        switch (page) {
        case "library":
        case "liked":
        case "history":
            params.op = "page";
            params.section = page === "library" ? filter || "songs" : page;
            break;
        case "playlist":
            params.op = "page";
            params.playlistId = args.id;
            break;
        case "search":
            params.query = args.q;
            params.filter = filter || "songs";
            break;
        case "album":
        case "artist":
            params.browseId = args.id;
            break;
        case "account":
            params.op = "profile";
            break;
        case "explore": break;
        default: Qt.callLater(() => cb(reply(null, "notFound"))); return;
        }
        if (cursor) params.cursor = cursor;
        if (args?.refresh) params.refresh = true;
        if (args?.stale) params.stale = true;
        if (fake) {
            call(params, cb);
            return;
        }
        request(params, cb);
    }

    function createPlaylist(title, cb, description) {
        const params = { op: "playlistCreate", title: title };
        if (description) params.description = description;
        call(params, cb);
    }

    // Generic op for every screen past the home. Fixture mode reads
    // MUSIC_FIXTURE_DIR/<name>.json (a raw {"result"|"error"} line), named by fixtureName().
    function call(params, cb) {
        cb = cb || function() {};
        if (fake) {
            if (fake === "loading") return;
            if (fake !== "fixture") {
                if (fake === "empty") {
                    const op = params?.op;
                    if (op === "repeatMode") {
                        Qt.callLater(() => cb(reply({ mode: params.mode })));
                        return;
                    }
                    if (op === "queueRestore") {
                        Qt.callLater(() => cb(reply({ ids: params.ids || [], index: params.index ?? 0 })));
                        return;
                    }
                    if (op === "queueReorder") {
                        Qt.callLater(() => cb(reply({ ok: true })));
                        return;
                    }
                    if (op === "queueSelect") {
                        Qt.callLater(() => cb(reply({ index: params.index ?? 0, position: params.position ?? 0 })));
                        return;
                    }
                }
                Qt.callLater(() => cb(reply(null, fake === "expired" ? "expired" : fake === "error" ? "network" : "unavailable")));
                return;
            }
            const msg = readFixture(fixtureName(params));
            const op = params?.op;
            const err = msg?.error
                ? (root.isIntegrationOp(op) ? integrationErrorKind(msg.error)
                    : root.isSourceOp(op) ? sourceErrorKind(msg.error)
                    : errorKind(msg.error))
                : "";
            Qt.callLater(() => cb(msg ? (err ? reply(null, err) : reply(msg.result)) : reply(null, "notFound")));
            return;
        }
        request(Object.assign({}, params), cb);
    }

    function fixtureName(params) {
        switch (params.op) {
        case "page": return params.section ? "page_" + params.section : "playlist";
        case "library": return "library_" + (params.section || "playlists");
        case "search": return "search_" + (params.filter || "songs");
        case "releases": return "releases_" + (params.section || "albums");
        case "feed": return "feed_" + (params.source || "home");
        case "playlistPermissions": return "perm";
        default: return params.op;
        }
    }

    function readFixture(name) {
        const dir = Quickshell.env("MUSIC_FIXTURE_DIR") || "";
        if (!dir) return null;
        pageFixture.path = dir + "/" + name + ".json";
        // Two reads in one tick otherwise return the previous file's text.
        pageFixture.reload();
        pageFixture.waitForJob();
        try {
            return JSON.parse(pageFixture.text());
        } catch (_) {
            return null;
        }
    }

    // Account writes (§6.8): only after an explicit user action.
    function like(videoId, enabled, cb) { call({ op: "like", videoId: videoId, enabled: enabled }, cb); }
    function saveAlbum(browseId, enabled, cb) { call({ op: "saveAlbum", browseId: browseId, enabled: enabled }, cb); }
    function subscribe(browseId, enabled, cb) { call({ op: "subscribe", browseId: browseId, enabled: enabled }, cb); }
    function playlistEdit(playlistId, title, description, cb) {
        const params = { op: "playlistEdit", playlistId: playlistId };
        if (title) params.title = title;
        if (description) params.description = description;
        call(params, cb);
    }
    function playlistAdd(playlistId, videoId, cb) { call({ op: "playlistAdd", playlistId: playlistId, videoId: videoId }, cb); }
    function playlistRemove(playlistId, videoId, setVideoId, cb) {
        call({ op: "playlistRemove", playlistId: playlistId, videoId: videoId, setVideoId: setVideoId }, cb);
    }
    function playlistDelete(playlistId, cb) { call({ op: "playlistDelete", playlistId: playlistId, confirm: playlistId }, cb); }
    function feedback(feedbackId, cb) { call({ op: "feedback", feedbackId: feedbackId }, cb); }
    function historySync(enabled, cb) { call({ op: "historySync", enabled: enabled }, cb); }
    function logout(webOnly, cb) { call({ op: webOnly ? "webLogout" : "logout" }, cb); }

    function signIn() {
        if (!fake) login.running = true;
    }

    signal loginOpened()
    signal loginFinished(int code)      // 0 saved, 10 closed, 11 nobody finished it, else it never opened
    readonly property Process login: Process {
        command: [Directories.scriptPath + "/ytmusic/web-login.py"]
        environment: root.region
        stdout: SplitParser { onRead: data => { if (data.trim() === "opened") root.loginOpened(); } }
        onExited: code => root.loginFinished(code)
    }

    function play(ids, startIndex, cb) {
        if (fake) {
            Qt.callLater(() => {
                if (cb) cb(reply({ ids: ids, index: startIndex }));
                playbackEvent({ event: "loaded", videoId: ids[startIndex] || "" });
            });
            return;
        }
        if (ids.length === 1 && startIndex === 0)
            request({ op: "play", videoId: ids[0] }, cb || function() {});
        else
            request({ op: "queueSet", ids: ids, index: startIndex }, cb || function() {});
    }

    function queueSelect(index, cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ index: index })); });
            return;
        }
        request({ op: "queueSelect", index: index }, cb || function() {});
    }

    function pause(cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ paused: true })); });
            return;
        }
        request({ op: "pause" }, cb || function() {});
    }

    function resume(cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ paused: false })); });
            return;
        }
        request({ op: "resume" }, cb || function() {});
    }

    function stop(cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ stopped: true })); });
            return;
        }
        request({ op: "stop" }, cb || function() {});
    }

    function seek(seconds, cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ position: seconds })); });
            return;
        }
        request({ op: "seek", value: seconds }, cb || function() {});
    }

    function next(cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ ok: true })); });
            return;
        }
        request({ op: "next" }, cb || function() {});
    }

    function previous(cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ ok: true })); });
            return;
        }
        request({ op: "previous" }, cb || function() {});
    }

    function setVolume(percent, cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ volume: percent })); });
            return;
        }
        request({ op: "volume", value: Math.round(percent) }, cb || function() {});
    }

    function status(cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({})); });
            return;
        }
        request({ op: "status" }, cb || function() {});
    }

    function setAutoplay(enabled, cb) {
        const value = Boolean(enabled);
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ autoplay: value })); });
            return;
        }
        request({ op: "autoplay", enabled: value }, cb || function() {});
    }

    function queueMove(fromIndex, toIndex, cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ ok: true })); });
            return;
        }
        request({ op: "queueMove", from: fromIndex, to: toIndex }, cb || function() {});
    }

    function queueRemove(index, cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ ok: true })); });
            return;
        }
        request({ op: "queueRemove", index: index }, cb || function() {});
    }

    function queueInsert(videoId, nextFlag, cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ ok: true })); });
            return;
        }
        request({ op: "queueInsert", videoId: videoId, next: !!nextFlag }, cb || function() {});
    }

    function openVideo(enabled, cb) {
        if (fake) {
            Qt.callLater(() => { if (cb) cb(reply({ ok: true })); });
            return;
        }
        request({ op: "video", enabled: !!enabled }, cb || function() {});
    }

    function request(payload, cb) {
        if (closing) return;    // or it would start a backend again
        const id = ++serial;
        payload.id = id;
        // The endless home goes one request at a time: a lost one must not hold the page for long.
        const patience = payload.op === "feed" || payload.scope === "mood" ? 25000 : 90000;
        pending[id] = {
            cb: cb,
            line: JSON.stringify(payload) + "\n",
            deadline: Date.now() + patience,
            cancels: patience < 90000,
            errorScope: isIntegrationOp(payload.op) ? "integration" : isSourceOp(payload.op) ? "source" : ""
        };
        watchdog.start();
        if (started)
            send(id);
        else if (root.attachPath)
            link.connected = true;
        else if (!worker.running)
            worker.running = true;
    }

    function send(id) {
        const item = pending[id];
        if (item?.line) {
            if (link.connected) {
                link.write(item.line);
                link.flush();
            } else worker.write(item.line);
            item.line = "";
        }
    }

    function finish(id, result) {
        const item = pending[id];
        if (!item) return;
        delete pending[id];
        if (!Object.keys(pending).length) watchdog.stop();
        item.cb(result);
    }

    function receive(line) {
        if (closing) return;
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (_) {
            return; // Never log account data or a raw backend line.
        }
        if (msg?.event === "backendSetup") {
            setup = msg.state === "ready" ? null : { state: msg.state, percent: msg.percent || 0, reason: msg.reason || "" };
            // Whatever is waiting gets its full time once the backend can answer.
            for (const id of Object.keys(pending)) pending[id].deadline = Date.now() + 90000;
        } else if (msg?.event)
            playbackEvent(msg);
        else if (msg && typeof msg.id === "number") {
            const item = pending[msg.id];
            const err = msg.error
                ? (item?.errorScope === "integration" ? integrationErrorKind(msg.error)
                    : item?.errorScope === "source" ? sourceErrorKind(msg.error)
                    : errorKind(msg.error))
                : "";
            finish(msg.id, err ? reply(null, err) : reply(msg.result));
        }
    }

    readonly property Timer watchdog: Timer {
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.preparing) return;
            const now = Date.now();
            for (const id of Object.keys(root.pending)) {
                if (root.pending[id].deadline > now) continue;
                // Off the backend's queue too, or the next one waits behind it.
                if (root.pending[id].cancels && !root.pending[id].line) root.request({ op: "cancel", target: Number(id) }, () => {});
                root.finish(id, root.reply(null, "unavailable"));
            }
        }
    }

    // The backend of the process that left (MusicHandoff). If it goes away, the next request
    // starts one of our own.
    property string attachPath: MusicHandoff.incoming?.socket || ""
    readonly property bool attached: link.connected
    readonly property Socket link: Socket {
        id: link
        path: root.attachPath
        parser: SplitParser { onRead: data => root.receive(data) }
        onConnectedChanged: {
            root.started = connected;
            if (connected) {
                root.workerStarted();
                for (const id of Object.keys(root.pending)) root.send(id);
                return;
            }
            root.attachPath = "";
            for (const id of Object.keys(root.pending))
                root.finish(id, root.reply(null, "unavailable"));
        }
        onError: if (!root.started) Qt.quit()   // nobody there: the other process kept the music
    }

    readonly property Process worker: Process {
        command: [Directories.scriptPath + "/ytmusic/music"]
        environment: root.region
        stdinEnabled: true
        stdout: SplitParser { onRead: data => root.receive(data) }
        onStarted: {
            root.started = true;
            root.setup = null;
            root.workerStarted();
            for (const id of Object.keys(root.pending)) root.send(id);
        }
        onExited: {
            root.started = false;
            if (root.closing) return;
            if (root.preparing) root.setup = { state: "failed", percent: 0, reason: "unknown" };
            const error = !root.setup ? "unavailable" : root.setup.reason === "offline" ? "network" : "backend";
            for (const id of Object.keys(root.pending))
                root.finish(id, root.reply(null, error));
            root.workerLost();
        }
    }

    property bool closing: false
    signal workerLost()             // it ended by itself, and the music with it
    function shutdown(): void {
        closing = true;
        watchdog.stop();
        pending = {};
        link.connected = false;
        worker.stdinEnabled = false;
    }
}
