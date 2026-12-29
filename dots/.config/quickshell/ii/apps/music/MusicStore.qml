pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.music
import qs.services
import "MusicSessionHelpers.js" as SessionHelpers

Singleton {
    id: root

    // Both home layouts consume the same snapshot. Playback appearance is independent.
    property alias homeStyle: prefs.homeStyle
    readonly property var homeStyles: ["rail", "dock", "immersive"]
    // Expressive layout's bottom dock: stacked (mini player over the tabs) or one of the
    // five alternatives. Only read when homeStyle is "dock".
    property alias dockStyle: prefs.dockStyle
    // Now Playing design: classic (cover shape + meta), cover (the cover fills the page), or clean (centered cover + progress ring).
    property alias npStyle: prefs.npStyle
    readonly property var npStyles: ["classic", "cover", "clean", "marquee", "curtain", "relief"]
    // Styles that theme the app from the cover, and those that take the whole window (their
    // own head instead of the app's; they open on the player, not on the last tab).
    readonly property bool npArtColors: ["cover", "marquee", "curtain", "relief"].includes(npStyle)
    readonly property bool npFullPage: ["marquee", "curtain", "relief"].includes(npStyle)
    property alias artColorScheme: prefs.artColorScheme
    property alias artColorsNowPlayingOnly: prefs.artColorsNowPlayingOnly
    readonly property var artColorSchemes: [
        "scheme-fidelity", "scheme-content", "scheme-vibrant", "scheme-expressive",
        "scheme-tonal-spot", "scheme-intense", "scheme-neutral", "scheme-monochrome",
        "scheme-fruit-salad", "scheme-rainbow", "auto"
    ]
    readonly property var dockStyles: ["stacked", "split", "widget", "cover", "ring", "tabs"]
    // Space the pages keep free at the bottom for the dock; the shell raises it for taller docks.
    property int dockReserve: MusicStyle.contentBottomDock
    property alias railCollapsed: prefs.railCollapsed
    property alias volume: prefs.volume
    property alias muted: prefs.muted
    property alias autoplay: prefs.autoplay
    property alias mixer: prefs.mixer                  // the mixer is optional, off until chosen
    property alias mixAlways: prefs.mixAlways          // like shuffle: stays on for whatever plays
    property alias mixOrder: prefs.mixOrder            // songs that fit each other go together
    property alias mixKickMarks: prefs.mixKickMarks         // the editor marks where the kicks land
    property alias mixCurvesBehind: prefs.mixCurvesBehind   // the editor shows the other tools' curves
    property alias mixLyricsPage: prefs.mixLyricsPage  // lyrics get their own page while mixing
    property alias mixTaste: prefs.mixTaste            // "smooth" | "club" | "wild"
    property alias normalize: prefs.normalize          // level the volume between tracks
    property alias miniCorner: prefs.miniCorner        // topLeft | topRight | bottomLeft | bottomRight
    property bool miniOpen: false
    property bool background: false                     // no window: playing from the system tray
    property alias closeToTray: prefs.closeToTray
    property bool ambientOpen: false
    property alias episodeSpeed: prefs.episodeSpeed    // podcasts only
    // Lyrics source for Now playing: "auto" or one provider of LyricsService.
    property alias lyricsProvider: prefs.lyricsProvider
    // Lyrics translation target (a language code), "" = off. MusicLyricsTranslation.
    property alias lyricsTranslation: prefs.lyricsTranslation
    property alias sourceStartup: prefs.sourceStartup
    property alias lastSource: prefs.lastSource
    readonly property var activePlaylists: MusicSources.online ? playlists : MusicSources.playlists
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
        like: MusicSources.online ? (capsAll || signedIn) : true,
        saveAlbum: MusicSources.online && (capsAll || signedIn),
        saveSong: MusicSources.online && (capsAll || signedIn),
        subscribe: MusicSources.online && (capsAll || signedIn),
        dismiss: MusicSources.online && capsAll,
        undoDismiss: false,
        historySync: MusicSources.online && capsAll,
        recap: MusicSources.online && capsAll,
        uploadsPlayback: MusicSources.online && capsAll,
        shuffle: true,
        repeat: false,
        downloads: false,
        playlistReorder: false,
        embeddedVideo: false
    })

    // ── Sessão ──────────────────────────────────────────────────────────────
    // preparing | waiting | success | cancelled | timeout | failed | keyring | expired | network | signedOut | ""
    property string loginState: ""
    property var loginReturn: null
    function signIn(): void {
        loginReturn = MusicNav.current?.page && MusicNav.current.page !== "signin" ? MusicNav.current : null;
        loginState = "preparing";
        if (MusicNav.currentPage !== "signin") MusicNav.go("signin");
        if (backend.fake) loginState = "waiting";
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
            clearPersistedSession();
            account = { signedIn: false };
            profile = null;
            playlists = [];
            likes = ({});
            saved = ({});
            playlistsSaved = ({});
            songsSaved = ({});
            subscribed = ({});
            clearCache();
            forgetHome();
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
        if (!MusicSources.online || !signedIn) {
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
    property var playlistsSaved: ({}) // playlistId → yes | no | pending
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
        if (!id) return;
        const srcKind = MusicSources.sourceKindOf(id);
        const isOnlineItem = srcKind === "online";
        if (isOnlineItem && !caps.like) return;
        if (!MusicSources.canRemoteMutate(srcKind)) return;
        const before = likeState(item);
        const want = before !== "yes";
        setMap("likes", id, "pending");
        backend.like(id, want, result => {
            if (result.ok) {
                const likedNow = result.data?.liked === false ? "no" : want ? "yes" : "no";
                setMap("likes", id, likedNow);
                forget(k => k.includes("liked") || k.includes("\"LM\""));
                if (!isOnlineItem && srcKind === MusicSources.current)
                    MusicSources.loadCatalog(MusicSources.current);
            } else {
                setMap("likes", id, before);
                toast(Translation.tr("Could not like this song."), "error", "error", Translation.tr("Try again"), () => toggleLike(item));
            }
        });
    }
    function toggleSaved(browseId: string): void {
        if (!browseId || !caps.saveAlbum) return;
        const before = saved[browseId] || "unknown";
        if (before === "pending") return;
        setMap("saved", browseId, "pending");
        backend.saveAlbum(browseId, before !== "yes", result => {
            setMap("saved", browseId, result.ok ? (result.data?.saved ? "yes" : "no") : before);
            if (result.ok) forget(k => k.includes(browseId) || k.includes("library"));
            else toast(Translation.tr("The service did not confirm the change. Refresh before trying again."), "sync_problem", "error", "", null);
        });
    }
    function isSaveablePlaylist(id: string): bool {
        if (!id) return false;
        if (isLocalPlaylistId(id) || MusicSources.sourceKindOf(id) !== "online") return false;
        if (id === "LM" || id === "SE" || id === "LL" || id === "WL") return false;
        if (id.startsWith("RD") || id.startsWith("OLAK")) return false;
        return true;
    }
    function isLocalPlaylistId(id: string): bool {
        const pid = String(id || "");
        return pid.startsWith("pl:") || pid.startsWith("m3u:");
    }
    function isSourcePlaylistId(id: string): bool {
        const pid = String(id || "");
        if (!pid) return false;
        if (isLocalPlaylistId(pid)) return true;
        if (MusicSources.sourceKindOf(pid) !== "online") return true;
        if (!MusicSources.online) return true;
        if (Array.isArray(MusicSources.playlists) && MusicSources.playlists.some(p => (p?.id || p?.playlistId) === pid))
            return true;
        return false;
    }
    function playlistSourceOf(id: string): string {
        const pid = String(id || "");
        if (isLocalPlaylistId(pid)) return "local";
        const kind = MusicSources.sourceKindOf(pid);
        if (kind !== "online") return kind;
        return MusicSources.online ? "online" : MusicSources.current;
    }
    function playlistSavedState(id: string): string {
        if (!id) return "unknown";
        if (playlistsSaved[id]) return playlistsSaved[id];
        if (playlists.some(p => (p.id || p.playlistId) === id)) return "yes";
        return "unknown";
    }
    function toggleSavedPlaylist(playlistId: string): void {
        if (!MusicSources.online || !signedIn || !isSaveablePlaylist(playlistId)) return;
        const before = playlistSavedState(playlistId);
        if (before === "pending") return;
        setMap("playlistsSaved", playlistId, "pending");
        backend.call({ op: "savePlaylist", playlistId: playlistId, enabled: before !== "yes" }, result => {
            setMap("playlistsSaved", playlistId, result.ok ? (result.data?.saved ? "yes" : "no") : before);
            if (result.ok) {
                forget(k => k.includes(playlistId) || k.includes("library"));
                loadPlaylists();
            } else {
                toast(Translation.tr("The service did not confirm the change. Refresh before trying again."), "sync_problem", "error", "", null);
            }
        });
    }
    function songSavedState(id): string {
        return id ? songsSaved[id] || "unknown" : "unknown";
    }
    function loadSongSaved(id: string): void {
        if (!id || !MusicSources.online || MusicSources.sourceKindOf(id) !== "online" || !signedIn || !(caps.saveSong || caps.like) || songsSaved[id]) return;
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
        if (before === "pending") return;
        setMap("subscribed", browseId, "pending");
        backend.subscribe(browseId, before !== "yes", result => {
            setMap("subscribed", browseId, result.ok ? (result.data?.subscribed ? "yes" : "no") : before);
            if (result.ok) forget(k => k.includes(browseId) || k.includes("library"));
            else toast(Translation.tr("The service did not confirm the change. Refresh before trying again."), "sync_problem", "error", "", null);
        });
    }
    function setHistorySync(enabled: bool): void {
        if (!caps.historySync) return;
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
    onNowPlayingOpenChanged: if (nowPlayingOpen && npFullPage && !queuePanelPending) nowPlayingTab = ""
    property string nowPlayingTab: "queue"
    property bool queuePanelPending: false
    function openQueuePanel(): void {
        nowPlayingTab = "queue";
        queuePanelPending = true;
        nowPlayingOpen = true;
    }
    function deletePlaylist(playlistId: string, title: string, count: int): void {
        const pid = String(playlistId || "");
        if (pid.startsWith("m3u:")) {
            toast(Translation.tr("Imported .m3u playlists are read-only"), "info", "info", "", null);
            return;
        }
        const src = playlistSourceOf(pid);
        const isSourcePlaylist = isSourcePlaylistId(pid);
        confirm({
            icon: "delete", danger: true,
            title: Translation.tr("Delete “%1”?").arg(title),
            body: count > 0
                ? (isSourcePlaylist
                    ? Translation.tr("The playlist and the order of its %1 songs will be removed. The audio files are not deleted.").arg(count)
                    : Translation.tr("The playlist and the order of its %1 songs disappear from your account. The songs stay on the service. To remove only one track, use Remove from this playlist.").arg(count))
                : Translation.tr("The playlist and its song order disappear. The songs themselves are kept."),
            action: Translation.tr("Delete"), actionIcon: "delete",
            run: () => {
                const done = result => {
                    if (!result.ok) {
                        toast(Translation.tr("Could not delete the playlist"), "error", "error", "", null);
                        return;
                    }
                    if (!isSourcePlaylist) loadPlaylists();
                    forget(k => k.includes(pid) || k.includes("library"));
                    playlistChanged(pid);
                    toast(Translation.tr("Playlist deleted"), "delete", "info", "", null);
                    MusicNav.back();
                };
                if (isSourcePlaylist)
                    MusicSources.mutate({ op: "sourcePlaylist", source: src, action: "delete", playlistId: pid }, done);
                else
                    backend.playlistDelete(pid, done);
            }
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
    property bool onlineLoadInFlight: false
    property int revision: 0

    // ── Opening with the last home ──────────────────────────────────────────
    // The first load shows what was on screen last time and reads the real one behind it. Both
    // halves of the new one (sections and taste) go in together, and only while the user is still
    // at the top: past that the page stays as it is, and the new one opens the app next time.
    property bool homeStale: false
    property real homeAt: 0                 // when the service last answered
    property bool homeScrolled: false       // MusicHomeList
    property string homeDataFilter: ""
    property var _nextHome: null
    property var _nextTaste: null
    function forgetHome(): void {
        familiar.clear();
        homeData = null;
        homeStale = false;
        _nextHome = null;
        _nextTaste = null;
        ++tasteRevision;
        tastePending = false;
        tasteData = emptyTaste();
    }
    function _listKey(list): string {
        return Array.from(list || []).map(i => i.videoId || i.playlistId || i.browseId || i.title).join(" ");
    }
    // A section with the same content keeps its object, and what is drawn of it stays.
    function _setHome(data, renewed = false): void {
        if (signedIn && !homeFilter) {
            const forgotten = (data?.sections || []).find(s => familiar.isForgotten(s));
            if (forgotten) familiar.takeForgotten(forgotten);
            if (!familiar.dealt || familiar.stale) familiar.deal(data, forgotten);
            // Ours holds its items; without ours it stays where the service put it.
            if (forgotten && familiar.opening.some(s => s.id === "while"))
                data = Object.assign({}, data, { sections: data.sections.filter(s => s !== forgotten) });
        }
        const old = homeData?.sections || [];
        const sections = capsAll ? data.sections : (data.sections || []).map(s =>
            old.find(o => o.title === s.title && _listKey(o.items) === _listKey(s.items)) ?? s)
            .map(s => renewed ? _unseenFirst(s, old) : s);
        if (renewed) homeAt = Date.now();
        homeData = Object.assign({}, data, { sections: sections });
    }
    // The service sends more songs than fit and repeats most of them from one time to the next:
    // the ones that were not on screen come first.
    function _unseenFirst(section, old): var {
        if (sectionKind(section) !== "tracks" || isChartSection(section) || isListenAgainSection(section)) return section;
        const before = Array.from(old.find(o => o.title === section.title)?.items || []).slice(0, MusicStyle.homeSongsShown);
        if (!before.length) return section;
        const seen = new Set(before.map(i => i.videoId));
        const items = Array.from(section.items);
        return Object.assign({}, section, {
            items: items.filter(i => !seen.has(i.videoId)).concat(items.filter(i => seen.has(i.videoId)))
        });
    }
    // The window is back after a while (tray, mini player): a new home, as when the app opens.
    // What is there stays until the answer, and for good if the user has scrolled by then.
    function renewHome(): void {
        if (!MusicSources.online || onlineLoadInFlight || homeFilter || !homeData?.sections?.length
                || Date.now() - homeAt < MusicStyle.homeRenewAfter) return;
        reload("", true, true);
        homeStale = true;
    }
    function _openStale(rev: int): void {
        const found = {};
        let left = signedIn ? 5 : 1;
        const done = (name, result) => {
            if (rev !== revision) return;
            if (result.ok) found[name] = result.data;
            if (--left > 0 || !MusicSources.online || homeStatus !== "loading" || !found.home?.sections?.length) return;
            // The layouts made from taste wait for the real one when there is no copy of it.
            if (found.liked && found.history) {
                const taste = Object.assign(emptyTaste(), { ready: true });
                for (const name of ["liked", "history", "albums", "artists"]) taste[name] = Array.from(found[name]?.items || []);
                if (!tasteData.ready) tasteData = taste;
            }
            homeStale = true;
            homeDataFilter = "";
            _setHome(found.home);
            homeStatus = "ready";
        };
        backend.home("", r => done("home", r), false, true);
        if (!signedIn) return;
        const list = (name, page, filter) => backend.browse(page, { stale: true }, filter, "", r => done(name, r));
        list("liked", "liked", "");
        list("history", "history", "");
        list("albums", "library", "albums");
        list("artists", "library", "artists");
    }
    function _settleHome(): void {
        if (!homeStale || !_nextHome || tastePending) return;
        const home = _nextHome;
        const taste = _nextTaste;
        const asked = homeRefreshing;   // by the user: it goes in wherever the page is
        _nextHome = null;
        _nextTaste = null;
        homeStale = false;
        if (homeScrolled && !asked) {
            homeData = Object.assign({}, homeData, { feedCursor: home.feedCursor, filters: home.filters });
            if (taste && _listKey(taste.liked) === _listKey(tasteData.liked))
                tasteData = Object.assign({}, tasteData, { likedCursor: taste.likedCursor, likedHasMore: taste.likedHasMore });
        } else {
            if (taste) tasteData = taste;
            _setHome(home, true);
        }
        homeStatus = _homeStatusOf(home);
    }
    function _homeStatusOf(data): string {
        return data?.partial || data?.warning ? "partial" : data?.sections?.length ? "ready" : "empty";
    }
    function _homeFailed(error: string, filterId: string): void {
        homeError = error;
        // Being offline is no reason to take away what is already there.
        if (homeData?.sections?.length && homeDataFilter === filterId && error !== "expired") {
            homeStale = false;
            _nextHome = null;
            homeStatus = "ready";
            if (!homeRetry.tries) toast(error === "network" ? Translation.tr("No connection. Showing what was here before")
                : Translation.tr("Could not refresh the home"), error === "network" ? "wifi_off" : "sync_problem", "info", "", null);
        } else {
            homeData = null;
            homeStale = false;
            homeStatus = error === "expired" ? "expired" : "error";
            if (error === "expired") loginState = "expired";
        }
        if (error === "network") homeRetry.start();
    }
    // Offline: tries again by itself, less and less often.
    readonly property Timer homeRetry: Timer {
        property int tries: 0
        interval: Math.min(60000, 4000 * Math.pow(2, tries))
        onTriggered: {
            if (!MusicSources.online || root.homeError !== "network" || root.onlineLoadInFlight) return;
            tries++;
            root.reload(root.homeFilter, false, true);
        }
    }
    property bool _keyringTold: false

    // Endless continuation of the home, shared by the three layouts.
    readonly property MusicHomeFeed homeFeed: MusicHomeFeed { store: root }
    // Shelves of what the user already likes, among the first sections and along the feed.
    readonly property MusicFamiliar familiar: MusicFamiliar { store: root }
    // The familiar shelves between a layout's own blocks: after the first `lead`, one every `step`.
    function withFamiliar(blocks, lead: int, step: int): var {
        const mine = homeFilter || !signedIn ? [] : familiar.opening.map(s => ({ kind: "shelf", section: s }));
        const out = [];
        blocks.forEach((b, i) => {
            out.push(b);
            if (mine.length && i + 1 >= lead && (i + 1 - lead) % step === 0) out.push(mine.shift());
        });
        return out.concat(mine);
    }

    // Pulled down at the top: everything again, past the caches, with the page left in place
    // until the new one is whole.
    property bool _refreshAsked: false
    readonly property bool homeRefreshing: _refreshAsked && (onlineLoadInFlight || homeStale)
    function refreshHome(): void {
        if (onlineLoadInFlight || homeRefreshing || !MusicSources.online) return;
        homeRetry.tries = 0;
        const shown = homeData?.sections?.length > 0;
        reload(homeFilter, true, shown);
        if (!shown) return;
        homeStale = true;
        _refreshAsked = true;
    }

    readonly property alias backend: backend
    MusicBackend {
        id: backend
        onLoginOpened: if (root.loginState === "preparing") root.loginState = "waiting"
        onLoginFinished: code => {
            // Closed or never opened: the account did not change.
            if (code !== 0) {
                if (["preparing", "waiting"].includes(root.loginState))
                    root.loginState = code === 10 ? "cancelled" : code === 11 ? "timeout" : "failed";
                return;
            }
            root.backend.session(result => {
                const ok = result.ok && result.data?.signedIn;
                root.account = result.ok ? result.data : root.account;
                if (["preparing", "waiting"].includes(root.loginState))
                    root.loginState = ok ? "success" : ["network", "keyring"].includes(result.error) ? result.error : "failed";
                if (ok) {
                    root.clearCache();
                    root.forgetHome();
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

    // ── Taste: what the user actually listens to ───────────────────────────────
    // Liked songs, history and the library's albums/artists, read once per home load
    // (the backend caches pages for 5 min). The dock home ranks its blocks by it.
    function emptyTaste(): var {
        return { liked: [], likedCursor: "", likedHasMore: false, history: [], albums: [], artists: [], ready: false };
    }
    property var tasteData: emptyTaste()

    // True while a taste load runs. The personal home waits for the first one (homeHeld):
    // building it from the feed alone showed the generic layout for a moment, then swapped.
    property bool tastePending: false
    property int tasteRevision: 0
    readonly property bool homeHeld: tastePending && !tasteData.ready && signedIn && !homeFilter

    function loadTaste(fresh = false): void {
        const rev = ++tasteRevision;
        if (!MusicSources.online || !signedIn) {
            tasteData = emptyTaste();
            tastePending = false;
            return;
        }
        tastePending = true;
        const out = { liked: [], likedCursor: "", likedHasMore: false, history: [], albums: [], artists: [], ready: true };
        let pending = 4;
        let got = 0;
        const done = () => {
            if (--pending > 0 || rev !== tasteRevision) return;
            // Offline: nothing arrived, so what is known stays.
            if (MusicSources.online && (got > 0 || !tasteData.ready)) {
                if (homeStale) _nextTaste = out;
                else {
                    tasteData = out;
                    // The first run has no saved songs: the shelves come from these.
                    if (!familiar.dealt && homeData && !homeFilter) familiar.deal(homeData);
                }
            }
            tastePending = false;
            _settleHome();
        };
        const get = (page, filter, key) => backend.browse(page, { refresh: fresh }, filter, "", r => {
            if (r.ok) {
                got++;
                out[key] = Array.from(r.data?.items || []);
                if (key === "liked") {
                    out.likedCursor = r.data?.cursor || "";
                    out.likedHasMore = Boolean(out.likedCursor && r.data?.hasMore !== false);
                }
            }
            done();
        });
        get("liked", "", "liked");
        get("history", "", "history");
        get("library", "albums", "albums");
        get("library", "artists", "artists");
    }

    // Names of an item's artists (objects or plain strings), lower-cased for matching.
    function artistKeys(item): var {
        // `artists` may be a sequence wrapper (delegate modelData): test length, not isArray.
        const raw = item?.artists?.length && typeof item.artists !== "string" ? Array.from(item.artists)
            : (item?.artistsText ? String(item.artistsText).split(/,|&| e | and /) : []);
        return raw.map(a => String(typeof a === "string" ? a : a?.name || "").trim().toLowerCase()).filter(Boolean);
    }

    readonly property var taste: {
        const t = tasteData;
        const score = {};
        const info = {};
        const add = (item, weight) => {
            const list = Array.isArray(item?.artists) ? item.artists : [];
            const ids = Array.isArray(item?.artistIds) ? item.artistIds : [];
            artistKeys(item).forEach((key, i) => {
                score[key] = (score[key] || 0) + weight;
                const a = list[i];
                const id = String((typeof a === "object" ? a?.id || a?.browseId : "") || ids[i] || "");
                if (!info[key]) info[key] = { title: typeof a === "string" ? a : (a?.name || key), browseId: id, thumbnail: "" };
                else if (!info[key].browseId && id) info[key].browseId = id;
            });
        };
        (t.liked || []).forEach(it => add(it, 3));
        (t.history || []).forEach(it => add(it, 2));
        (t.artists || []).forEach(a => {
            const key = String(a.title || "").trim().toLowerCase();
            if (!key) return;
            score[key] = (score[key] || 0) + 4;
            info[key] = Object.assign(info[key] || {}, { title: a.title, browseId: a.browseId || info[key]?.browseId || "", thumbnail: a.thumbnail || "" });
        });
        const ranked = Object.keys(score).sort((a, b) => score[b] - score[a]);
        const top = ranked.slice(0, MusicStyle.tasteTopArtists).map(k => Object.assign({ type: "artist", key: k, score: score[k] }, info[k]));
        // A face for artists the library doesn't list: the cover of a song of theirs.
        top.forEach(a => {
            if (a.thumbnail) return;
            const song = (t.liked || []).concat(t.history || []).find(it => artistKeys(it).includes(a.key));
            a.thumbnail = song?.thumbnail || "";
            a.fromCover = true;
        });
        const playlistIds = new Set((playlists || []).map(p => p.id));
        return {
            ready: !!t.ready,
            topArtists: top,
            artistSet: new Set(ranked.slice(0, MusicStyle.tasteMatchArtists)),
            playlistIds: playlistIds,
            liked: t.liked || [],
            history: t.history || [],
            albums: t.albums || []
        };
    }

    // How much a home section is about the user: share of its items by their artists,
    // from their playlists, or already in their history.
    function tasteScore(section): real {
        const items = section?.items || [];
        if (!items.length) return 0;
        const heard = new Set((taste.history || []).map(it => it.videoId).filter(Boolean));
        let hits = 0;
        items.forEach(it => {
            if (it.playlistId && taste.playlistIds.has(it.playlistId)) hits++;
            else if (it.videoId && heard.has(it.videoId)) hits++;
            else if (it.type === "artist" ? taste.artistSet.has(String(it.title || "").toLowerCase())
                     : artistKeys(it).some(k => taste.artistSet.has(k))) hits++;
        });
        return hits / items.length;
    }

    function loadPlaylists(fresh = false): void {
        if (!MusicSources.online || !signedIn) {
            playlists = [];
            return;
        }
        backend.browse("library", { refresh: fresh }, "playlists", "", result => {
            if (result.ok && MusicSources.online && signedIn)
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
        if (page === "home" || page === "preferences" || page === "sources" || page === "signin" || page === "queue"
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
    function toast(text: string, icon: string, kind: string, actionLabel: string, actionFn, group = ""): void {
        toastRequested({ group: group, text: text, icon: icon || "", kind: kind || "info", actionLabel: actionLabel || "", actionFn: actionFn || null });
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

    function normalizeSectionTitle(title): string {
        const raw = String(title || "").toLowerCase();
        const plain = typeof raw.normalize === "function"
            ? raw.normalize("NFD").replace(/[\u0300-\u036f]/g, "")
            : raw;
        return plain.replace(/[_-]+/g, " ").replace(/\s+/g, " ").trim();
    }

    function isListenAgainSection(section): bool {
        if (!section) return false;
        if (section.isListenAgain === true) return true;
        const t = normalizeSectionTitle(section.title);
        return /^(listen again|ouvir de novo|ouca de novo|ouvir novamente|ouca novamente|escutar de novo|escute de novo|escutar novamente|escute novamente)$/.test(t);
    }

    function isChartSection(section): bool {
        return /\b(charts?|top \d+|top songs|trending|paradas?|rankings?|mais (tocadas|ouvidas)|em alta|hits do momento)\b/
            .test(normalizeSectionTitle(section?.title));
    }

    function isAlbumsForYouSection(section): bool {
        const t = normalizeSectionTitle(section?.title);
        return t === "albuns para voce" || t === "albums for you";
    }

    // Início A: service order, layout by kind (§9.1).
    readonly property var railBlocks: {
        const out = [];
        const sections = homeData?.sections || [];
        let quickUsed = false;
        let count = 0;
        for (const section of sections) {
            const kind = sectionKind(section);
            if (kind === "empty") continue;
            if (kind === "episodes") out.push({ kind: "episodes", section: section });
            else if (isListenAgainSection(section)) out.push({ kind: "shelf", section: section, listenAgain: true });
            else if (kind === "tracks" && !quickUsed) {
                quickUsed = true;
                out.push({ kind: "quick", section: section });
            } else out.push({ kind: "shelf", section: section });
            count++;
            if (count === 3 && caps.recap) out.push({ kind: "recap" });
            if (count === 4 && !homeFilter && moods.length) out.push({ kind: "moods" });
        }
        if (count > 0 && count < 4 && !homeFilter && moods.length) out.push({ kind: "moods" });
        return count > 0 ? withFamiliar(out, 1, 1) : out;
    }

    // Início B: the same sections, mapped to the expressive blocks (§9.2). Nothing is dropped.
    // Dock home order (§9.2 HomeExpressiva), user first: the personal hero, what they played,
    // their liked songs and playlists, their quick picks and artists, then the feed's sections
    // ranked by taste; charts, releases, videos and podcasts close the page under "Discover".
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
        const personal = homeData?.personalized && !homeFilter;
        const again = personal ? take((s, i) => i === 0 && kindOf(s) !== "episodes") : null;
        const quick = take(s => kindOf(s) === "tracks" && (!taste.ready || tasteScore(s) > 0)) ;
        const out = [];
        const hasTaste = personal && signedIn && (taste.liked.length || taste.topArtists.length);
        if (hasTaste) out.push({ kind: "hero" });
        if (again) out.push({ kind: "again", section: again });
        if (hasTaste && (taste.liked.length || playlists.length)) out.push({ kind: "yours" });
        if (quick) out.push({ kind: "row4", section: quick });
        const counted = MusicStats.topArtists("all", MusicStyle.tasteTopArtists, MusicStats.onlineOnly);
        if (hasTaste && taste.topArtists.length >= MusicStyle.tasteArtistsMin) {
            // "Most played" needs counts; until then the row says where it comes from.
            const ranked = counted.length >= MusicStyle.tasteArtistsMin;
            out.push({ kind: "artists", section: {
                title: ranked ? Translation.tr("Artists you play most") : Translation.tr("Artists for you"),
                items: ranked ? counted.map(a => Object.assign({}, a, taste.topArtists.find(t => t.key === a.key) || {})) : taste.topArtists
            } });
        }
        // The feed, user-shaped sections first (stable within equal scores).
        const rest = sections.map((s, i) => ({ s: s, i: i, score: taste.ready ? tasteScore(s) : 0 }))
            .filter(x => !used.has(x.i));
        const mine = rest.filter(x => x.score >= MusicStyle.tasteSectionMin).sort((x, y) => y.score - x.score || x.i - y.i);
        mine.forEach(x => { used.add(x.i); out.push({ kind: kindOf(x.s) === "episodes" ? "episodes" : "shelf", section: x.s }); });
        if (hasTaste && taste.albums.length >= 2)
            out.push({ kind: "shelf", section: { title: Translation.tr("Albums in your library"), items: taste.albums, kind: "albums" } });
        // What they know well goes in right after "Listen again".
        const lead = out.filter(b => ["hero", "again"].includes(b.kind)).length;
        const known = sections.length ? withFamiliar(out, Math.max(1, lead), 1) : out;
        // Discover: everything else, after a caption.
        const albumIdx = sections.map((s, i) => i).filter(i => !used.has(i) && kindOf(sections[i]) === "albums");
        const releases = albumIdx.length ? take((s, i) => i === albumIdx[albumIdx.length - 1]) : null;
        // Numbered only when the service itself calls the section a chart.
        const chart = take(s => kindOf(s) === "tracks" && isChartSection(s) && s.items.length >= MusicStyle.dockChartRows);
        const episodes = take(s => kindOf(s) === "episodes");
        const discover = [];
        if (!hasTaste) {
            const hero = take(s => kindOf(s) === "playlists") || take(s => ["albums", "mixed"].includes(kindOf(s)));
            if (hero) known.unshift({ kind: "heroFeed", section: hero });
        }
        if (releases || moods.length || caps.recap) discover.push({ kind: "row2", section: releases });
        if (releases && releases.items.length > 1 || chart) discover.push({ kind: "row5", section: releases, chart: chart });
        sections.forEach((s, i) => {
            if (!used.has(i)) discover.push({ kind: kindOf(s) === "episodes" ? "episodes" : "shelf", section: s });
        });
        if (episodes) discover.push({ kind: "episodes", section: episodes });
        if (discover.length && known.length) known.push({ kind: "divider" });
        return known.concat(discover);
    }


    // ▶ on a collection card: fetch its tracks, then play without leaving the page.
    function playContainer(item, sourceName): void {
        if (!item) return;
        if (item.videoId) {
            MusicPlayer.playRadio(item, sourceName);
            return;
        }
        if (!MusicSources.online) {
            const listOf = v => {
                if (!v) return [];
                if (typeof v.length === "number") return Array.from(v);
                if (typeof v.count === "number" && typeof v.get === "function") {
                    const out = [];
                    for (let i = 0; i < v.count; i++) out.push(v.get(i));
                    return out;
                }
                return [];
            };
            const directTracks = listOf(item.tracks).filter(t => !!t?.videoId);
            if (directTracks.length) {
                const sp = item.type === "album" ? "album" : item.type === "artist" ? "artist" : (item.playlistId ? "playlist" : "");
                const sid = item.browseId || item.playlistId || item.id || "";
                MusicPlayer.playCollection(directTracks, 0, item.title || sourceName || "", sp, sid);
                return;
            }
            const catalogTracks = Array.isArray(MusicSources.tracks) ? MusicSources.tracks : [];
            if (item.type === "album") {
                const wantedId = String(item.browseId || item.id || "");
                const wantedAlbum = String(item.title || "").trim().toLowerCase();
                const wantedArtist = String(item.artist || "").trim().toLowerCase();
                const albumTracks = catalogTracks.filter(t => {
                    if (!t?.videoId) return false;
                    if (wantedId && t.albumId && String(t.albumId) === wantedId) return true;
                    if (!wantedAlbum) return false;
                    const ta = String(t.album || "").trim().toLowerCase();
                    if (ta !== wantedAlbum) return false;
                    if (wantedArtist) {
                        const tar = String(t.artist || t.artistsText || "").trim().toLowerCase();
                        return tar === wantedArtist;
                    }
                    return true;
                });
                if (albumTracks.length) {
                    MusicPlayer.playCollection(albumTracks, 0, item.title || sourceName || "", "album", wantedId);
                    return;
                }
            }
            if (item.type === "artist") {
                const wantedArtist = String(item.title || "").trim().toLowerCase();
                const artistTracks = wantedArtist ? catalogTracks.filter(t => {
                    if (!t?.videoId) return false;
                    return String(t.artist || t.artistsText || "").trim().toLowerCase() === wantedArtist;
                }) : [];
                if (artistTracks.length) {
                    MusicPlayer.playCollection(artistTracks, 0, item.title || sourceName || "", "artist", String(item.browseId || item.id || ""));
                    return;
                }
            }
            const pid = item.playlistId || item.id || "";
            const pl = MusicSources.playlists.find(p => p.id === pid || p.playlistId === pid);
            const ids = Array.isArray(item.videoIds) ? item.videoIds : (pl?.videoIds || []);
            const tracks = MusicSources.resolvePlaylistTracks(ids);
            if (tracks.length) {
                MusicPlayer.playCollection(tracks, 0, item.title || sourceName || "", "playlist", pid);
                return;
            }
            toast(Translation.tr("Could not play %1: none of its songs are in your sources").arg(item.title || ""), "error", "error", "", null);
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
            if (result.ok && tracks.length) {
                const sourceId = page === "album" ? item.browseId : item.playlistId;
                const continuation = page === "playlist" && data?.cursor && data?.hasMore !== false
                    ? {
                        params: { op: "page", playlistId: item.playlistId, limit: 50 },
                        cursor: data.cursor,
                        hasMore: true
                    }
                    : null;
                MusicPlayer.playCollection(tracks, 0, item.title || sourceName || "", page, sourceId || "", continuation);
            }
            else toast(result.ok
                ? Translation.tr("Could not play %1: it has no playable songs").arg(item.title || "")
                : Translation.tr("Could not play %1: %2").arg(item.title || "").arg(MusicPlayer.describeError({ kind: result.error || "" }) || Translation.tr("it could not be loaded")),
                "error", "error", "", null);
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

    // A song starts its own radio; `inOrder` is for lists that are meant to be heard as they are
    // (charts, library), and songs of your files always play with their list.
    function activate(item, list, index, title, inOrder): void {
        if (!item) return;
        if (item.type === "episode" && item.videoId && !list) {
            MusicNav.go("episode", { id: item.videoId, title: item.title });
        } else if (item.videoId) {
            if (inOrder || item.type === "episode" || MusicSources.sourceKindOf(item.videoId) !== "online")
                MusicPlayer.playCollection(list || [item], list ? index : 0, title);
            else
                MusicPlayer.playRadio(item, title);
        } else if (item.type === "artist") {
            MusicNav.openArtist(item.title, item.browseId);
        } else if (item.type === "album") {
            MusicNav.openAlbum(item.title, item.browseId);
        } else if (item.type === "podcast" || /^MPSP/.test(item.browseId || "")) {
            MusicNav.go("podcast", { id: item.browseId, title: item.title, thumbnail: item.thumbnail || "" });
        } else if (item.params && !item.playlistId) {
            MusicNav.go("mood", { id: item.params, title: item.title });
        } else if (item.playlistId) {
            MusicNav.openPlaylist(item.title, item.playlistId);
        } else if (item.browseId) {
            MusicNav.openAlbum(item.title, item.browseId);
        }
    }

    signal playlistChanged(string playlistId)
    function removeFromPlaylist(item): void {
        const pid = String(item?.ownPlaylistId || "");
        if (pid.startsWith("m3u:")) {
            toast(Translation.tr("Imported .m3u playlists are read-only"), "info", "info", "", null);
            return;
        }
        const src = playlistSourceOf(pid);
        const isSourcePlaylist = isSourcePlaylistId(pid);
        const done = result => {
            if (!result.ok) {
                toast(Translation.tr("Could not remove from the playlist"), "error", "error", "", null);
                return;
            }
            forget(k => k.includes(pid));
            playlistChanged(pid);
            toast(Translation.tr("Removed from %1").arg(item.ownPlaylistTitle || Translation.tr("the playlist")), "playlist_remove", "info", "", null);
        };
        if (isSourcePlaylist)
            MusicSources.mutate({ op: "sourcePlaylist", source: src, action: "remove", playlistId: pid, videoId: item.videoId }, done);
        else
            backend.playlistRemove(pid, item.videoId, item.setVideoId, done);
    }
    // One after the other: the services take them in order and may refuse a single one.
    function addManyToPlaylist(playlistId: string, title: string, items, cb): void {
        const list = Array.from(items || []);
        let failed = 0;
        const step = i => {
            if (i >= list.length) {
                if (cb) cb({ ok: failed < list.length, failed: failed });
                return;
            }
            addToPlaylist(playlistId, title, list[i], result => {
                if (!result.ok) failed++;
                step(i + 1);
            });
        };
        step(0);
    }
    function dropOnPlaylist(playlistId: string, title: string, items): void {
        addManyToPlaylist(playlistId, title, items, result => {
            if (result.ok) toast(Translation.tr("Added to %1").arg(title), "playlist_add_check", "info", Translation.tr("View"), () => MusicNav.openPlaylist(title, playlistId));
            if (result.failed > 0) toast(Translation.tr("%1 songs could not be added").arg(result.failed), "error", "error", "", null);
        });
    }
    function removeManyFromPlaylist(items): void {
        const list = Array.from(items || []).filter(i => i.ownPlaylistId);
        if (list.length < 2) return list.forEach(item => removeFromPlaylist(item));
        const pid = list[0].ownPlaylistId;
        let failed = 0;
        const step = i => {
            if (i < list.length)
                return backend.playlistRemove(pid, list[i].videoId, list[i].setVideoId, result => {
                    if (!result.ok) failed++;
                    step(i + 1);
                });
            forget(k => k.includes(pid));
            playlistChanged(pid);
            if (failed > 0) toast(Translation.tr("%1 songs could not be removed").arg(failed), "error", "error", "", null);
            else toast(Translation.tr("%1 songs removed").arg(list.length), "playlist_remove", "info", "", null);
        };
        step(0);
    }
    function addToPlaylist(playlistId: string, title: string, item, cb): void {
        const pid = String(playlistId || "");
        if (pid.startsWith("m3u:")) {
            const res = { ok: false, error: "read_only" };
            toast(Translation.tr("Imported .m3u playlists are read-only"), "info", "info", "", null);
            if (cb) cb(res);
            return;
        }
        const src = playlistSourceOf(pid);
        const isSourcePlaylist = isSourcePlaylistId(pid);
        const done = result => {
            if (result.ok) {
                forget(k => k.includes(pid));
                playlistChanged(pid);
            }
            if (cb) cb(result);
        };
        if (isSourcePlaylist)
            MusicSources.mutate({ op: "sourcePlaylist", source: src, action: "add", playlistId: pid, videoId: item.videoId }, done);
        else
            backend.playlistAdd(pid, item.videoId, done);
    }
    function dismiss(item): void {
        if (!caps.dismiss) return;
        backend.feedback(item.feedbackId, result => {
            if (!result.ok) {
                toast(Translation.tr("Could not dismiss the suggestion"), "error", "error", "", null);
                return;
            }
            const sections = (homeData?.sections || []).map(s => Object.assign({}, s, { items: s.items.filter(i => i.feedbackId !== item.feedbackId) }));
            homeData = Object.assign({}, homeData, { sections: sections });
            homeFeed.removeItem(item.feedbackId);
            toast(Translation.tr("Removed from recommendations"), "thumb_down", "info", "", null);
        });
    }

    function startRadio(item): void {
        const vid = String(item?.videoId || "");
        if (!vid && !item?.radioId) return;
        const kind = MusicSources.sourceKindOf(vid);
        if (kind === "local") return;
        if (kind !== "online") {
            MusicSources.request({ op: "sourceRelated", videoId: vid, instantMix: true }, res => {
                const raw = res?.ok
                    ? (Array.isArray(res.data?.tracks) ? res.data.tracks : (Array.isArray(res.data) ? res.data : []))
                    : [];
                const seen = ({});
                seen[vid] = true;
                const seedTrack = MusicSources.trackById(vid) || item;
                const list = [seedTrack];
                for (const t of raw) {
                    const tid = String(t?.videoId || "");
                    if (!tid || seen[tid]) continue;
                    seen[tid] = true;
                    list.push(MusicSources.trackById(tid) || MusicSources.normalizeTrack(t, kind) || t);
                }
                const mixTitle = item?.title
                    ? Translation.tr("Instant Mix · %1").arg(item.title)
                    : Translation.tr("Instant Mix");
                MusicPlayer.playCollection(list, 0, mixTitle, "", "");
                if (!res?.ok || raw.length === 0)
                    toast(Translation.tr("No similar songs found; playing this song"), "auto_awesome", "info", "", null);
            });
            return;
        }
        if (!MusicSources.online) {
            toast(Translation.tr("Switch to Online to start radio for this song"), "language", "info", "", null);
            return;
        }
        MusicNav.go("radio", { id: vid || item.radioId, title: item.title || "", seed: item });
    }

    function start(): void {
        const families = Qt.fontFamilies();
        fontsReady = families.includes(MusicStyle.fontMain) && families.includes(MusicStyle.fontTitle);
        if (preferencesReady) {
            MusicSources.initFromPrefs();
            if (MusicSources.online)
                ensureOnlineLoaded();
        }
        MusicStats.start();
        if (!MusicIntegrations.ready && (backend.fake.length === 0 || backend.fake === "fixture"))
            MusicIntegrations.refresh();
    }

    function ensureOnlineLoaded(): void {
        if (!MusicSources.online) return;
        if (homeStatus === "idle" || (homeStatus === "loading" && !onlineLoadInFlight))
            reload();
    }

    // F5: the page on screen again, past every cache. Each MusicQuery answers the signal.
    signal refreshRequested()
    property int refreshAnswers: 0
    function refreshPage(): void {
        if (!MusicSources.online) {
            if (!MusicSources.loading) MusicSources.refresh(null, { force: true });
        } else if (MusicNav.currentPage === "home") {
            if (homeStatus !== "loading") reload(homeFilter, true);
            return;
        }
        refreshAnswers = 0;
        refreshRequested();
        if (refreshAnswers > 0 || !MusicSources.online)
            toast(Translation.tr("Refreshing"), "refresh", "info", "", null);
    }

    // `fresh` skips the backend's saved pages, here and in the feed below. `quiet` leaves the
    // page as it is until there is an answer.
    function reload(filterId = "", fresh = false, quiet = false): void {
        if (!MusicSources.online) return;
        const current = ++revision;
        // Opening shows the last home at once, so the one asked for can always be a new one.
        const opening = !filterId && !homeData;
        homeFilter = filterId;
        homeFeed.reset();
        homeFeed.fresh = fresh;
        _refreshAsked = false;
        if (fresh) familiar.reshuffle();
        homeRetry.stop();
        if (!quiet) {
            homeRetry.tries = 0;
            homeStatus = "loading";
            homeError = "";
        }
        homeStale = false;
        _nextHome = null;
        _nextTaste = null;
        onlineLoadInFlight = true;
        backend.session(result => {
            if (current !== revision) return;
            if (!MusicSources.online) {
                onlineLoadInFlight = false;
                if (homeStatus === "loading") homeStatus = "idle";
                return;
            }
            // The backend itself did not start: asking for the rest would only start it again.
            if (["backend", "network", "unavailable"].includes(result.error)) {
                onlineLoadInFlight = false;
                _homeFailed(result.error, filterId);
                return;
            }
            // A keyring that does not answer is not a sign-out: keep the account already known.
            account = result.ok ? result.data : account ?? { signedIn: false };
            if (result.error === "keyring" && !_keyringTold) {
                _keyringTold = true;
                toast(Translation.tr("The system keyring is locked or not running, so your account is not available"), "key_off", "error", "", null);
            }
            if (!filterId && !fresh && !quiet && !homeData) _openStale(current);
            if (signedIn && !profile) loadProfile();
            // In parallel with the feed: the personal home is built from both.
            if (!filterId) loadTaste(fresh);
            backend.home(filterId, response => {
                if (current !== revision) return;
                onlineLoadInFlight = false;
                if (!MusicSources.online) {
                    if (homeStatus === "loading") homeStatus = "idle";
                    return;
                }
                if (!filterId) loadPlaylists(fresh);
                if (!filterId && response.ok) familiar.collect(fresh);
                if (!response.ok) {
                    _homeFailed(response.error, filterId);
                    return;
                }
                homeError = "";
                homeRetry.tries = 0;
                if (homeStale) {
                    _nextHome = response.data;
                    _settleHome();
                    return;
                }
                homeDataFilter = filterId;
                homeStatus = _homeStatusOf(response.data);
                _setHome(response.data, true);
            }, fresh || opening);
        });
    }

    // ── Sleep timer ─────────────────────────────────────────────────────────
    property int sleepMinutesLeft: 0
    property bool sleepAtTrackEnd: false
    readonly property bool sleepActive: root.sleepAtTrackEnd || root.sleepMinutesLeft > 0
    readonly property string sleepShort: root.sleepAtTrackEnd ? Translation.tr("End of track") : Translation.tr("%1m").arg(root.sleepMinutesLeft)
    readonly property string sleepText: root.sleepAtTrackEnd ? Translation.tr("Stops at the end of this track")
        : root.sleepMinutesLeft > 0 ? Translation.tr("Sleep timer · %1 min left").arg(root.sleepMinutesLeft)
        : Translation.tr("Sleep timer")
    property real _sleepDeadlineMs: 0
    property bool _sleepPausePending: false
    property int _sleepPauseSerial: -1

    function setSleepTimer(minutes): void {
        root._sleepPausePending = false;
        root._sleepPauseSerial = -1;
        const atEnd = Number(minutes) < 0;      // -1: when the current track ends
        const mins = Math.max(0, Math.min(1440, Math.floor(Number(minutes) || 0)));
        const hadEnd = root.sleepAtTrackEnd;
        root.sleepAtTrackEnd = atEnd;
        if (atEnd) {
            sleepTimer.stop();
            root._sleepDeadlineMs = 0;
            root.sleepMinutesLeft = 0;
            toast(Translation.tr("Playback stops at the end of this track"), "bedtime", "info", "", null);
            return;
        }
        if (mins <= 0) {
            const wasActive = hadEnd || root._sleepDeadlineMs > 0 || sleepTimer.running;
            sleepTimer.stop();
            root._sleepDeadlineMs = 0;
            root.sleepMinutesLeft = 0;
            if (wasActive)
                toast(Translation.tr("Sleep timer cancelled"), "timer_off", "info", "", null);
            return;
        }
        root._sleepDeadlineMs = Date.now() + mins * 60000;
        root.sleepMinutesLeft = mins;
        sleepTimer.restart();
        toast(Translation.tr("Sleep timer set for %1 min").arg(mins), "bedtime", "info", "", null);
    }

    Timer {
        id: sleepTimer
        interval: 1000
        repeat: true
        running: false
        onTriggered: {
            const remainingMs = root._sleepDeadlineMs - Date.now();
            if (remainingMs <= 0) {
                sleepTimer.stop();
                root._sleepDeadlineMs = 0;
                root.sleepMinutesLeft = 0;
                const wasLoading = MusicPlayer.hasTrack && MusicPlayer.state === "loading";
                const loadingSerial = wasLoading ? MusicPlayer.trackSerial : -1;
                if (MusicPlayer.hasTrack && (MusicPlayer.state === "playing" || MusicPlayer.state === "loading"))
                    MusicPlayer.pause();
                if (wasLoading) {
                    root._sleepPauseSerial = loadingSerial;
                    root._sleepPausePending = true;
                }
                root.toast(Translation.tr("Sleep timer ended — playback paused"), "bedtime", "info", "", null);
                root.saveSession();
                return;
            }
            const nextMin = Math.max(1, Math.ceil(remainingMs / 60000));
            if (nextMin !== root.sleepMinutesLeft)
                root.sleepMinutesLeft = nextMin;
        }
    }

    Connections {
        target: root.backend
        function onPlaybackEvent(msg) {
            if (msg?.event === "loaded" && root._sleepPausePending) {
                const expectedSerial = root._sleepPauseSerial;
                root._sleepPausePending = false;
                root._sleepPauseSerial = -1;
                if (expectedSerial === MusicPlayer.trackSerial) {
                    Qt.callLater(() => {
                        if (MusicPlayer.hasTrack && MusicPlayer.state === "playing"
                                && MusicPlayer.trackSerial === expectedSerial) {
                            MusicPlayer.pause();
                            root.saveSession();
                        }
                    });
                }
            }
        }
    }

    // ── Session persistence (queue + position, no audio until Play) ─────────
    readonly property string sessionPath: Directories.appsState + "/music-session.json"
    readonly property string sessionPosPath: Directories.appsState + "/music-session-pos.json"
    readonly property bool sessionPrivacyReady: MusicIntegrations.ready
    readonly property bool sessionPrivate: Boolean(MusicIntegrations.prefs?.private)
    property bool _queueTouchedInPrivate: false
    property int _privateQueueSerial: -1
    readonly property bool canPersistSession: root.preferencesReady && root.preferencesWritable
        && root.sessionPrivacyReady && !root.sessionPrivate && !root._queueTouchedInPrivate
    property bool _sessionLoaded: false
    property bool _sessionPosLoaded: false
    property bool _sessionRestoreDone: false
    readonly property bool sessionRestored: _sessionRestoreDone
    property bool _sessionSaveFailed: false
    property bool _suppressSessionSave: false
    property var _pendingSession: null
    property var _pendingSessionPos: null
    property bool _queueDirty: false
    property string _lastQueueKey: ""
    property int _lastFullIndex: -1
    property real _lastFullPosMs: 0
    property string _lastPosCheckpointKey: ""

    onPreferencesReadyChanged: root._tryRestoreSession()
    onSessionPrivacyReadyChanged: root._tryRestoreSession()
    onSessionPrivateChanged: {
        if (root.sessionPrivate) {
            sessionSaveTimer.stop();
            sessionPositionTimer.stop();
        } else if (root._queueTouchedInPrivate && MusicPlayer.queueSerial !== root._privateQueueSerial) {
            root._queueTouchedInPrivate = false;
            root._privateQueueSerial = -1;
        }
    }

    function _globalQueueIndex(): int {
        if (MusicPlayer.currentIndex < 0) return -1;
        const headLen = MusicPlayer.windowHead && typeof MusicPlayer.windowHead.length === "number"
            ? MusicPlayer.windowHead.length
            : 0;
        return headLen + MusicPlayer.currentIndex;
    }

    function _tryRestoreSession(): void {
        if (root._sessionRestoreDone)
            return;
        if (!root.preferencesReady || !root._sessionLoaded || !root._sessionPosLoaded || !root.sessionPrivacyReady)
            return;
        root._sessionRestoreDone = true;
        const rawPending = root._pendingSession;
        const rawPos = root._pendingSessionPos;
        root._pendingSession = null;
        root._pendingSessionPos = null;
        if (MusicHandoff.incoming) {
            MusicPlayer.adoptState(MusicHandoff.incoming.player);
            if (MusicHandoff.incoming.sleep) root.setSleepTimer(MusicHandoff.incoming.sleep);
            return;
        }
        if (root.sessionPrivate)
            return;
        if (!rawPending || !rawPending.rows || !rawPending.rows.length)
            return;
        const pending = rawPos ? SessionHelpers.applyPositionCheckpoint(rawPending, rawPos) : rawPending;
        if (MusicPlayer.queue.count > 0 || MusicPlayer.hasTrack || MusicPlayer.state !== "idle")
            return;
        if (typeof MusicPlayer.restoreSession !== "function")
            return;
        root._lastQueueKey = pending.queueKey || SessionHelpers.computeQueueKey(pending.rows);
        root._lastFullIndex = rawPending.index;
        root._lastFullPosMs = rawPending.positionMs;
        root._lastPosCheckpointKey = pending.index + ":" + Math.round(pending.positionMs);
        root._queueDirty = false;
        root._suppressSessionSave = true;
        try {
            MusicPlayer.restoreSession(pending.rows, pending.index, pending.positionMs);
        } finally {
            root._suppressSessionSave = false;
        }
    }

    function _onQueueMutated(): void {
        if (root.sessionPrivate) {
            root._queueTouchedInPrivate = true;
            root._privateQueueSerial = MusicPlayer.queueSerial;
            return;
        }
        root._queueDirty = true;
        root.scheduleSessionSave();
    }

    function scheduleSessionSave(): void {
        if (!root.canPersistSession || !root._sessionRestoreDone || root._suppressSessionSave)
            return;
        sessionSaveTimer.restart();
    }

    function savePositionCheckpoint(): void {
        sessionPositionTimer.stop();
        if (!root.canPersistSession || !root._sessionRestoreDone || root._suppressSessionSave)
            return;
        if (root._sessionSaveFailed)
            return;
        if (root._queueDirty || !root._lastQueueKey) {
            root.saveSession();
            return;
        }
        const globalIndex = root._globalQueueIndex();
        if (globalIndex < 0)
            return;
        const cp = SessionHelpers.buildPositionCheckpoint(
            root._lastQueueKey,
            globalIndex,
            MusicPlayer.positionMs,
            MusicPlayer.durationMs
        );
        if (!cp)
            return;
        const cpKey = cp.index + ":" + Math.round(cp.positionMs);
        if (cpKey === root._lastPosCheckpointKey)
            return;
        root._lastPosCheckpointKey = cpKey;
        sessionPosState.setText(JSON.stringify(cp));
    }

    function saveSession(force = false, syncFull = false): void {
        sessionSaveTimer.stop();
        sessionPositionTimer.stop();
        if (!root.canPersistSession || !root._sessionRestoreDone || root._suppressSessionSave)
            return;
        if (root._sessionSaveFailed)
            return;
        if (!force && !syncFull && !root._queueDirty && root._lastQueueKey) {
            root.savePositionCheckpoint();
            return;
        }
        const globalIndex = root._globalQueueIndex();
        if (!force && syncFull && !root._queueDirty && root._lastQueueKey) {
            const clampedPos = MusicPlayer.durationMs > 0
                ? Math.min(Math.max(0, MusicPlayer.durationMs - SessionHelpers.SEEK_END_GUARD_MS), Math.max(0, Number(MusicPlayer.positionMs) || 0))
                : Math.max(0, Number(MusicPlayer.positionMs) || 0);
            if (globalIndex === root._lastFullIndex && Math.round(clampedPos) === Math.round(root._lastFullPosMs))
                return;
        }
        const payload = SessionHelpers.buildSessionPayload(
            MusicPlayer.queue,
            MusicPlayer.currentIndex,
            MusicPlayer.positionMs,
            SessionHelpers.MAX_LOGICAL_QUEUE_ROWS,
            MusicPlayer.windowHead,
            MusicPlayer.windowTail,
            MusicPlayer.recommendationUids
        );
        if (!force
                && payload.queueKey === root._lastQueueKey
                && payload.index === root._lastFullIndex
                && Math.round(payload.positionMs) === Math.round(root._lastFullPosMs)) {
            root._queueDirty = false;
            return;
        }
        root._queueDirty = false;
        root._lastQueueKey = payload.queueKey;
        root._lastFullIndex = payload.index;
        root._lastFullPosMs = payload.positionMs;
        root._lastPosCheckpointKey = payload.index + ":" + Math.round(payload.positionMs);
        sessionState.setText(JSON.stringify(payload));
        if (payload.queueKey) {
            const cp = SessionHelpers.buildPositionCheckpoint(
                payload.queueKey,
                payload.index,
                payload.positionMs,
                payload.rows[payload.index]?.durationMs || 0
            );
            if (cp) {
                cp.savedAt = payload.savedAt;
                sessionPosState.setText(JSON.stringify(cp));
            }
        } else {
            sessionPosState.setText("{}");
        }
    }

    function clearPersistedSession(): void {
        sessionSaveTimer.stop();
        sessionPositionTimer.stop();
        root._pendingSession = null;
        root._pendingSessionPos = null;
        root._sessionRestoreDone = true;
        const empty = SessionHelpers.emptySession();
        root._queueDirty = false;
        root._lastQueueKey = "";
        root._lastFullIndex = -1;
        root._lastFullPosMs = 0;
        root._lastPosCheckpointKey = "";
        if (root.preferencesWritable && !root._sessionSaveFailed) {
            sessionState.setText(JSON.stringify(empty));
            sessionPosState.setText("{}");
        }
    }

    Timer {
        id: sessionSaveTimer
        interval: 800
        onTriggered: root.saveSession()
    }

    Timer {
        id: sessionPositionTimer
        interval: 5000
        onTriggered: root.savePositionCheckpoint()
    }

    Connections {
        target: MusicPlayer
        function onQueueSerialChanged() {
            if (root.sessionPrivate) {
                root._queueTouchedInPrivate = true;
                root._privateQueueSerial = MusicPlayer.queueSerial;
            } else if (root._queueTouchedInPrivate && MusicPlayer.queueSerial !== root._privateQueueSerial) {
                root._queueTouchedInPrivate = false;
                root._privateQueueSerial = -1;
                root._queueDirty = true;
                root.scheduleSessionSave();
            }
        }
        function onWindowHeadChanged() { root._onQueueMutated(); }
        function onWindowTailChanged() { root._onQueueMutated(); }
        function onCurrentIndexChanged() { root.scheduleSessionSave(); }
        function onStateChanged() {
            if (root._sleepPausePending
                    && (MusicPlayer.state === "loading" || MusicPlayer.state === "idle" || MusicPlayer.state === "error")) {
                root._sleepPausePending = false;
                root._sleepPauseSerial = -1;
            }
            if (MusicPlayer.state === "paused" || MusicPlayer.state === "idle")
                root.savePositionCheckpoint();
            else
                root.scheduleSessionSave();
        }
        function onPositionMsChanged() {
            if (!root.canPersistSession || !root._sessionRestoreDone || root._suppressSessionSave)
                return;
            if (!sessionPositionTimer.running && !sessionSaveTimer.running)
                sessionPositionTimer.start();
        }
    }

    Connections {
        target: MusicPlayer.queue
        function onCountChanged() { root._onQueueMutated(); }
        function onRowsInserted() { root._onQueueMutated(); }
        function onRowsRemoved() { root._onQueueMutated(); }
        function onRowsMoved() { root._onQueueMutated(); }
        function onDataChanged() { root._onQueueMutated(); }
        function onModelReset() { root._onQueueMutated(); }
    }

    FileView {
        id: sessionState
        path: root.sessionPath
        printErrors: false
        atomicWrites: true
        blockWrites: true
        onLoaded: {
            const rawText = sessionState.text();
            const parsed = SessionHelpers.parseSessionText(rawText, SessionHelpers.MAX_LOGICAL_QUEUE_ROWS);
            root._pendingSession = parsed;
            root._lastQueueKey = parsed ? (parsed.queueKey || SessionHelpers.computeQueueKey(parsed.rows)) : "";
            root._lastFullIndex = parsed ? parsed.index : -1;
            root._lastFullPosMs = parsed ? parsed.positionMs : 0;
            root._sessionLoaded = true;
            root._tryRestoreSession();
        }
        onLoadFailed: error => {
            root._pendingSession = null;
            root._sessionLoaded = true;
            if (error !== FileViewError.FileNotFound)
                root._sessionSaveFailed = true;
            root._tryRestoreSession();
        }
        onSaveFailed: {
            root._lastQueueKey = "";
            root._queueDirty = true;
            root._sessionSaveFailed = true;
        }
    }

    FileView {
        id: sessionPosState
        path: root.sessionPosPath
        printErrors: false
        atomicWrites: true
        blockWrites: true
        onLoaded: {
            root._pendingSessionPos = SessionHelpers.parsePositionCheckpointText(sessionPosState.text());
            root._sessionPosLoaded = true;
            root._tryRestoreSession();
        }
        onLoadFailed: {
            root._pendingSessionPos = null;
            root._sessionPosLoaded = true;
            root._tryRestoreSession();
        }
        onSaveFailed: {
            root._lastPosCheckpointKey = "";
        }
    }

    function flush(): void {
        saveTimer.stop();
        if (preferencesWritable) state.writeAdapter();
        saveSession(false, true);
    }

    function shutdown(): void {
        release();
        backend.shutdown();
    }
    // Everything but the backend, which may have a new owner.
    function release(): void {
        ++revision;
        sleepTimer.stop();
        sessionSaveTimer.stop();
        sessionPositionTimer.stop();
        MusicStats.shutdown();
        MusicDownloads.shutdown();
        if (saveTimer.running) flush();
        else saveSession(false, true);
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
            property string dockStyle: "cover"
            property string npStyle: "classic"
            property string artColorScheme: "scheme-fidelity"
            property bool artColorsNowPlayingOnly: false
            property bool railCollapsed: false
            property real volume: 0.8
            property bool muted: false
            property bool autoplay: true
            property bool normalize: true
            property bool mixer: false
            property bool mixAlways: true
            property bool mixOrder: true
            property string mixTaste: "club"
            property bool mixCurvesBehind: false
            property bool mixKickMarks: true
            property bool mixLyricsPage: true
            property real episodeSpeed: 1
            property string miniCorner: "bottomRight"
            property bool closeToTray: false
            property var recentSearches: []
            property string lyricsProvider: "auto"
            property string lyricsTranslation: ""
            property string sourceStartup: "last"
            property string lastSource: "online"
        }
        onLoaded: {
            root.preferencesWritable = prefs.version === 1;
            root.preferencesReady = true;
            if (!root.preferencesWritable) return;
            if (!root.homeStyles.includes(prefs.homeStyle))
                prefs.homeStyle = "rail";
            if (!root.dockStyles.includes(prefs.dockStyle))
                prefs.dockStyle = "cover";
            if (!root.npStyles.includes(prefs.npStyle))
                prefs.npStyle = "classic";
            if (!root.artColorSchemes.includes(prefs.artColorScheme))
                prefs.artColorScheme = "scheme-fidelity";
            prefs.volume = Math.max(0, Math.min(1, prefs.volume));
            if (!["topLeft", "topRight", "bottomLeft", "bottomRight"].includes(prefs.miniCorner)) prefs.miniCorner = "bottomRight";
            prefs.episodeSpeed = Math.max(0.5, Math.min(3, prefs.episodeSpeed || 1));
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
