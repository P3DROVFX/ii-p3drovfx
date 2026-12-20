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
    readonly property int maxQueueSize: 2000

    property int uidSerial: 0
    property int trackSerial: 0
    property int lastRecordedSerial: -1
    signal seekRequested()

    signal playbackFailed(string title, string message)

    // Why playback failed, in words: the backend sends a code (and sometimes mpv's own
    // detail); the raw code is only a last resort.
    readonly property string errorReason: root.describeError(root.error)
    function describeError(err): string {
        if (!err) return "";
        const code = String(err.kind || "");
        const detail = err.message && err.message !== code ? String(err.message) : "";
        switch (code) {
        case "network":
        case "network_error":
        case "server_offline":
            return Translation.tr("No connection. Check your network and try again");
        case "timeout":
            return Translation.tr("The server took too long to answer");
        case "unavailable":
            return Translation.tr("This song has no playable stream (removed, region or age locked)");
        case "stream_failed":
            return detail ? Translation.tr("The audio could not be read: %1").arg(detail)
                : Translation.tr("The audio could not be read");
        case "player_stopped":
            return Translation.tr("The audio player stopped unexpectedly");
        case "file_not_found":
        case "not_found":
            return Translation.tr("The file is no longer there");
        case "auth_failed":
        case "invalid_credentials":
            return Translation.tr("The server refused the sign-in. Reconnect it in Sources");
        case "server_error":
            return Translation.tr("The server returned an error");
        case "sources_unavailable":
            return Translation.tr("Local and server sources are not running");
        case "":
        case "playback_failed":
            return detail;
        default:
            return detail || code.replace(/_/g, " ");
        }
    }

    function normalizeTrack(item, sourceName, sourcePage, sourceId) {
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
            durationMs: Number(item.durationMs || Number(item.durationSeconds || item.duration || 0) * 1000) || 0,
            liked: item.liked === true || item.liked === "yes" ? "yes" : item.liked === false || item.liked === "no" ? "no" : "unknown",
            isUpload: Boolean(item.isUpload || item.type === "upload"),
            isEpisode: Boolean(item.isEpisode || item.type === "episode"),
            source: sourceName || item.source || "",
            sourcePage: sourcePage !== undefined ? (sourcePage || "") : (item.sourcePage || ""),
            sourceId: sourceId !== undefined ? (sourceId || "") : (item.sourceId || ""),
            format: String(item.format || ""),
            folder: String(item.folder || ""),
            filename: String(item.filename || ""),
            genre: String(item.genre || ""),
            bitDepth: Number(item.bitDepth || 0),
            sampleRate: Number(item.sampleRate || 0),
            bitrate: Number(item.bitrate || 0),
            transcoded: Boolean(item.transcoded),
            transcodedBitrate: Number(item.transcodedBitrate || 0),
            sourceKind: String(item.sourceKind || MusicSources.sourceKindOf(item.videoId))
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
            source: row.source,
            sourcePage: row.sourcePage || "",
            sourceId: row.sourceId || "",
            format: row.format || "",
            folder: row.folder || "",
            filename: row.filename || "",
            genre: row.genre || "",
            bitDepth: Number(row.bitDepth || 0),
            sampleRate: Number(row.sampleRate || 0),
            bitrate: Number(row.bitrate || 0),
            transcoded: Boolean(row.transcoded),
            transcodedBitrate: Number(row.transcodedBitrate || 0),
            sourceKind: row.sourceKind || MusicSources.sourceKindOf(row.videoId)
        };
        root.positionMs = 0;
        root.durationMs = row.durationMs;
    }

    function playCollection(items, startIndex, sourceName, sourcePage, sourceId): void {
        if (!items || !items.length) return;
        const idx = Math.max(0, Math.min(items.length - 1, startIndex || 0));
        if (!items[idx]?.videoId) return;
        const playable = [];
        let selectedIdx = 0;
        for (let i = 0; i < items.length; i++) {
            const norm = normalizeTrack(items[i], sourceName, sourcePage || "", sourceId || "");
            if (!norm || !norm.videoId) continue;
            if (i === idx) selectedIdx = playable.length;
            playable.push(norm);
        }
        if (playable.length === 0) return;
        // Kotlin TrackQueue rejects replace() with more than maxQueueSize (2000) items.
        // Pick a contiguous window of at most maxQueueSize items that includes selectedIdx.
        let winStart = 0;
        let winEnd = playable.length;
        if (playable.length > root.maxQueueSize) {
            const half = Math.floor(root.maxQueueSize / 2);
            winStart = Math.max(0, selectedIdx - half);
            winEnd = winStart + root.maxQueueSize;
            if (winEnd > playable.length) {
                winEnd = playable.length;
                winStart = Math.max(0, winEnd - root.maxQueueSize);
            }
        }
        const clampedIdx = selectedIdx - winStart;
        queueModel.clear();
        const ids = [];
        for (let i = winStart; i < winEnd; i++) {
            queueModel.append(playable[i]);
            ids.push(playable[i].videoId);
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

    function playShuffled(items, sourceName, sourcePage, sourceId): void {
        if (!items || !items.length) return;
        const playable = Array.from(items).filter(t => !!t?.videoId);
        if (!playable.length) return;
        for (let i = playable.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            const tmp = playable[i];
            playable[i] = playable[j];
            playable[j] = tmp;
        }
        playCollection(playable, 0, sourceName || "", sourcePage || "", sourceId || "");
    }

    // A lone song gets an up-next list from its radio, as the web player does.
    function fillUpNext(seedId: string): void {
        if (MusicSources.sourceKindOf(seedId) !== "online") return;
        MusicStore.backend.call({ op: "radio", videoId: seedId, limit: MusicStyle.radioLimit }, res => {
            if (!res.ok || queueModel.count !== 1 || root.current?.videoId !== seedId) return;
            const source = root.current.source;
            for (const t of res.data || []) {
                if (queueModel.count >= root.maxQueueSize) break;
                if (!t?.videoId || t.videoId === seedId) continue;
                queueModel.append(normalizeTrack(t, source, "", ""));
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

    readonly property int seekEndGuardMs: 1500

    function seek(ms: real): void {
        if (!root.hasTrack || root.durationMs <= 0) return;
        // Never onto the very end: an absolute seek there ends the file and the backend
        // advances the queue (a drag released at, or past, the right edge skipped the song).
        const clamped = Math.max(0, Math.min(root.durationMs - root.seekEndGuardMs, ms));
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
        const norm = normalizeTrack(item, item?.source || "", item?.sourcePage || "", item?.sourceId || "");
        if (!norm?.videoId) return;
        if (queueModel.count === 0) {
            playCollection([item], 0, "");
            return;
        }
        if (queueModel.count >= root.maxQueueSize) {
            MusicStore.toast(Translation.tr("Queue is full (%1 songs max)").arg(root.maxQueueSize), "queue_music", "error", "", null);
            return;
        }
        const at = next ? root.currentIndex + 1 : queueModel.count;
        queueModel.insert(at, norm);
        MusicStore.backend.queueInsert(norm.videoId, next, null);
        MusicStore.toast(next ? Translation.tr("Playing next") : Translation.tr("Added to queue"), "queue_music", "info", "", null);
    }

    // Update active source catalog history and playCount in memory without reloading.
    function recordSourcePlayback(videoId: string): void {
        if (!videoId) return;
        if (root.trackSerial === root.lastRecordedSerial) return;
        const kind = MusicSources.sourceKindOf(videoId);
        if (kind === "online" || kind !== MusicSources.current) return;
        root.lastRecordedSerial = root.trackSerial;

        const existing = MusicSources.tracksById?.[videoId];
        if (!existing) return;
        const updated = Object.assign({}, existing, { playCount: Number(existing.playCount || 0) + 1 });

        const nextMap = Object.assign({}, MusicSources.tracksById);
        nextMap[videoId] = updated;
        MusicSources.tracksById = nextMap;

        const tracks = Array.isArray(MusicSources.tracks) ? MusicSources.tracks : [];
        MusicSources.tracks = tracks.map(t => (t && t.videoId === videoId) ? updated : t);

        const hist = Array.isArray(MusicSources.history) ? MusicSources.history : [];
        const filtered = hist.filter(t => t && t.videoId !== videoId);
        MusicSources.history = [updated].concat(filtered).slice(0, 500);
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
                root.recordSourcePlayback(root.current?.videoId || "");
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
                    queueModel.append(root.normalizeTrack(res.data, root.current?.source, "", ""));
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
