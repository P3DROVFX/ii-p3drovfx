pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.music
import qs.services

Singleton {
    id: root

    // Both home layouts consume the same snapshot. Playback appearance is independent.
    property alias homeStyle: prefs.homeStyle
    property alias railCollapsed: prefs.railCollapsed
    property alias volume: prefs.volume
    property alias muted: prefs.muted
    // Lyrics source for Now playing: "auto" or one provider of LyricsService.
    property alias lyricsProvider: prefs.lyricsProvider
    readonly property var recentSearches: Array.from(prefs.recentSearches || [])
    function addRecent(q: string): void {
        const term = q.trim();
        if (!term) return;
        prefs.recentSearches = [term].concat(recentSearches.filter(x => x.toLowerCase() !== term.toLowerCase())).slice(0, MusicStyle.recentSearchesMax);
    }
    function removeRecent(q: string): void {
        prefs.recentSearches = recentSearches.filter(x => x !== q);
    }
    property bool historySync: false
    // † actions stay hidden until the backend validates them (PENDENCIAS.md).
    // MUSIC_CAPS_ALL=1 turns them on for visual review only.
    readonly property bool capsAll: Quickshell.env("MUSIC_CAPS_ALL") === "1"
    readonly property var caps: ({
        like: capsAll || signedIn, saveAlbum: capsAll, saveSong: capsAll || signedIn, subscribe: capsAll, dismiss: capsAll, undoDismiss: false,
        historySync: capsAll, recap: capsAll, uploadsPlayback: capsAll, shuffle: false,
        repeat: false, downloads: false, playlistReorder: false, embeddedVideo: false
    })

    // ── Sessão ──────────────────────────────────────────────────────────────
    // waiting | success | cancelled | expired | network | signedOut | ""
    property string loginState: ""
    property var loginReturn: null
    function signIn(): void {
        loginReturn = MusicNav.current?.page && MusicNav.current.page !== "signin" ? MusicNav.current : null;
        loginState = "waiting";
        if (MusicNav.currentPage !== "signin") MusicNav.go("signin");
        backend.signIn();
    }
    function cancelSignIn(): void {
        backend.login.running = false;
        loginState = "cancelled";
    }
    function signOut(webOnly: bool): void {
        backend.logout(webOnly, result => {
            if (!result.ok) {
                toast(Translation.tr("Could not sign out. Try again."), "error", "error", "", null);
                return;
            }
            MusicPlayer.clear();
            account = { signedIn: false };
            profile = null;
            playlists = [];
            likes = ({});
            saved = ({});
            songsSaved = ({});
            subscribed = ({});
            clearCache();
            prefs.recentSearches = [];
            loginState = "signedOut";
            MusicNav.reset("signin");
            reload();
        });
    }
    function confirmSignOut(webOnly: bool): void {
        const name = profile?.accountName || "";
        confirm({
            icon: "logout", danger: false,
            title: Translation.tr("Sign out?"),
            body: webOnly ? Translation.tr("Ends this app's web session.")
                : Translation.tr("Ends every local session on this computer."),
            extraText: name ? Translation.tr("%1 · library, likes, history and avatar disappear from the screen.").arg(name) : "",
            action: Translation.tr("Sign out"), actionIcon: "logout",
            run: () => signOut(webOnly)
        });
    }
    function loadProfile(): void {
        if (!signedIn) {
            profile = null;
            return;
        }
        backend.call({ op: "profile" }, result => {
            if (result.ok) profile = result.data;
        });
    }

    // ── Cache de consultas (§11.5): first pages only, LRU, 5 min ───────────
    property var cache: ({})
    property var cacheOrder: []
    readonly property int cacheMax: 16
    readonly property int cacheTtl: 300000
    function cached(key: string): var {
        const hit = cache[key];
        return hit && Date.now() - hit.at < cacheTtl ? hit.result : null;
    }
    function remember(key: string, result): void {
        cache[key] = { at: Date.now(), result: result };
        cacheOrder = cacheOrder.filter(k => k !== key).concat([key]);
        while (cacheOrder.length > cacheMax) delete cache[cacheOrder.shift()];
    }
    function forget(predicate): void {
        for (const k of cacheOrder.slice()) {
            if (predicate(k)) {
                delete cache[k];
                cacheOrder = cacheOrder.filter(x => x !== k);
            }
        }
    }
    function clearCache(): void {
        cache = ({});
        cacheOrder = [];
    }

    // ── Gravações (§6.8, §10.6): "yes" | "no" | "pending" | "unknown" ───────
    property var likes: ({})
    property var saved: ({})
    property var subscribed: ({})
    property var songsSaved: ({})   // videoId → yes | no | pending (Save to library on Now playing)
    function likeState(item): string {
        const id = item?.videoId || "";
        if (likes[id]) return likes[id];
        if (item?.liked === true || item?.liked === "yes") return "yes";
        if (item?.liked === false || item?.liked === "no") return "no";
        return "unknown";
    }
    function setMap(name: string, key: string, value: string): void {
        const copy = Object.assign({}, root[name]);
        copy[key] = value;
        root[name] = copy;
    }
    function toggleLike(item): void {
        const id = item?.videoId;
        if (!id || !caps.like) return;
        const before = likeState(item);
        const want = before !== "yes";
        setMap("likes", id, "pending");
        backend.like(id, want, result => {
            if (result.ok) {
                setMap("likes", id, result.data?.liked === false ? "no" : want ? "yes" : "no");
                forget(k => k.includes("liked") || k.includes("\"LM\""));
            } else {
                setMap("likes", id, before);
                toast(Translation.tr("Could not like this song."), "error", "error", Translation.tr("Try again"), () => toggleLike(item));
            }
        });
    }
    function toggleSaved(browseId: string): void {
        if (!browseId || !caps.saveAlbum) return;
        const before = saved[browseId] || "unknown";
        setMap("saved", browseId, "pending");
        backend.saveAlbum(browseId, before !== "yes", result => {
            setMap("saved", browseId, result.ok ? (result.data?.saved ? "yes" : "no") : before);
            if (!result.ok) toast(Translation.tr("The service did not confirm the change. Refresh before trying again."), "sync_problem", "error", "", null);
        });
    }
    function songSavedState(id): string {
        return id ? songsSaved[id] || "unknown" : "unknown";
    }
    function loadSongSaved(id: string): void {
        if (!id || !signedIn || !(caps.saveSong || caps.like) || songsSaved[id]) return;
        backend.call({ op: "songLibrary", videoId: id }, result => {
            if (!result.ok) return;
            if (!songsSaved[id]) setMap("songsSaved", id, result.data?.saved ? "yes" : "no");
            // The same lookup settles an unknown like state.
            if (typeof result.data?.liked === "boolean" && (likes[id] || "unknown") === "unknown")
                setMap("likes", id, result.data.liked ? "yes" : "no");
        });
    }
    function toggleSongSaved(item): void {
        const id = item?.videoId;
        if (!id || !caps.saveSong) return;
        const before = songSavedState(id);
        if (before === "pending") return;
        setMap("songsSaved", id, "pending");
        backend.call({ op: "saveSong", videoId: id, enabled: before !== "yes" }, result => {
            setMap("songsSaved", id, result.ok ? (result.data?.saved ? "yes" : "no") : before);
            if (result.ok) forget(k => k.includes("library"));
            else toast(Translation.tr("The service did not confirm the change. Refresh before trying again."), "sync_problem", "error", "", null);
        });
    }
    function toggleSubscribed(browseId: string): void {
        if (!browseId || !caps.subscribe) return;
        const before = subscribed[browseId] || "unknown";
        setMap("subscribed", browseId, "pending");
        backend.subscribe(browseId, before !== "yes", result => {
            setMap("subscribed", browseId, result.ok ? (result.data?.subscribed ? "yes" : "no") : before);
            if (!result.ok) toast(Translation.tr("The service did not confirm the change. Refresh before trying again."), "sync_problem", "error", "", null);
        });
    }
    function setHistorySync(enabled: bool): void {
        historySync = enabled;
        backend.historySync(enabled, result => {
            if (!result.ok) {
                historySync = !enabled;
                toast(Translation.tr("Could not change history sync"), "error", "error", "", null);
            }
        });
    }

    // ── Sheets e diálogos (§10.2, §10.3) ────────────────────────────────────
    signal sheetRequested(string kind, var args)
    signal dialogRequested(var spec)
    function openSheet(kind: string, args): void { sheetRequested(kind, args || ({})); }
    function confirm(spec): void { dialogRequested(spec); }
    property bool nowPlayingOpen: false
    property string nowPlayingTab: "queue"
    function deletePlaylist(playlistId: string, title: string, count: int): void {
        confirm({
            icon: "delete", danger: true,
            title: Translation.tr("Delete “%1”?").arg(title),
            body: count > 0
                ? Translation.tr("The playlist and the order of its %1 songs disappear from your account. The songs stay on the service. To remove only one track, use Remove from this playlist.").arg(count)
                : Translation.tr("The playlist and its song order disappear from your account. The songs stay on the service. To remove only one track, use Remove from this playlist."),
            action: Translation.tr("Delete"), actionIcon: "delete",
            run: () => backend.playlistDelete(playlistId, result => {
                if (!result.ok) {
                    toast(Translation.tr("Could not delete the playlist"), "error", "error", "", null);
                    return;
                }
                loadPlaylists();
                forget(k => k.includes(playlistId) || k.includes("library"));
                toast(Translation.tr("Playlist deleted"), "delete", "info", "", null);
                MusicNav.back();
            })
        });
    }
    property bool fontsReady: false
    property bool keyboardNav: false
    property bool preferencesReady: false
    property bool preferencesWritable: false
    readonly property string statePath: Directories.appsState + "/music.json"
    property var account: null
    readonly property bool signedIn: Boolean(root.account?.signedIn)
    property var playlists: []
    property var homeData: null
    property string homeStatus: "idle"
    property string homeError: ""
    property int revision: 0

    readonly property alias backend: backend
    MusicBackend {
        id: backend
        onLoginFinished: {
            root.backend.session(result => {
                const ok = result.ok && result.data?.signedIn;
                root.account = result.ok ? result.data : root.account;
                if (root.loginState === "waiting")
                    root.loginState = ok ? "success" : result.error === "network" ? "network" : "cancelled";
                if (ok) {
                    root.clearCache();
                    root.loadProfile();
                    root.reload();
                }
            });
        }
    }

    property string homeFilter: ""
    property var rows: []
    property string pageTitle: ""
    property string pageStatus: "idle"
    property string pageFilter: ""
    property string cursor: ""
    property int pageRevision: 0
    property bool loadingMore: false
    property bool moreError: false
    property var profile: null

    function loadPlaylists(): void {
        if (!signedIn) {
            playlists = [];
            return;
        }
        backend.browse("library", {}, "playlists", "", result => {
            if (result.ok && signedIn)
                playlists = (result.data?.items || []).filter(x => x.playlistId).map(x =>
                    ({ title: x.title, id: x.playlistId, coverUrl: x.thumbnail || "" }));
        });
    }

    function loadPage(filter = "", more = false): void {
        const page = MusicNav.currentPage;
        const args = MusicNav.currentArgs;
        if (more && (loadingMore || !cursor)) return;
        const requestId = ++pageRevision;
        loadingMore = more;
        moreError = false;
        if (!more) {
            rows = [];
            cursor = "";
            pageFilter = filter;
            pageTitle = args.title || args.q || "";
        }
        if (page === "home" || page === "preferences" || page === "signin" || page === "queue"
            || (page === "library" && !signedIn)) {
            pageStatus = "ready";
            return;
        }
        if (!more) pageStatus = "loading";
        backend.browse(page, args, filter, cursor, result => {
            if (requestId !== pageRevision) return;
            loadingMore = false;
            if (!result.ok) {
                if (more) moreError = true;
                else pageStatus = result.error === "expired" ? "expired" : "error";
                return;
            }
            const data = result.data;
            if (page === "account") {
                profile = data;
                pageStatus = "ready";
                return;
            }
            const items = Array.isArray(data) ? data : data?.sections || data?.tracks || data?.items || [];
            pageTitle = data?.title || pageTitle;
            cursor = result.cursor || "";
            rows = more ? rows.concat(items) : items;
            pageStatus = rows.length ? "ready" : "empty";
        });
    }

    signal toastRequested(var toast)
    signal menuRequested(var spec)

    // kind: "info" | "error". actionFn runs when the action is pressed.
    function toast(text: string, icon: string, kind: string, actionLabel: string, actionFn): void {
        toastRequested({ text: text, icon: icon || "", kind: kind || "info", actionLabel: actionLabel || "", actionFn: actionFn || null });
    }

    // context: "track" | "collection" | "queue". anchor: Item (menu aligns to its right edge) or null + x/y in window.
    // Page-specific menus (hero ⋯): groups of { icon, label, run, danger }.
    function openActions(groups, anchor): void {
        menuRequested({ context: "actions", groups: groups, item: null, anchor: anchor, x: 0, y: 0, index: -1 });
    }
    function openMenu(context: string, item, anchor, x: real, y: real, index): void {
        menuRequested({ context: context, item: item, anchor: anchor || null, x: x, y: y, index: index ?? -1 });
    }

    // Sections carry no layout hint: classify by the item types the service sent.
    function sectionKind(section): string {
        const items = section?.items || [];
        if (!items.length) return "empty";
        const first = items[0].type || "";
        if (!items.every(i => (i.type || "") === first)) return "mixed";
        switch (first) {
        case "episode": return "episodes";
        case "song":
        case "video": return "tracks";
        case "album": return "albums";
        case "playlist": return "playlists";
        case "artist": return "artists";
        default: return "mixed";
        }
    }

    // Home filters double as moods and genres. Names come from the service.
    readonly property var moods: (homeData?.filters || []).map(f => ({ id: f.params, label: f.title, symbol: moodIcon(f.title) }))
    function moodIcon(name: string): string {
        const n = (name || "").toLowerCase();
        const map = [
            [/podcast/, "podcasts"], [/trein|workout|gym|academ/, "fitness_center"], [/relax|calm|chill/, "spa"],
            [/foco|focus|concentr|estud|study/, "self_improvement"], [/festa|party/, "celebration"],
            [/dormir|sleep|sono/, "bedtime"], [/romanc|amor|love/, "favorite"], [/energ|pump/, "bolt"],
            [/trist|sad/, "rainy"], [/positiv|feel ?good|alegr|happy/, "sentiment_satisfied"],
            [/tr[aâ]nsito|commut|carro|drive|viag/, "directions_car"], [/medita/, "self_improvement"]
        ];
        for (const [re, icon] of map)
            if (re.test(n)) return icon;
        return "category";
    }

    // Início A: service order, layout by kind (§9.1).
    readonly property var railBlocks: {
        const out = [];
        let quickUsed = false;
        let count = 0;
        for (const section of (homeData?.sections || [])) {
            const kind = sectionKind(section);
            if (kind === "empty") continue;
            if (kind === "episodes") out.push({ kind: "episodes", section: section });
            else if (kind === "tracks" && !quickUsed) {
                quickUsed = true;
                out.push({ kind: "quick", section: section });
            } else out.push({ kind: "shelf", section: section });
            count++;
            if (count === 3 && caps.recap) out.push({ kind: "recap" });
            if (count === 4 && !homeFilter && moods.length) out.push({ kind: "moods" });
        }
        if (count > 0 && count < 4 && !homeFilter && moods.length) out.push({ kind: "moods" });
        return out;
    }

    // Início B: the same sections, mapped to the expressive blocks (§9.2). Nothing is dropped.
    readonly property var dockBlocks: {
        const sections = (homeData?.sections || []).filter(s => sectionKind(s) !== "empty");
        const used = new Set();
        const take = pred => {
            const i = sections.findIndex((s, idx) => !used.has(idx) && pred(s, idx));
            if (i < 0) return null;
            used.add(i);
            return sections[i];
        };
        const kindOf = s => sectionKind(s);
        const again = homeData?.personalized && !homeFilter ? take((s, i) => i === 0 && kindOf(s) !== "episodes") : null;
        const hero = take(s => kindOf(s) === "playlists") || take(s => ["albums", "mixed"].includes(kindOf(s)));
        const albumIdx = sections.map((s, i) => i).filter(i => !used.has(i) && kindOf(sections[i]) === "albums");
        const releases = albumIdx.length ? take((s, i) => i === albumIdx[albumIdx.length - 1]) : null;
        const quick = take(s => kindOf(s) === "tracks");
        const chart = take(s => kindOf(s) === "tracks" && s.items.length >= MusicStyle.dockChartRows);
        const episodes = take(s => kindOf(s) === "episodes");
        const out = [];
        if (hero) out.push({ kind: "hero", section: hero });
        if (releases || moods.length || caps.recap) out.push({ kind: "row2", section: releases });
        if (again) out.push({ kind: "again", section: again });
        if (quick) out.push({ kind: "row4", section: quick });
        if (releases && releases.items.length > 1 || chart) out.push({ kind: "row5", section: releases, chart: chart });
        if (episodes) out.push({ kind: "episodes", section: episodes });
        sections.forEach((s, i) => {
            if (!used.has(i)) out.push({ kind: kindOf(s) === "episodes" ? "episodes" : "shelf", section: s });
        });
        return out;
    }

    // ▶ on a collection card: fetch its tracks, then play without leaving the page.
    function playContainer(item, sourceName): void {
        if (!item) return;
        if (item.videoId) {
            MusicPlayer.playCollection([item], 0, sourceName || "");
            return;
        }
        const page = item.type === "album" ? "album" : item.playlistId ? "playlist" : "";
        if (!page) {
            activate(item, [item], 0, sourceName);
            return;
        }
        backend.browse(page, { id: page === "album" ? item.browseId : item.playlistId }, "", "", result => {
            const data = result.data;
            const tracks = (Array.isArray(data) ? data : data?.tracks || data?.items || []).filter(t => t.videoId);
            if (result.ok && tracks.length) MusicPlayer.playCollection(tracks, 0, item.title || sourceName || "");
            else toast(Translation.tr("Could not play %1").arg(item.title || ""), "error", "error", "", null);
        });
    }

    function cardSubtitle(item): string {
        if (!item) return "";
        const who = subtitle(item);
        switch (item.type) {
        case "album": return [Translation.tr("Album"), who].filter(x => x).join(" · ");
        case "playlist": return [Translation.tr("Playlist"), who].filter(x => x).join(" · ");
        case "artist": return Translation.tr("Artist");
        default: return who;
        }
    }

    function subtitle(item): string {
        if (!item) return "";
        return item.artistsText || (item.artists || []).map(a => typeof a === "string" ? a : a?.name || "").join(", ") || item.album || "";
    }

    function activate(item, list, index, title): void {
        if (!item) return;
        if (item.type === "episode" && item.videoId && !list) {
            MusicNav.go("episode", { id: item.videoId, title: item.title });
        } else if (item.videoId) {
            MusicPlayer.playCollection(list || [item], list ? index : 0, title);
        } else if (item.type === "artist" || item.type === "album") {
            MusicNav.go(item.type, { id: item.browseId, title: item.title });
        } else if (item.type === "podcast" || /^MPSP/.test(item.browseId || "")) {
            MusicNav.go("podcast", { id: item.browseId, title: item.title, thumbnail: item.thumbnail || "" });
        } else if (item.params && !item.playlistId) {
            MusicNav.go("mood", { id: item.params, title: item.title });
        } else if (item.playlistId) {
            MusicNav.go("playlist", { id: item.playlistId, title: item.title });
        } else if (item.browseId) {
            MusicNav.go("album", { id: item.browseId, title: item.title });
        }
    }

    signal playlistChanged(string playlistId)
    function removeFromPlaylist(item): void {
        backend.playlistRemove(item.ownPlaylistId, item.videoId, item.setVideoId, result => {
            if (!result.ok) {
                toast(Translation.tr("Could not remove from the playlist"), "error", "error", "", null);
                return;
            }
            forget(k => k.includes(item.ownPlaylistId));
            playlistChanged(item.ownPlaylistId);
            toast(Translation.tr("Removed from %1").arg(item.ownPlaylistTitle || Translation.tr("the playlist")), "playlist_remove", "info", "", null);
        });
    }
    function addToPlaylist(playlistId: string, title: string, item, cb): void {
        backend.playlistAdd(playlistId, item.videoId, result => {
            if (result.ok) {
                forget(k => k.includes(playlistId));
                playlistChanged(playlistId);
            }
            if (cb) cb(result);
        });
    }
    function dismiss(item): void {
        backend.feedback(item.feedbackId, result => {
            if (!result.ok) {
                toast(Translation.tr("Could not dismiss the suggestion"), "error", "error", "", null);
                return;
            }
            const sections = (homeData?.sections || []).map(s => Object.assign({}, s, { items: s.items.filter(i => i.feedbackId !== item.feedbackId) }));
            homeData = Object.assign({}, homeData, { sections: sections });
            toast(Translation.tr("Removed from recommendations"), "thumb_down", "info", "", null);
        });
    }

    function startRadio(item): void {
        if (!item?.videoId && !item?.radioId) return;
        MusicNav.go("radio", { id: item.videoId || item.radioId, title: item.title || "", seed: item });
    }

    function start(): void {
        if (homeStatus !== "idle") return;
        const families = Qt.fontFamilies();
        fontsReady = families.includes(MusicStyle.fontMain) && families.includes(MusicStyle.fontTitle);
        reload();
    }

    function reload(filterId = ""): void {
        const current = ++revision;
        homeFilter = filterId;
        homeStatus = "loading";
        homeError = "";
        backend.session(result => {
            if (current !== revision) return;
            account = result.ok ? result.data : null;
            if (signedIn && !profile) loadProfile();
            backend.home(filterId, response => {
                if (current !== revision) return;
                homeData = response.ok ? response.data : null;
                homeError = response.error;
                if (!filterId) loadPlaylists();
                if (!response.ok) {
                    homeStatus = response.error === "expired" ? "expired" : "error";
                    if (response.error === "expired") loginState = "expired";
                }
                else if (homeData?.partial || homeData?.warning)
                    homeStatus = "partial";
                else
                    homeStatus = homeData?.sections?.length ? "ready" : "empty";
            });
        });
    }

    function flush(): void {
        saveTimer.stop();
        if (preferencesWritable) state.writeAdapter();
    }

    function shutdown(): void {
        ++revision;
        if (saveTimer.running) flush();
        backend.shutdown();
    }

    Timer {
        id: saveTimer
        interval: 500
        onTriggered: root.flush()
    }

    Process {
        id: mkdir
        command: ["mkdir", "-p", "--", Directories.appsState]
        onExited: code => {
            root.preferencesReady = true;
            root.preferencesWritable = code === 0;
            if (root.preferencesWritable) root.flush();
        }
    }

    FileView {
        id: state
        path: root.statePath
        printErrors: false
        atomicWrites: true
        blockWrites: true
        adapter: JsonAdapter {
            id: prefs
            property int version: 1
            property string homeStyle: "rail"
            property bool railCollapsed: false
            property real volume: 0.8
            property bool muted: false
            property var recentSearches: []
            property string lyricsProvider: "auto"
        }
        onLoaded: {
            root.preferencesWritable = prefs.version === 1;
            root.preferencesReady = true;
            if (!root.preferencesWritable) return;
            if (prefs.homeStyle !== "rail" && prefs.homeStyle !== "dock")
                prefs.homeStyle = "rail";
            prefs.volume = Math.max(0, Math.min(1, prefs.volume));
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) mkdir.running = true;
            else root.preferencesReady = true;
        }
        onAdapterUpdated: {
            if (root.preferencesWritable) saveTimer.restart();
        }
        onSaveFailed: root.preferencesWritable = false
    }
}
