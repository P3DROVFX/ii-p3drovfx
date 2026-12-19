pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.music
import qs.services

// Estado de reprodução, fila, volume e comunicação com o backend (§6.6).
Singleton {
    id: root

    property var current: null
    property string state: "idle" // "idle" | "loading" | "playing" | "paused" | "error"
    property real positionMs: 0
    property real durationMs: 0
    property bool autoplay: false
    property int currentIndex: -1
    property string videoState: "off" // "off" | "loading" | "playing" | "failed"
    property int lineIndex: -1         // synced lyric line reported by `status`
    property var error: null
    property bool windowVisible: true

    readonly property real volume: MusicStore.volume
    readonly property bool muted: MusicStore.muted
    readonly property bool hasTrack: root.current !== null
    readonly property bool isPlaying: root.state === "playing"
    readonly property bool isLoading: root.state === "loading"
    readonly property bool canNext: root.currentIndex >= 0 && root.currentIndex + 1 < queueModel.count
    readonly property bool canPrevious: root.currentIndex > 0 || root.positionMs > 3000

    readonly property ListModel queue: ListModel { id: queueModel }

    property int uidSerial: 0
    property int trackSerial: 0
    signal seekRequested()

    signal playbackFailed(string title, string message)

    function normalizeTrack(item, sourceName) {
        if (!item) return null;
        // Items that went through a model or a property arrive as sequence wrappers
        // (Array.isArray rejects them) or ListModel sub-models: copy anything list-like.
        const listOf = v => {
            if (!v) return [];
            if (typeof v === "string") return [v];
            if (typeof v.length === "number") return Array.from(v);
            if (typeof v.count === "number" && typeof v.get === "function") {
                const out = [];
                for (let i = 0; i < v.count; i++) {
                    const e = v.get(i);
                    out.push(e?.name ?? e?.modelData ?? e?.text ?? e ?? "");
                }
                return out;
            }
            return [];
        };
        const artistsList = listOf(item.artists);
        let artistsText = item.artistsText || item.artist || item.author || "";
        if (!artistsText && artistsList.length > 0) {
            artistsText = artistsList.map(a => typeof a === "string" ? a : (a?.name ?? "")).filter(s => s.length > 0).join(", ");
        }
        return {
            uid: String(++root.uidSerial) + ":" + (item.videoId || ""),
            videoId: item.videoId || "",
            title: item.title || "",
            artistsText: artistsText,
            // ListModel turns arrays into sub-models: names and ids travel as joined strings.
            artistNames: artistsList.map(a => typeof a === "string" ? a : a?.name ?? "").join("\n"),
            artistIds: (item.artistIds ? listOf(item.artistIds) : artistsList.map(a => a?.id ?? "")).map(x => x || "").join("\n"),
            albumName: typeof item.album === "string" ? item.album : item.album?.name ?? "",
            albumId: item.albumId ?? item.album?.id ?? "",
            coverUrl: item.coverUrl || item.thumbnail || "",
            durationMs: Number(item.durationMs || Number(item.duration || 0) * 1000) || 0,
            liked: item.liked === true || item.liked === "yes" ? "yes" : item.liked === false || item.liked === "no" ? "no" : "unknown",
            isUpload: Boolean(item.isUpload || item.type === "upload"),
            isEpisode: Boolean(item.isEpisode || item.type === "episode"),
            source: sourceName || item.source || ""
        };
    }

    function applyCurrentFromQueue(index: int): void {
        root.lineIndex = -1;
        if (index < 0 || index >= queueModel.count) {
            root.currentIndex = -1;
            root.current = null;
            root.positionMs = 0;
            root.durationMs = 0;
            return;
        }
        root.currentIndex = index;
        root.trackSerial++;
        const row = queueModel.get(index);
        root.current = {
            videoId: row.videoId,
            title: row.title,
            artistsText: row.artistsText,
            artists: row.artistNames ? row.artistNames.split("\n") : [],
            artistIds: row.artistIds ? row.artistIds.split("\n") : [],
            album: row.albumName,
            albumId: row.albumId,
            coverUrl: row.coverUrl,
            durationMs: row.durationMs,
            liked: row.liked,
            isUpload: row.isUpload,
            isEpisode: row.isEpisode,
            source: row.source
        };
        root.positionMs = 0;
        root.durationMs = row.durationMs;
    }

    function playCollection(items, startIndex, sourceName): void {
        if (!items || !items.length) return;
        const idx = Math.max(0, Math.min(items.length - 1, startIndex || 0));
        if (!items[idx]?.videoId) return;
        queueModel.clear();
        const ids = [];
        let clampedIdx = 0;
        for (let i = 0; i < items.length; i++) {
            const norm = normalizeTrack(items[i], sourceName);
            if (!norm || !norm.videoId) continue;
            if (i === idx) clampedIdx = ids.length;
            queueModel.append(norm);
            ids.push(norm.videoId);
        }
        if (queueModel.count === 0) return;
        MusicStore.backend.setVolume(root.muted ? 0 : root.volume * 100, null);
        applyCurrentFromQueue(clampedIdx);
        root.error = null;
        root.state = "loading";
        MusicStore.backend.play(ids, clampedIdx, res => {
            if (!res.ok) {
                root.state = "error";
                root.error = { kind: res.error, message: res.error };
                root.playbackFailed(root.current?.title ?? "", res.error);
            }
        });
        if (queueModel.count === 1 && !queueModel.get(0).isEpisode) fillUpNext(ids[0]);
    }

    // A lone song gets an up-next list from its radio, as the web player does.
    function fillUpNext(seedId: string): void {
        MusicStore.backend.call({ op: "radio", videoId: seedId, limit: MusicStyle.radioLimit }, res => {
            if (!res.ok || queueModel.count !== 1 || root.current?.videoId !== seedId) return;
            const source = root.current.source;
            for (const t of res.data || []) {
                if (!t?.videoId || t.videoId === seedId) continue;
                queueModel.append(normalizeTrack(t, source));
                MusicStore.backend.queueInsert(t.videoId, false, null);
            }
        });
    }

    function selectTrack(index: int): void {
        if (index < 0 || index >= queueModel.count) return;
        applyCurrentFromQueue(index);
        state = "loading";
        MusicStore.backend.queueSelect(index, result => {
            if (!result.ok) root.state = "error";
        });
    }

    function togglePlay(): void {
        if (!root.hasTrack) return;
        if (root.state === "playing") pause();
        else if (root.state === "paused") resume();
        else if ((root.state === "idle" || root.state === "error") && root.currentIndex >= 0) {
            selectTrack(root.currentIndex);
        }
    }

    function pause(): void {
        if (!root.hasTrack) return;
        root.state = "paused";
        MusicStore.backend.pause(null);
    }

    function resume(): void {
        if (!root.hasTrack) return;
        root.state = "playing";
        MusicStore.backend.resume(null);
    }

    function stop(): void {
        root.state = "idle";
        root.positionMs = 0;
        root.videoState = "off";
        root.error = null;
        MusicStore.backend.stop(null);
    }

    function clear(): void {
        stop();
        queueModel.clear();
        root.currentIndex = -1;
        root.current = null;
        root.durationMs = 0;
    }

    function seek(ms: real): void {
        if (!root.hasTrack || root.durationMs <= 0) return;
        const clamped = Math.max(0, Math.min(root.durationMs, ms));
        root.positionMs = clamped;
        MusicStore.backend.seek(clamped / 1000.0, null);
        root.seekRequested();
    }

    function next(): void {
        if (!root.canNext) return;
        applyCurrentFromQueue(root.currentIndex + 1);
        root.state = "loading";
        MusicStore.backend.next(res => {
            if (!res.ok) root.state = "error";
        });
    }

    function previous(): void {
        if (!root.hasTrack) return;
        if (root.positionMs > 3000 || root.currentIndex <= 0) {
            seek(0);
            return;
        }
        applyCurrentFromQueue(root.currentIndex - 1);
        root.state = "loading";
        MusicStore.backend.previous(res => {
            if (!res.ok) root.state = "error";
        });
    }

    function setVolume(v: real): void {
        const clamped = Math.max(0, Math.min(1, v));
        MusicStore.volume = clamped;
        if (clamped > 0 && MusicStore.muted) MusicStore.muted = false;
        MusicStore.backend.setVolume(MusicStore.muted ? 0 : clamped * 100, null);
    }

    function adjustVolume(delta: real): void {
        setVolume(MusicStore.volume + delta);
    }

    function toggleMute(): void {
        MusicStore.muted = !MusicStore.muted;
        MusicStore.backend.setVolume(MusicStore.muted ? 0 : MusicStore.volume * 100, null);
    }

    function setVideo(enabled: bool): void {
        if (!hasTrack) return;
        videoState = enabled ? "loading" : "off";
        MusicStore.backend.openVideo(enabled, res => {
            if (!res.ok && enabled) {
                videoState = "off";
                MusicStore.toast(Translation.tr("Video unavailable. Continuing with audio"), "videocam_off", "info", "", null);
            }
        });
    }

    function setAutoplay(enabled: bool): void {
        root.autoplay = enabled;
        MusicStore.backend.setAutoplay(enabled, null);
    }

    function queueRemove(index: int): void {
        if (index < 0 || index >= queueModel.count) return;
        const removingCurrent = index === root.currentIndex;
        queueModel.remove(index);
        MusicStore.backend.queueRemove(index, null);
        if (queueModel.count === 0) {
            clear();
            return;
        }
        if (removingCurrent) {
            if (index < queueModel.count) {
                applyCurrentFromQueue(index);
                root.state = "loading";
            } else {
                root.currentIndex = queueModel.count - 1;
                stop();
            }
        } else if (index < root.currentIndex) {
            root.currentIndex -= 1;
        }
    }

    // Tocar a seguir (next) ou Adicionar à fila. Without a queue it simply plays.
    function enqueue(item, next: bool): void {
        const norm = normalizeTrack(item, item?.source || "");
        if (!norm?.videoId) return;
        if (queueModel.count === 0) {
            playCollection([item], 0, "");
            return;
        }
        const at = next ? root.currentIndex + 1 : queueModel.count;
        queueModel.insert(at, norm);
        MusicStore.backend.queueInsert(norm.videoId, next, null);
        MusicStore.toast(next ? Translation.tr("Playing next") : Translation.tr("Added to queue"), "queue_music", "info", "", null);
    }

    function queueMove(fromIndex: int, toIndex: int): void {
        if (fromIndex < 0 || fromIndex >= queueModel.count) return;
        if (toIndex < 0 || toIndex >= queueModel.count || fromIndex === toIndex) return;
        queueModel.move(fromIndex, toIndex, 1);
        if (root.currentIndex === fromIndex)
            root.currentIndex = toIndex;
        else if (fromIndex < root.currentIndex && toIndex >= root.currentIndex)
            root.currentIndex -= 1;
        else if (fromIndex > root.currentIndex && toIndex <= root.currentIndex)
            root.currentIndex += 1;
        MusicStore.backend.queueMove(fromIndex, toIndex, null);
    }

    Connections {
        target: MusicStore.backend
        function onPlaybackEvent(msg) {
            const ev = msg?.event || "";
            if (ev === "loaded") {
                root.state = "playing";
                root.error = null;
                if (typeof msg.duration === "number" && msg.duration > 0)
                    root.durationMs = msg.duration * 1000;
            } else if (ev === "advanced") {
                if (typeof msg.index === "number" && msg.index >= 0 && msg.index < queueModel.count) {
                    root.applyCurrentFromQueue(msg.index);
                    root.state = "loading";
                }
            } else if (ev === "ended") {
                root.state = "idle";
                root.positionMs = root.durationMs;
            } else if (ev === "error") {
                root.state = "error";
                root.error = { kind: msg.error || "unknown", message: msg.message || msg.error || "" };
                root.playbackFailed(root.current?.title ?? "", root.error.message);
            } else if (ev === "video_loaded") {
                root.videoState = "playing";
            } else if (ev === "video_unavailable") {
                // Audio keeps playing; the selector goes back to Music (§9.18).
                root.videoState = "off";
                MusicStore.toast(Translation.tr("Video unavailable. Continuing with audio"), "videocam_off", "info", "", null);
            }
        }
    }

    // Keep MPRIS in sync when minimized, at a lower polling frequency.
    Timer {
        interval: root.windowVisible ? 500 : 2000
        repeat: true
        running: root.state === "playing" && (root.windowVisible || MusicMpris.live) && MusicStore.backend.fake.length === 0
        onTriggered: {
            MusicStore.backend.status(res => {
                if (!res.ok || !res.data || root.state !== "playing") return;
                if (res.data.videoId !== root.current?.videoId) {
                    // Autoplay may append a recommendation beyond the user-selected list.
                    if (res.data.index !== queueModel.count || !res.data.videoId) return;
                    queueModel.append(root.normalizeTrack(res.data, root.current?.source));
                    root.applyCurrentFromQueue(res.data.index);
                }
                if (typeof res.data.lineIndex === "number") root.lineIndex = res.data.lineIndex;
                if (typeof res.data.position === "number")
                    root.positionMs = res.data.position * 1000;
                if (typeof res.data.duration === "number" && res.data.duration > 0)
                    root.durationMs = res.data.duration * 1000;
                if (typeof res.data.paused === "boolean")
                    root.state = res.data.paused ? "paused" : "playing";
            });
        }
    }
}
