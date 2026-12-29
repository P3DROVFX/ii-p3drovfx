pragma Singleton
import QtQuick
import Quickshell
import qs.services
import qs.music

// Pilha de navegação com voltar/avançar e restauração de estado de vista (§6.4).
Singleton {
    id: root

    readonly property int maxHistory: 50

    property var current: ({ page: "home", args: ({}), view: ({}) })
    property var backStack: []
    property var forwardStack: []
    property var captureViewFn: null
    property var captureSearchFn: null
    property var sourceStates: ({})
    property int resolveSeq: 0

    readonly property string currentPage: root.current?.page ?? "home"
    readonly property var currentArgs: root.current?.args ?? ({})
    readonly property bool canGoBack: root.backStack.length > 0
    readonly property bool canGoForward: root.forwardStack.length > 0
    readonly property string playingSourceId: {
        const vid = String(MusicPlayer.current?.videoId || "").trim();
        return vid ? MusicSources.sourceKindOf(vid) : "";
    }
    readonly property string playingSourceLabel: root.sourceLabelFor(root.playingSourceId)
    readonly property bool playingFromOtherSource: root.playingSourceId.length > 0 && root.playingSourceId !== MusicSources.current
    readonly property bool playingSourceAvailable: root.playingSourceId.length > 0 && MusicSources.isValidSourceId(root.playingSourceId)

    signal navigated(var entry, bool restored)
    signal restoreSearchRequested(string text)

    function sourceLabelFor(sourceId: string): string {
        const id = String(sourceId || "").trim();
        if (!id) return "";
        if (id === "online") return Translation.tr("Online");
        if (id === "local") return Translation.tr("Local");
        const srv = MusicSources.serverById(id);
        if (srv?.name) return String(srv.name);
        return Translation.tr("Server");
    }

    function idBelongsToSource(rawId, sourceKind): bool {
        const id = String(rawId || "").trim();
        const kind = String(sourceKind || "").trim();
        if (!id || !kind) return false;
        if (id.startsWith("local:") || id.startsWith("pl:") || id.startsWith("m3u:"))
            return kind === "local";
        if (id.startsWith("jf-")) {
            const idx = id.indexOf(":");
            const prefix = idx > 0 ? id.slice(0, idx) : id;
            return prefix === kind;
        }
        return kind !== "local";
    }

    function sourceTargetOf(item): var {
        if (!item) return null;
        const vid = String(item.videoId || item.id || "").trim();
        if (!vid) return null;
        const kind = MusicSources.sourceKindOf(vid);
        const page = String(item.sourcePage || "").trim();
        const rawId = String(item.sourceId || "").trim();
        const label = String(item.source || "").trim();
        if (["album", "playlist", "artist", "folder"].includes(page)
            && rawId && root.idBelongsToSource(rawId, kind)) {
            return { page: page, id: rawId, title: label };
        }
        const album = root.albumOf(item);
        if (album.id && root.idBelongsToSource(album.id, kind))
            return { page: "album", id: album.id, title: album.name || label };
        const artists = root.artistsOf(item);
        for (let i = 0; i < artists.length; i++) {
            if (artists[i].id && root.idBelongsToSource(artists[i].id, kind))
                return { page: "artist", id: artists[i].id, title: artists[i].name || label };
        }
        return null;
    }

    function openPlayingSource(optItem): bool {
        const cur = optItem || MusicPlayer.current;
        const vid = String(cur?.videoId || cur?.id || "").trim();
        if (!vid) return false;
        const targetKind = MusicSources.sourceKindOf(vid);
        if (!targetKind) return false;

        const target = root.sourceTargetOf(cur);
        const label = root.sourceLabelFor(targetKind);

        if (targetKind !== MusicSources.current) {
            const previous = MusicSources.current;
            if (!MusicSources.isValidSourceId(targetKind)) {
                MusicSources.select(targetKind, true);
                return false;
            }
            MusicSources.select(targetKind, true);
            if (target) {
                root.go(target.page, { id: target.id, title: target.title });
                MusicStore.toast(
                    Translation.tr("Opened in %1.").arg(label),
                    targetKind === "local" ? "hard_drive" : targetKind === "online" ? "language" : "dns",
                    "info",
                    Translation.tr("Undo"),
                    () => MusicSources.select(previous, true)
                );
            } else {
                MusicStore.toast(
                    Translation.tr("Now in %1. The current song keeps playing.").arg(label),
                    targetKind === "local" ? "hard_drive" : targetKind === "online" ? "language" : "dns",
                    "info",
                    Translation.tr("Undo"),
                    () => MusicSources.select(previous, true)
                );
            }
            return true;
        }

        if (MusicStore.nowPlayingOpen)
            MusicStore.nowPlayingOpen = false;
        if (target) {
            root.go(target.page, { id: target.id, title: target.title });
            return true;
        }
        return false;
    }

    function captureCurrentView(): var {
        if (typeof root.captureViewFn === "function") {
            const v = root.captureViewFn();
            if (v) return v;
        }
        return root.current?.view ?? ({});
    }

    function handoffState(): var {
        return { current: root.current, back: root.backStack.slice(-10), forward: root.forwardStack.slice(-10) };
    }
    function adoptState(data): void {
        if (!data?.current?.page) return;
        root.backStack = data.back || [];
        root.forwardStack = data.forward || [];
        root.current = data.current;
    }
    // Before the window goes away: the page comes back where it was.
    function keepView(): void {
        const view = root.cloneValue(root.captureCurrentView(), {});
        if (root.current) root.current = Object.assign({}, root.current, { view: view });
    }

    function captureCurrentSearch(): string {
        if (typeof root.captureSearchFn === "function")
            return String(root.captureSearchFn() ?? "");
        return "";
    }

    function cloneValue(value, fallback): var {
        try {
            return JSON.parse(JSON.stringify(value ?? fallback));
        } catch (e) {
            return fallback;
        }
    }

    function cloneEntry(entry): var {
        const page = String(entry?.page || "home");
        return {
            page: page,
            args: root.cloneValue(entry?.args, ({})),
            view: root.cloneValue(entry?.view, ({}))
        };
    }

    function saveSourceState(sourceId: string): void {
        const id = String(sourceId || "").trim();
        if (!id || id === "server") return;
        const savedCurrent = root.cloneEntry({
            page: root.current?.page ?? "home",
            args: root.current?.args ?? ({}),
            view: root.captureCurrentView()
        });
        const nextStates = Object.assign({}, root.sourceStates);
        nextStates[id] = {
            current: savedCurrent,
            backStack: (root.backStack || []).map(e => root.cloneEntry(e)),
            forwardStack: (root.forwardStack || []).map(e => root.cloneEntry(e)),
            searchText: root.captureCurrentSearch()
        };
        root.sourceStates = nextStates;
    }

    function restoreSourceState(sourceId: string): bool {
        root.resolveSeq++;
        const id = String(sourceId || "").trim();
        const saved = id && id !== "server" ? root.sourceStates[id] : null;
        if (saved && saved.current && saved.current.page) {
            const restoredCurrent = root.cloneEntry(saved.current);
            root.backStack = (saved.backStack || []).map(e => root.cloneEntry(e));
            root.forwardStack = (saved.forwardStack || []).map(e => root.cloneEntry(e));
            root.current = restoredCurrent;
            root.restoreSearchRequested(String(saved.searchText || ""));
            root.navigated(root.current, true);
            return true;
        }
        root.backStack = [];
        root.forwardStack = [];
        root.current = { page: "home", args: ({}), view: ({}) };
        root.restoreSearchRequested("");
        root.navigated(root.current, false);
        return false;
    }

    function clearSourceState(sourceId: string): void {
        const id = String(sourceId || "").trim();
        if (!id || !root.sourceStates[id]) return;
        const nextStates = Object.assign({}, root.sourceStates);
        delete nextStates[id];
        root.sourceStates = nextStates;
    }

    function sameRoute(a, page, args): bool {
        if (!a || a.page !== page) return false;
        const left = JSON.stringify(a.args ?? {});
        const right = JSON.stringify(args ?? {});
        return left === right;
    }

    function go(page: string, args): void {
        if (page === "folder") {
            const id = String(args?.id || "");
            root.go("library", { tab: "folders", folder: id.slice(id.indexOf(":folder:") + 8) });
            return;
        }
        root.resolveSeq++;
        const nextArgs = args ?? ({});
        if (sameRoute(root.current, page, nextArgs)) return;

        const savedCurrent = {
            page: root.current.page,
            args: root.current.args,
            view: captureCurrentView()
        };
        const nextBack = root.backStack.slice();
        nextBack.push(savedCurrent);
        if (nextBack.length > root.maxHistory)
            nextBack.shift();

        root.backStack = nextBack;
        root.forwardStack = [];
        root.current = { page: page, args: nextArgs, view: ({}) };
        root.navigated(root.current, false);
    }

    function back(): void {
        if (!root.canGoBack) return;
        root.resolveSeq++;

        const savedCurrent = {
            page: root.current.page,
            args: root.current.args,
            view: captureCurrentView()
        };
        const nextForward = root.forwardStack.slice();
        nextForward.push(savedCurrent);
        if (nextForward.length > root.maxHistory)
            nextForward.shift();

        const nextBack = root.backStack.slice();
        const target = nextBack.pop();

        root.backStack = nextBack;
        root.forwardStack = nextForward;
        root.current = target;
        root.navigated(root.current, true);
    }

    function forward(): void {
        if (!root.canGoForward) return;
        root.resolveSeq++;

        const savedCurrent = {
            page: root.current.page,
            args: root.current.args,
            view: captureCurrentView()
        };
        const nextBack = root.backStack.slice();
        nextBack.push(savedCurrent);
        if (nextBack.length > root.maxHistory)
            nextBack.shift();

        const nextForward = root.forwardStack.slice();
        const target = nextForward.pop();

        root.backStack = nextBack;
        root.forwardStack = nextForward;
        root.current = target;
        root.navigated(root.current, true);
    }

    function reset(page: string, args): void {
        root.resolveSeq++;
        root.backStack = [];
        root.forwardStack = [];
        root.current = { page: page || "home", args: args ?? ({}), view: ({}) };
        root.navigated(root.current, false);
    }

    function normalizeName(value): string {
        return String(value ?? "").trim().toLowerCase().replace(/\s+/g, " ");
    }

    function exactMatchId(page: string, cleanName: string, data): string {
        if (!data) return "";
        const target = root.normalizeName(cleanName);
        if (!target) return "";
        const items = Array.isArray(data) ? data.slice()
            : (data.items || data.results || []).slice();
        if (!Array.isArray(data) && data.best)
            items.unshift(data.best);

        const seen = ({});
        const matches = [];
        for (let i = 0; i < items.length; i++) {
            const it = items[i];
            if (!it) continue;
            if (it.type && it.type !== page) continue;
            const rawId = page === "playlist" ? (it.playlistId || it.browseId || it.id) : (it.browseId || it.id);
            const id = String(rawId ?? "").trim();
            if (!id || seen[id]) continue;
            const title = String(it.title ?? it.name ?? "").trim();
            if (root.normalizeName(title) === target) {
                seen[id] = true;
                matches.push(id);
            }
        }
        return matches.length === 1 ? matches[0] : "";
    }

    function openEntity(page: string, name, id): void {
        const cleanName = typeof name === "string" ? name.trim() : "";
        const cleanId = typeof id === "string" ? id.trim() : "";
        if (!cleanId && !cleanName) return;
        if (MusicStore.nowPlayingOpen)
            MusicStore.nowPlayingOpen = false;
        if (cleanId) {
            root.go(page, { id: cleanId, title: cleanName });
            return;
        }
        const filter = page === "artist" ? "artists"
            : page === "album" ? "albums"
            : page === "playlist" ? "playlists" : "";
        const fallbackArgs = filter ? { q: cleanName, filter: filter } : { q: cleanName };
        if (!filter
            || !MusicSources.online
            || !MusicStore.backend
            || typeof MusicStore.backend.call !== "function") {
            root.go("search", fallbackArgs);
            return;
        }

        const seq = ++root.resolveSeq;
        MusicStore.backend.call({ op: "search", query: cleanName, filter: filter }, result => {
            if (seq !== root.resolveSeq) return;
            const resolvedId = result?.ok ? root.exactMatchId(page, cleanName, result.data) : "";
            if (resolvedId)
                root.go(page, { id: resolvedId, title: cleanName });
            else
                root.go("search", fallbackArgs);
        });
    }

    function openArtist(name, id): void {
        root.openEntity("artist", name, id);
    }

    function openAlbum(name, id): void {
        root.openEntity("album", name, id);
    }

    function openPlaylist(name, id): void {
        root.openEntity("playlist", name, id);
    }

    function artistsOf(item): var {
        if (!item) return [];
        const rawIds = Array.isArray(item.artistIds) ? item.artistIds
            : (typeof item.artistIds === "string" && item.artistIds.length > 0 ? item.artistIds.split("\n") : []);
        const rawNames = Array.isArray(item.artists) ? item.artists
            : (typeof item.artistNames === "string" && item.artistNames.length > 0 ? item.artistNames.split("\n") : []);
        const out = [];
        if (rawNames.length > 0) {
            for (let i = 0; i < rawNames.length; i++) {
                const entry = rawNames[i];
                const n = (typeof entry === "string" ? entry : (entry?.name ?? "")).trim();
                const id = String((typeof entry === "object" && entry?.id ? entry.id : rawIds[i]) || "").trim();
                if (n) out.push({ name: n, id: id });
            }
        }
        if (out.length === 0) {
            const fallback = String(item.artistsText || item.artist || "").trim();
            if (fallback) {
                const parts = fallback.split(/\s*,\s*/).map(s => s.trim()).filter(s => s.length > 0);
                for (let i = 0; i < parts.length; i++)
                    out.push({ name: parts[i], id: String(rawIds[i] || "").trim() });
            }
        }
        return out;
    }

    function albumOf(item): var {
        if (!item) return { name: "", id: "" };
        const name = String(typeof item.album === "string" ? item.album : (item.album?.name ?? item.albumName ?? "")).trim();
        const id = String(item.albumId ?? item.album?.id ?? (item.type === "album" ? item.browseId : "") ?? "").trim();
        return { name: name, id: id };
    }
}
