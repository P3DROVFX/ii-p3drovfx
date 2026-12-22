pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.services
import qs.music
import "pages/SourceHelpers.js" as SH

// Shared source manager for Online, Local folders Jellyfin and OpenSubsonic servers.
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
    property bool reconnecting: false
    property string reconnectingServerId: ""
    property string error: ""
    property string lastErrorCode: ""

    // Active catalog when !online
    property var tracks: []
    property var playlists: []
    property var history: []
    property var tracksById: ({})
    property string loadedCatalogSource: ""
    property string offlineReason: ""
    property real cachedAt: 0
    property bool partial: false
    property int catalogSeq: 0
    property int sourcesSeq: 0
    property int reconnectSeq: 0
    property bool sourcesLoaded: false
    property string lastOnlineAccountKey: ""

    // UI mount signals handled by MusicShell
    signal addServerRequested(string serverId)
    signal addFolderRequested()
    signal catalogUpdated(string sourceId)
    signal sourcesUpdated()

    readonly property var currentServer: serverById(current)
    readonly property bool currentOffline: isServer && !!currentServer?.offline
    readonly property bool hasCatalogCache: isServer
        && loadedCatalogSource === current
        && (cachedAt > 0 || (tracks || []).length > 0 || (playlists || []).length > 0)
    readonly property bool currentAuthError: isAuthErrorCode(offlineReason || lastErrorCode)
    readonly property bool currentNetworkError: isNetworkErrorCode(offlineReason || lastErrorCode)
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

    // Every server id starts with "jf-", whatever the server speaks; `type` tells them apart.
    function serverTypeName(server): string {
        return server?.type === "subsonic" ? "OpenSubsonic" : "Jellyfin";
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

    function isAuthErrorCode(code): bool {
        const c = String(code || "").trim();
        if (!c) return false;
        if (/^(auth_failed|no_credentials|invalid_credentials|unauthorized|forbidden|expired|auth_expired|session_expired|login_required|web_login_required|web_session_unavailable)$/.test(c))
            return true;
        const kind = typeof MusicStore.backend?.errorKind === "function"
            ? MusicStore.backend.errorKind(c)
            : "";
        return kind === "expired";
    }

    function isNetworkErrorCode(code): bool {
        const c = String(code || "").trim();
        if (!c || isAuthErrorCode(c)) return false;
        if (/^(server_offline|offline|network|network_error|connection_error|connection_refused|timeout|unavailable|content_unavailable|busy)$/.test(c))
            return true;
        const kind = typeof MusicStore.backend?.errorKind === "function"
            ? MusicStore.backend.errorKind(c)
            : "";
        return kind === "network" || kind === "unavailable";
    }

    function isTrackPlayable(item): bool {
        if (!item || item.available === false) return false;
        if (item.localCopy) return true;
        const kind = sourceKindOf(item.videoId || item.id);
        if (kind === "online" || kind === "local") return true;
        if (kind.startsWith("jf-")) {
            const srv = serverById(kind);
            return Boolean(srv && !srv.offline);
        }
        return true;
    }

    function canRemoteMutate(sourceId): bool {
        const sid = String(sourceId || root.current || "").trim();
        if (!sid || sid === "online" || sid === "local") return true;
        if (sid === "server") return false;
        const srv = serverById(sid);
        return Boolean(srv && !srv.offline);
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
        root.lastErrorCode = "";
        root.loadedCatalogSource = "";
        root.offlineReason = "";
        root.cachedAt = 0;
        root.partial = false;
        root.tracks = [];
        root.playlists = [];
        root.history = [];
        root.tracksById = ({});
    }

    function onlineAccountKey(): string {
        if (!MusicStore.signedIn) return "";
        const acc = MusicStore.account || ({});
        return String(acc.accountName || acc.name || acc.email || "signed-in");
    }

    function syncOnlineAccountState(): void {
        const key = onlineAccountKey();
        if (lastOnlineAccountKey && key !== lastOnlineAccountKey)
            MusicNav.clearSourceState("online");
        lastOnlineAccountKey = key;
    }

    function playlistBelongsToSource(playlistId: string, sourceId: string): bool {
        const pid = String(playlistId || "").trim();
        if (!pid || !sourceId || sourceId === "online" || sourceId === "server") return false;
        if (sourceId === "local") return pid.startsWith("pl:") || pid.startsWith("m3u:");
        return pid.startsWith(sourceId + ":");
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
        let unavailableFallback = false;
        if (!isValidSourceId(target)) {
            unavailableFallback = true;
            if (target.startsWith("jf-") && (servers || []).length === 0)
                target = "server";
            else
                target = "online";
        }
        const previous = root.current;
        // Persist current source navigation context before invalidating catalog.
        MusicNav.saveSourceState(previous);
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
        // Restore target source navigation context (route, filters, search, scroll, stacks).
        MusicNav.restoreSourceState(target);

        if (target === "online") {
            MusicStore.ensureOnlineLoaded();
        } else if (target !== "server") {
            loadCatalog(target);
        }

        if (unavailableFallback) {
            MusicStore.toast(Translation.tr("That source is no longer available. Returned to your library."),
                "info", "info", "", null);
            return;
        }

        if (!skipToast && target !== "server") {
            const label = target === "online" ? Translation.tr("Online")
                : target === "local" ? Translation.tr("Local")
                : String(serverById(target)?.name || Translation.tr("Server"));
            const msg = MusicPlayer.hasTrack
                ? Translation.tr("Now in %1. The current song keeps playing.").arg(label)
                : Translation.tr("Now in %1.").arg(label);
            MusicStore.toast(msg, target === "local" ? "hard_drive" : target === "online" ? "language" : "dns",
                "info", Translation.tr("Undo"), () => root.select(previous, true), "source");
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
        case "expired":
        case "auth_expired":
        case "session_expired":
        case "login_required":
        case "web_login_required":
        case "web_session_unavailable":
        case "no_credentials":
            return Translation.tr("Your session expired. Sign in again to reconnect.");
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
        case "content_unavailable":
        case "busy":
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
        // Drop saved navigation context for removed servers.
        for (const sid of Object.keys(MusicNav.sourceStates || {})) {
            if (sid.startsWith("jf-") && !serverById(sid))
                MusicNav.clearSourceState(sid);
        }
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
            MusicNav.clearSourceState(root.current);
            clearCatalogState();
            root.current = "online";
            MusicStore.lastSource = "online";
            if (MusicNav.currentPage !== "sources")
                MusicNav.restoreSourceState("online");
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

    function normalizePlaylist(p, sourceId: string, trackMap): var {
        if (!p || typeof p !== "object") return null;
        const pid = String(p.id || p.playlistId || "").trim();
        if (!pid) return null;
        const ids = Array.isArray(p.videoIds) ? p.videoIds.slice() : [];
        const entryIds = Array.isArray(p.entryIds) ? p.entryIds.slice() : [];
        const map = trackMap || root.tracksById || ({});
        const first = ids.length ? map[ids[0]] : null;
        const isM3u = pid.startsWith("m3u:");
        const readOnly = isM3u || p.readOnly === true || p.editable === false;
        const editable = isM3u
            ? false
            : (p.readOnly === true ? false : (typeof p.editable === "boolean" ? p.editable : !readOnly));
        const canDelete = isM3u
            ? false
            : (typeof p.canDelete === "boolean" ? p.canDelete : undefined);
        const pl = {
            id: pid,
            playlistId: pid,
            title: String(p.title || ""),
            videoIds: ids,
            entryIds: entryIds,
            count: ids.length,
            subtitle: ids.length === 1
                ? Translation.tr("1 song")
                : Translation.tr("%1 songs").arg(ids.length),
            coverUrl: String(p.coverUrl || p.thumbnail || first?.thumbnail || ""),
            thumbnail: String(p.thumbnail || p.coverUrl || first?.thumbnail || ""),
            editable: editable,
            readOnly: readOnly,
            sourceKind: sourceId
        };
        if (typeof canDelete === "boolean")
            pl.canDelete = canDelete;
        return pl;
    }

    function applyPlaylistDelta(sourceId: string, data): bool {
        if (!data || typeof data !== "object") return false;
        const target = String(sourceId || "").trim();
        if (!target || target === "online" || target === "server") return false;
        // Never apply a delta to the wrong or unloaded source.
        if (target !== root.current || root.loadedCatalogSource !== target) return false;

        const deletedId = String(data.deletedPlaylistId || "").trim();
        if (deletedId) {
            if (!playlistBelongsToSource(deletedId, target)) return false;
            root.playlists = (root.playlists || []).filter(p => p && p.id !== deletedId);
            root.catalogUpdated(target);
            if (MusicNav.currentPage === "playlist") {
                const pid = String(MusicNav.currentArgs?.id || "").trim();
                if (pid === deletedId) {
                    MusicNav.reset("home");
                    MusicStore.toast(Translation.tr("That playlist is no longer available."),
                        "info", "info", "", null);
                }
            }
            return true;
        }

        if (data.playlist && typeof data.playlist === "object") {
            const raw = data.playlist;
            const rawId = String(raw.id || raw.playlistId || "").trim();
            if (!rawId || !playlistBelongsToSource(rawId, target)) return false;
            const prev = root.playlists || [];
            const idx = prev.findIndex(p => p && p.id === rawId);
            let merged = raw;
            if (idx >= 0 && prev[idx]) {
                const old = prev[idx];
                merged = Object.assign({}, old, raw);
                if (typeof raw.editable === "boolean" && typeof raw.readOnly !== "boolean")
                    merged.readOnly = !raw.editable;
                else if (typeof raw.readOnly === "boolean" && typeof raw.editable !== "boolean")
                    merged.editable = !raw.readOnly;
                if (Array.isArray(raw.videoIds) && !Array.isArray(raw.entryIds))
                    merged.entryIds = [];
            }
            const norm = normalizePlaylist(merged, target, root.tracksById);
            if (!norm) return false;
            const next = prev.slice();
            if (idx >= 0) next[idx] = norm;
            else next.push(norm);
            root.playlists = next;
            root.catalogUpdated(target);
            return true;
        }

        return false;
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
        const normPlaylists = [];
        for (const p of rawPlaylists) {
            const np = normalizePlaylist(p, sourceId, map);
            if (np) normPlaylists.push(np);
        }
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
            const isOffline = Boolean(data?.offline);
            root.offlineReason = isOffline ? String(data?.offlineReason || "").trim() : "";
            const rawCachedAt = Number(data?.cachedAt ?? 0);
            root.cachedAt = Number.isFinite(rawCachedAt) && rawCachedAt > 0 ? rawCachedAt : 0;
            root.partial = Boolean(data?.partial);
            root.tracks = normTracks;
            root.tracksById = map;
            root.playlists = normPlaylists;
            root.history = normHistory;
            root.loadedCatalogSource = sourceId;
            root.catalogUpdated(sourceId);
            if (MusicNav.currentPage === "playlist") {
                const pid = String(MusicNav.currentArgs?.id || "").trim();
                if (playlistBelongsToSource(pid, sourceId) && !normPlaylists.some(p => p.id === pid)) {
                    MusicNav.reset("home");
                    MusicStore.toast(Translation.tr("That playlist is no longer available."),
                        "info", "info", "", null);
                }
            }
        }
    }

    function loadCatalog(sourceId: string, cb, opts): void {
        const target = sourceId || root.current;
        if (!target || target === "online" || target === "server") {
            if (typeof cb === "function") cb({ ok: true, data: null, error: "" });
            return;
        }
        const force = Boolean(opts === true || opts?.force === true);
        const seq = ++root.catalogSeq;
        root.loading = true;
        const payload = { op: "sourceCatalog", source: target };
        if (force) payload.force = true;
        request(payload, res => {
            if (seq !== root.catalogSeq || target !== root.current) {
                if (typeof cb === "function") cb({ ok: false, data: null, error: "cancelled" });
                return;
            }
            root.loading = false;
            if (!res.ok) {
                const code = String(res.error || "");
                root.lastErrorCode = code;
                root.error = formatError(code);
                if (target.startsWith("jf-") && (isAuthErrorCode(code) || isNetworkErrorCode(code))) {
                    root.offlineReason = code;
                    setServerOffline(target, true);
                }
                if (typeof cb === "function") cb(res);
                return;
            }
            root.error = "";
            root.lastErrorCode = "";
            applyCatalog(target, res.data);
            if (typeof cb === "function") cb(res);
        });
    }

    function reconnect(serverId: string, cb): void {
        const sid = String(serverId || (root.isServer ? root.current : "")).trim();
        if (!sid || !sid.startsWith("jf-")) {
            if (typeof cb === "function") cb({ ok: false, data: null, error: "invalid_request" });
            return;
        }
        if (root.reconnectingServerId === sid) return;
        const recSeq = ++root.reconnectSeq;
        const srcSeq = root.sourcesSeq;
        const wasCurrent = (sid === root.current && !root.online && root.current !== "server");
        root.reconnecting = true;
        root.reconnectingServerId = sid;
        if (wasCurrent) {
            root.error = "";
            root.lastErrorCode = "";
        }
        const finish = (result) => {
            if (root.reconnectSeq === recSeq && root.reconnectingServerId === sid) {
                root.reconnecting = false;
                root.reconnectingServerId = "";
            }
            if (typeof cb === "function") cb(result);
        };
        request({ op: "sourceReconnect", serverId: sid }, res => {
            if (wasCurrent && (sid !== root.current || srcSeq !== root.sourcesSeq)) {
                finish({ ok: false, data: null, error: "cancelled", cancelled: true });
                return;
            }
            if (!res.ok) {
                const code = String(res.error || "");
                if (sid === root.current) {
                    root.lastErrorCode = code;
                    root.error = formatError(code);
                    root.offlineReason = code;
                }
                if (isAuthErrorCode(code) || isNetworkErrorCode(code))
                    setServerOffline(sid, true);
                finish(res);
                return;
            }
            if (srcSeq === root.sourcesSeq && res.data && (Array.isArray(res.data.folders) || Array.isArray(res.data.servers))) {
                applySources(res.data);
            }
            const srv = serverById(sid);
            if (!srv) {
                finish(Object.assign({}, res, { ok: false, error: "not_found" }));
                return;
            }
            if (srv.offline) {
                finish(Object.assign({}, res, {
                    stillOffline: true,
                    offlineReason: sid === root.current ? root.offlineReason : ""
                }));
                return;
            }
            if (sid === root.current && !root.online && root.current !== "server") {
                loadCatalog(sid, catRes => {
                    if (!catRes || catRes.error === "cancelled" || sid !== root.current) {
                        finish({ ok: false, data: null, error: "cancelled", cancelled: true });
                        return;
                    }
                    if (!catRes.ok) {
                        finish(Object.assign({}, res, {
                            refreshPending: true,
                            refreshError: catRes.error || "refresh_failed"
                        }));
                        return;
                    }
                    if (catRes.data?.offline === true) {
                        const reason = String(catRes.data?.offlineReason || root.offlineReason || "").trim();
                        finish(Object.assign({}, res, {
                            stillOffline: true,
                            offlineReason: reason,
                            data: catRes.data
                        }));
                        return;
                    }
                    if (catRes.data?.partial === true) {
                        finish(Object.assign({}, res, {
                            partial: true,
                            data: catRes.data
                        }));
                        return;
                    }
                    finish(Object.assign({}, res, { data: catRes.data }));
                }, { force: true });
                return;
            }
            finish(res);
        });
    }

    function refresh(cb, opts): void {
        const seq = ++root.sourcesSeq;
        const requestedSource = root.current;
        const skipCatalog = Boolean(opts?.skipCatalog);
        const force = Boolean(opts?.force);
        const shouldLoadCatalog = !root.online && requestedSource !== "server"
            && (!skipCatalog || root.loadedCatalogSource !== requestedSource);
        root.loading = shouldLoadCatalog;
        root.error = "";
        root.lastErrorCode = "";
        request({ op: "sources" }, res => {
            if (seq !== root.sourcesSeq) {
                if (typeof cb === "function") cb({ ok: false, data: null, error: "cancelled" });
                return;
            }
            if (!res.ok) {
                root.loading = false;
                const code = String(res.error || "");
                root.lastErrorCode = code;
                root.error = formatError(code);
                if (typeof cb === "function") cb(res);
                return;
            }
            applySources(res.data);
            if (!root.online && root.current !== "server"
                && (!skipCatalog || root.loadedCatalogSource !== root.current)) {
                loadCatalog(root.current, cb, force ? { force: true } : undefined);
            } else {
                root.loading = false;
                if (typeof cb === "function") cb(res);
            }
        });
    }

    function settingsAffectCatalog(params): bool {
        if (!params || typeof params !== "object") return true;
        const payload = (params.settings && typeof params.settings === "object")
            ? params.settings
            : params;
        if ("skipShort" in payload || "covers" in payload || "serverLibraries" in payload)
            return true;
        const keys = Object.keys(payload).filter(k => k !== "op" && k !== "source" && k !== "settings");
        return keys.length === 0;
    }

    function mutate(params, optionalCb): void {
        const op = String(params?.op || "");
        if (op === "sourceReconnect") {
            reconnect(String(params?.serverId || params?.source || ""), optionalCb);
            return;
        }
        const targetSource = String(params?.source || "").trim();
        const isPlaylistOp = op === "sourcePlaylist";
        const effectiveSource = targetSource || root.current;
        const needsCatalog = op === "sourceScan" || op === "sourceAddFolder"
            || op === "sourceRemoveFolder"
            || (op === "sourceSettings" && settingsAffectCatalog(params));
        if (op === "sourceScan") {
            root.scanning = true;
            root.scanCurrent = 0;
            root.scanTotal = 0;
        }
        root.error = "";
        root.lastErrorCode = "";
        request(params, res => {
            if (!res.ok) {
                if (op === "sourceScan")
                    root.scanning = false;
                root.lastErrorCode = String(res.error || "");
                root.error = formatError(res.error);
                if (typeof optionalCb === "function") optionalCb(res);
                return;
            }
            if (res.data && (Array.isArray(res.data.folders) || Array.isArray(res.data.servers))) {
                applySources(res.data);
            }
            if (isPlaylistOp) {
                const hasDelta = Boolean(res.data && (res.data.playlist || res.data.deletedPlaylistId));
                const refreshPending = Boolean(res.data?.refreshPending);
                if (effectiveSource === root.current && !root.online && root.current !== "server") {
                    if (hasDelta && applyPlaylistDelta(effectiveSource, res.data)) {
                        if (typeof optionalCb === "function") optionalCb(res);
                        return;
                    }
                    loadCatalog(root.current, catRes => {
                        if (typeof optionalCb !== "function") return;
                        if (catRes && !catRes.ok && catRes.error !== "cancelled") {
                            optionalCb(Object.assign({}, res, {
                                refreshPending: true,
                                refreshError: catRes.error || "refresh_failed"
                            }));
                        } else if (refreshPending && catRes?.error === "cancelled") {
                            optionalCb(Object.assign({}, res, { refreshPending: true }));
                        } else {
                            optionalCb(res);
                        }
                    });
                    return;
                }
                if (typeof optionalCb === "function")
                    optionalCb(refreshPending ? Object.assign({}, res, { refreshPending: true }) : res);
                return;
            }
            if (!root.online && root.current !== "server" && needsCatalog) {
                loadCatalog(root.current, catRes => {
                    if (typeof optionalCb !== "function") return;
                    if (catRes && !catRes.ok && catRes.error !== "cancelled") {
                        optionalCb(Object.assign({}, res, {
                            refreshPending: true,
                            refreshError: catRes.error || "refresh_failed"
                        }));
                    } else {
                        optionalCb(res);
                    }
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
        const q = String(query || "").trim();
        if (!q) return [];
        const lim = Number(limit || 50);
        if (typeof MusicCatalogIndex !== "undefined" && MusicCatalogIndex && typeof MusicCatalogIndex.searchTracks === "function")
            return MusicCatalogIndex.searchTracks(q, lim);
        return SH.searchTracks(root.tracks || [], q, lim);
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
        const wanted = MusicHandoff.incoming?.source || (prefStartup === "last" ? (validLast ? rawLast : "online") : prefStartup);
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
        function onSignedInChanged() {
            root.syncOnlineAccountState();
        }
        function onAccountChanged() {
            root.syncOnlineAccountState();
        }
        function onLoginStateChanged() {
            if (MusicStore.loginState === "signedOut" || MusicStore.loginState === "expired") {
                MusicNav.clearSourceState("online");
                root.lastOnlineAccountKey = "";
            }
        }
    }

    Component.onCompleted: {
        if (MusicStore.preferencesReady)
            initFromPrefs();
    }
}
