pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.services
import qs.music

// Shared source manager for Online, Local folders and Jellyfin servers.
// Contract: Kotlin JSONL ops sources, sourceAddFolder, sourceRemoveFolder, sourceScan,
// sourceSettings, sourceProbe, sourceLogin, sourceQuick, sourceRemoveServer,
// sourceReconnect, sourceCatalog, sourcePlaylist.
// Events: sourcesUpdated, sourceScanProgress {scanning, current, total}.
Singleton {
    id: root

    // "online" | "local" | "server" (empty placeholder when no servers configured) | serverId (starts with "jf-")
    property string current: "online"
    property bool initialized: false

    readonly property bool online: current === "online"
    readonly property bool local: current === "local"
    readonly property bool isServer: !online && !local
    readonly property bool serverEmpty: isServer && !currentServer && (servers || []).length === 0

    // Persisted startup preference: "last" | "online" | "local" | serverId
    property string startup: MusicStore.sourceStartup || "last"
    onStartupChanged: {
        const clean = String(startup || "last").trim() || "last";
        if (clean !== startup) {
            startup = clean;
            return;
        }
        if (MusicStore.sourceStartup !== clean)
            MusicStore.sourceStartup = clean;
    }

    property var folders: []
    property var servers: []
    property var settings: ({
        watch: true,
        lyrics: true,
        covers: true,
        skipShort: true,
        quality: "original",
        report: false
    })
    property bool scanning: false
    property int scanCurrent: 0
    property int scanTotal: 0
    property bool loading: false
    property string error: ""

    // Active catalog when !online
    property var tracks: []
    property var playlists: []
    property var history: []
    property var tracksById: ({})
    property string loadedCatalogSource: ""
    property int catalogSeq: 0
    property int sourcesSeq: 0
    property bool sourcesLoaded: false

    // UI mount signals handled by MusicShell
    signal addServerRequested(string serverId)
    signal addFolderRequested()
    signal catalogUpdated(string sourceId)
    signal sourcesUpdated()

    readonly property var currentServer: serverById(current)
    readonly property bool currentOffline: isServer && !!currentServer?.offline
    readonly property int localTrackCount: {
        let total = 0;
        for (const f of (folders || []))
            total += Number(f?.count || 0);
        return total;
    }
    readonly property string name: {
        if (online) return Translation.tr("Online");
        if (local) return Translation.tr("Local");
        if (currentServer?.name) return String(currentServer.name);
        return Translation.tr("Server");
    }

    function sourceKindOf(videoId): string {
        const id = String(videoId || "");
        if (id.startsWith("local:")) return "local";
        if (id.startsWith("jf-")) {
            const idx = id.indexOf(":");
            return idx > 0 ? id.slice(0, idx) : id;
        }
        return "online";
    }

    function isOnlineTrack(item): bool {
        const id = typeof item === "string" ? item : String(item?.videoId || item?.id || "");
        if (!id) return root.online;
        return sourceKindOf(id) === "online";
    }

    function isLocalTrack(item): bool {
        const id = typeof item === "string" ? item : String(item?.videoId || item?.id || "");
        return sourceKindOf(id) === "local";
    }

    function isServerTrack(item): bool {
        const id = typeof item === "string" ? item : String(item?.videoId || item?.id || "");
        const k = sourceKindOf(id);
        return k !== "online" && k !== "local";
    }

    function serverById(id: string): var {
        if (!id || id === "online" || id === "local" || id === "server") return null;
        for (const s of (servers || [])) {
            if (s && s.id === id) return s;
        }
        return null;
    }

    function trackById(videoId: string): var {
        return videoId ? (tracksById[videoId] ?? null) : null;
    }

    function isValidSourceId(id: string): bool {
        if (id === "online" || id === "local" || id === "server") return true;
        if (id.startsWith("jf-")) return !sourcesLoaded || !!serverById(id);
        return false;
    }

    function clearCatalogState(): void {
        ++root.catalogSeq;
        root.loading = false;
        root.error = "";
        root.loadedCatalogSource = "";
        root.tracks = [];
        root.playlists = [];
        root.history = [];
        root.tracksById = ({});
    }

    function select(id: string, skipToast): void {
        let target = String(id || "").trim();
        if (!target) return;
        if (target === "server") {
            if ((servers || []).length > 0)
                target = servers[0].id;
            // else keep target = "server" so empty-server background is shown
        }
        if (target === root.current) return;
        if (!isValidSourceId(target)) {
            if (target.startsWith("jf-") && (servers || []).length === 0)
                target = "server";
            else
                target = "online";
        }
        const previous = root.current;
        // Invalidate all in-flight requests and clear stale catalog BEFORE changing source.
        ++root.sourcesSeq;
        clearCatalogState();
        if (target !== "local") {
            root.scanCurrent = 0;
            root.scanTotal = 0;
        }
        root.current = target;
        if (target !== "server")
            MusicStore.lastSource = target;

        if (MusicStore.nowPlayingOpen)
            MusicStore.nowPlayingOpen = false;
        // Always reset navigation stack, even if already on "home".
        MusicNav.reset("home");

        if (target === "online") {
            MusicStore.ensureOnlineLoaded();
        } else if (target !== "server") {
            loadCatalog(target);
        }

        if (!skipToast && target !== "server") {
            const label = target === "online" ? Translation.tr("Online")
                : target === "local" ? Translation.tr("Local")
                : String(serverById(target)?.name || Translation.tr("Server"));
            const msg = MusicPlayer.hasTrack
                ? Translation.tr("Now in %1. The current song keeps playing.").arg(label)
                : Translation.tr("Now in %1.").arg(label);
            MusicStore.toast(msg, target === "local" ? "hard_drive" : target === "online" ? "language" : "dns",
                "info", Translation.tr("Undo"), () => root.select(previous, true));
        }
    }

    function openSettings(): void {
        if (MusicStore.nowPlayingOpen)
            MusicStore.nowPlayingOpen = false;
        MusicNav.go("sources");
    }

    function addServer(optionalServerId): void {
        addServerRequested(String(optionalServerId || ""));
    }

    function addFolder(): void {
        addFolderRequested();
    }

    function openServerMenu(anchor): void {
        const g1 = (root.servers || []).map(s => ({
            icon: s.offline ? "cloud_off" : "dns",
            label: String(s.name || Translation.tr("Server")),
            badge: s.id === root.current
                ? Translation.tr("Current")
                : (s.offline ? Translation.tr("Offline") : ""),
            danger: Boolean(s.offline && s.id !== root.current),
            run: () => root.select(s.id)
        }));
        const g2 = [
            { icon: "add", label: Translation.tr("Add server"), run: () => root.addServer("") },
            { icon: "tune", label: Translation.tr("Manage sources"), run: () => root.openSettings() }
        ];
        MusicStore.openActions(g1.length ? [g1, g2] : [g2], anchor);
    }

    function openSourceMenu(anchor): void {
        const g1 = [
            {
                icon: "language",
                label: Translation.tr("Online"),
                badge: root.online ? Translation.tr("Current") : "",
                run: () => root.select("online")
            },
            {
                icon: "hard_drive",
                label: Translation.tr("Local"),
                badge: root.local ? Translation.tr("Current") : "",
                run: () => root.select("local")
            }
        ];
        for (const s of (root.servers || [])) {
            g1.push({
                icon: s.offline ? "cloud_off" : "dns",
                label: Translation.tr("Server · %1").arg(String(s.name || Translation.tr("Server"))),
                badge: s.id === root.current
                    ? Translation.tr("Current")
                    : (s.offline ? Translation.tr("Offline") : ""),
                danger: Boolean(s.offline && s.id !== root.current),
                run: () => root.select(s.id)
            });
        }
        const g2 = [
            { icon: "add", label: Translation.tr("Add server"), run: () => root.addServer("") },
            { icon: "tune", label: Translation.tr("Manage sources"), run: () => root.openSettings() }
        ];
        MusicStore.openActions([g1, g2], anchor);
    }

    function formatError(code): string {
        switch (String(code || "").trim()) {
        case "": return "";
        case "server_offline":
        case "offline":
            return Translation.tr("The server is offline. Check your connection and try again.");
        case "network":
        case "network_error":
        case "connection_error":
        case "connection_refused":
            return Translation.tr("Could not connect to the source. Check the address and network.");
        case "timeout":
            return Translation.tr("The connection timed out. Try again.");
        case "invalid_url":
            return Translation.tr("Invalid server address. Use http:// or https://.");
        case "invalid_path":
            return Translation.tr("The selected folder path is invalid or inaccessible.");
        case "auth_failed":
        case "invalid_credentials":
        case "unauthorized":
            return Translation.tr("Invalid username or password.");
        case "forbidden":
            return Translation.tr("Access denied by the server.");
        case "quick_connect_disabled":
            return Translation.tr("Quick Connect is disabled on this Jellyfin server.");
        case "quick_pending":
        case "authorization_pending":
            return Translation.tr("Approve the Quick Connect code on your Jellyfin app before continuing.");
        case "not_found":
        case "notFound":
            return Translation.tr("The requested server or resource was not found.");
        case "invalid_request":
            return Translation.tr("Invalid request. Check your settings and try again.");
        case "server_error":
        case "bad_response":
            return Translation.tr("The server returned an error. Try again.");
        case "already_exists":
            return Translation.tr("This source is already configured.");
        case "keyring_unavailable":
            return Translation.tr("Could not access the system keyring.");
        case "unavailable":
            return Translation.tr("This source is currently unavailable.");
        default:
            return Translation.tr("Could not load this source. Try again.");
        }
    }

    function request(params, cb): void {
        const callback = typeof cb === "function" ? cb : function() {};
        MusicStore.backend.call(params || ({}), callback);
    }

    function setServerOffline(serverId: string, offlineFlag: bool): void {
        if (!serverId || serverId === "online" || serverId === "local" || serverId === "server")
            return;
        let changed = false;
        const next = (root.servers || []).map(s => {
            if (s && s.id === serverId && Boolean(s.offline) !== Boolean(offlineFlag)) {
                changed = true;
                return Object.assign({}, s, { offline: Boolean(offlineFlag) });
            }
            return s;
        });
        if (changed)
            root.servers = next;
    }

    function applySources(data): void {
        if (!data || typeof data !== "object") return;
        if (Array.isArray(data.folders)) root.folders = data.folders;
        if (Array.isArray(data.servers)) root.servers = data.servers;
        if (data.settings && typeof data.settings === "object")
            root.settings = Object.assign({}, root.settings, data.settings);
        if (typeof data.scanning === "boolean") root.scanning = data.scanning;
        root.sourcesLoaded = true;
        // Reset stale startup/lastSource pointing to a removed server.
        const curStartup = String(root.startup || "last").trim();
        if (curStartup.startsWith("jf-") && !serverById(curStartup)) {
            root.startup = "last";
            MusicStore.sourceStartup = "last";
        }
        const curLast = String(MusicStore.lastSource || "online").trim();
        if (curLast.startsWith("jf-") && !serverById(curLast)) {
            MusicStore.lastSource = "online";
        }
        // If current server was removed, fall back safely to online and resume online loading.
        if (root.isServer && root.current !== "server" && !serverById(root.current)) {
            clearCatalogState();
            root.current = "online";
            MusicStore.lastSource = "online";
            if (MusicNav.currentPage !== "home" && MusicNav.currentPage !== "sources")
                MusicNav.reset("home");
            MusicStore.ensureOnlineLoaded();
        }
        root.sourcesUpdated();
    }

    function normalizeTrack(raw, sourceId: string): var {
        if (!raw || typeof raw !== "object") return null;
        const dur = Number(raw.durationSeconds ?? raw.duration ?? 0) || 0;
        const artistStr = String(raw.artist || raw.artistsText || "").trim();
        const cover = String(raw.thumbnail || raw.coverUrl || "");
        const vid = String(raw.videoId || "");
        return Object.assign({}, raw, {
            videoId: vid,
            title: String(raw.title || raw.filename || ""),
            artist: artistStr,
            artistsText: artistStr,
            artists: Array.isArray(raw.artists) ? raw.artists : (artistStr ? [artistStr] : []),
            album: String(raw.album || ""),
            durationSeconds: dur,
            duration: dur,
            durationMs: Number(raw.durationMs || dur * 1000) || 0,
            thumbnail: cover,
            coverUrl: cover,
            folder: String(raw.folder || ""),
            filename: String(raw.filename || ""),
            format: String(raw.format || ""),
            genre: String(raw.genre || ""),
            added: raw.added ?? "",
            playCount: Number(raw.playCount || 0) || 0,
            liked: Boolean(raw.liked === true || raw.liked === "yes"),
            source: sourceId === "local" ? Translation.tr("Local") : String(serverById(sourceId)?.name || Translation.tr("Server")),
            sourceKind: sourceId
        });
    }

    function applyCatalog(sourceId: string, data): void {
        if (typeof data?.offline === "boolean")
            setServerOffline(sourceId, data.offline);
        const rawTracks = Array.isArray(data?.tracks) ? data.tracks : [];
        const normTracks = [];
        const map = ({});
        for (const t of rawTracks) {
            const nt = normalizeTrack(t, sourceId);
            if (!nt || !nt.videoId) continue;
            normTracks.push(nt);
            map[nt.videoId] = nt;
        }
        const rawPlaylists = Array.isArray(data?.playlists) ? data.playlists : [];
        const normPlaylists = rawPlaylists.map(p => {
            const ids = Array.isArray(p?.videoIds) ? p.videoIds.slice() : [];
            const first = ids.length ? map[ids[0]] : null;
            const pid = String(p?.id || p?.playlistId || "");
            return {
                id: pid,
                playlistId: pid,
                title: String(p?.title || ""),
                videoIds: ids,
                count: ids.length,
                subtitle: ids.length === 1
                    ? Translation.tr("1 song")
                    : Translation.tr("%1 songs").arg(ids.length),
                coverUrl: String(p?.coverUrl || p?.thumbnail || first?.thumbnail || ""),
                thumbnail: String(p?.thumbnail || p?.coverUrl || first?.thumbnail || ""),
                editable: true,
                sourceKind: sourceId
            };
        });
        const rawHistory = Array.isArray(data?.history) ? data.history : [];
        const normHistory = [];
        for (const h of rawHistory) {
            if (typeof h === "string") {
                const found = map[h];
                if (found) normHistory.push(found);
            } else if (h && typeof h === "object" && h.videoId) {
                normHistory.push(map[h.videoId] || normalizeTrack(h, sourceId));
            }
        }
        if (sourceId === root.current) {
            root.tracks = normTracks;
            root.tracksById = map;
            root.playlists = normPlaylists;
            root.history = normHistory;
            root.loadedCatalogSource = sourceId;
            root.catalogUpdated(sourceId);
        }
    }

    function loadCatalog(sourceId: string, cb): void {
        const target = sourceId || root.current;
        if (!target || target === "online" || target === "server") {
            if (typeof cb === "function") cb({ ok: true, data: null, error: "" });
            return;
        }
        const seq = ++root.catalogSeq;
        root.loading = true;
        request({ op: "sourceCatalog", source: target }, res => {
            if (seq !== root.catalogSeq || target !== root.current) {
                if (typeof cb === "function") cb({ ok: false, data: null, error: "cancelled" });
                return;
            }
            root.loading = false;
            if (!res.ok) {
                root.error = formatError(res.error);
                if (typeof cb === "function") cb(res);
                return;
            }
            root.error = "";
            applyCatalog(target, res.data);
            if (typeof cb === "function") cb(res);
        });
    }

    function refresh(cb): void {
        const seq = ++root.sourcesSeq;
        const requestedSource = root.current;
        root.loading = !root.online && requestedSource !== "server";
        root.error = "";
        request({ op: "sources" }, res => {
            if (seq !== root.sourcesSeq) {
                if (typeof cb === "function") cb({ ok: false, data: null, error: "cancelled" });
                return;
            }
            if (!res.ok) {
                root.loading = false;
                root.error = formatError(res.error);
                if (typeof cb === "function") cb(res);
                return;
            }
            applySources(res.data);
            if (!root.online && root.current !== "server") {
                loadCatalog(root.current, cb);
            } else {
                root.loading = false;
                if (typeof cb === "function") cb(res);
            }
        });
    }

    function mutate(params, optionalCb): void {
        const op = String(params?.op || "");
        const needsCatalog = op === "sourceScan" || op === "sourceAddFolder"
            || op === "sourceRemoveFolder" || op === "sourcePlaylist"
            || op === "sourceReconnect" || op === "sourceSettings";
        if (op === "sourceScan") {
            root.scanning = true;
            root.scanCurrent = 0;
            root.scanTotal = 0;
        }
        root.error = "";
        request(params, res => {
            if (!res.ok) {
                if (op === "sourceScan")
                    root.scanning = false;
                root.error = formatError(res.error);
                if (typeof optionalCb === "function") optionalCb(res);
                return;
            }
            if (res.data && (Array.isArray(res.data.folders) || Array.isArray(res.data.servers))) {
                applySources(res.data);
            }
            if (!root.online && root.current !== "server" && needsCatalog) {
                loadCatalog(root.current, () => {
                    if (typeof optionalCb === "function") optionalCb(res);
                });
            } else if (root.online && (op === "sourceAddFolder" || op === "sourceRemoveFolder" || op === "sourceScan" || op === "sourceReconnect" || op === "sourceRemoveServer")) {
                refresh(() => {
                    if (typeof optionalCb === "function") optionalCb(res);
                });
            } else {
                if (typeof optionalCb === "function") optionalCb(res);
            }
        });
    }

    function resolvePlaylistTracks(playlistOrIds): var {
        const ids = Array.isArray(playlistOrIds)
            ? playlistOrIds
            : (Array.isArray(playlistOrIds?.videoIds) ? playlistOrIds.videoIds : []);
        const out = [];
        for (const id of ids) {
            const t = tracksById[id];
            if (t) out.push(t);
        }
        return out;
    }

    function searchLocal(query: string, limit): var {
        const q = String(query || "").trim().toLowerCase();
        if (!q) return [];
        const max = Number(limit || 50);
        const out = [];
        for (const t of (tracks || [])) {
            if (out.length >= max) break;
            const hay = (String(t.title || "") + " " + String(t.artist || "") + " " + String(t.album || "") + " " + String(t.filename || "") + " " + String(t.genre || "")).toLowerCase();
            if (hay.includes(q)) out.push(t);
        }
        return out;
    }

    function initFromPrefs(): void {
        if (root.initialized) return;
        root.initialized = true;
        const rawStartup = String(MusicStore.sourceStartup || "last").trim() || "last";
        const validStartup = rawStartup === "last" || rawStartup === "online" || rawStartup === "local" || rawStartup === "server" || rawStartup.startsWith("jf-");
        const prefStartup = validStartup ? rawStartup : "last";
        root.startup = prefStartup;
        if (MusicStore.sourceStartup !== prefStartup)
            MusicStore.sourceStartup = prefStartup;
        const rawLast = String(MusicStore.lastSource || "online").trim() || "online";
        const validLast = rawLast === "online" || rawLast === "local" || rawLast.startsWith("jf-");
        const wanted = prefStartup === "last" ? (validLast ? rawLast : "online") : prefStartup;
        root.current = wanted;
        refresh();
        if (wanted === "online")
            MusicStore.ensureOnlineLoaded();
    }

    Connections {
        target: MusicStore.backend
        function onPlaybackEvent(msg) {
            const ev = msg?.event || "";
            if (ev === "sourcesUpdated") {
                root.refresh();
            } else if (ev === "sourceScanProgress") {
                if (typeof msg.scanning === "boolean")
                    root.scanning = msg.scanning;
                if (typeof msg.current === "number")
                    root.scanCurrent = msg.current;
                if (typeof msg.total === "number")
                    root.scanTotal = msg.total;
            }
        }
    }

    Connections {
        target: MusicStore
        function onPreferencesReadyChanged() {
            if (MusicStore.preferencesReady)
                root.initFromPrefs();
        }
        function onSourceStartupChanged() {
            const v = String(MusicStore.sourceStartup || "last").trim() || "last";
            if (root.startup !== v)
                root.startup = v;
        }
    }

    Component.onCompleted: {
        if (MusicStore.preferencesReady)
            initFromPrefs();
    }
}
