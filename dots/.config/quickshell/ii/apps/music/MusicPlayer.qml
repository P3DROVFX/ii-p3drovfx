pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.music
import qs.services
import "MusicSessionHelpers.js" as SessionHelpers
import "MusicQueueLogic.js" as QueueLogic
import "MusicMixLogic.js" as MixLogic

// Estado de reprodução, fila, volume e comunicação com o backend (§6.6).
Singleton {
    id: root

    property var current: null
    property string state: "idle" // "idle" | "loading" | "playing" | "paused" | "error"
    property real positionMs: 0
    property real durationMs: 0
    property bool autoplay: MusicStore.autoplay
    property bool _autoplayUserToggled: false
    property int _autoplayRequestSerial: 0
    property string repeatMode: "off" // "off" | "one" | "all"
    property bool shuffled: false
    property int currentIndex: -1
    property string videoState: "off" // "off" | "loading" | "playing" | "failed"
    property int lineIndex: -1         // synced lyric line reported by `status`
    property var error: null
    property bool windowVisible: true
    readonly property bool mixMode: MusicMix.playback.active

    readonly property real volume: MusicStore.volume
    readonly property bool muted: MusicStore.muted
    readonly property bool hasTrack: root.current !== null
    readonly property bool isPlaying: root.state === "playing"
    readonly property bool isLoading: root.state === "loading"
    readonly property bool canPlayNextRecommendation: {
        void root.queueVersion;
        if (root.repeatMode === "all") return false;
        if (queueModel.count === 0 || root.currentIndex !== queueModel.count - 1) return false;
        if (root.queueHasMore || root.windowTail.length > 0) return false;
        return root.loadedRecommendations().length > 0;
    }
    readonly property bool canNext: root.currentIndex >= 0
        && (root.currentIndex + 1 < queueModel.count
            || root.windowTail.length > 0
            || (root.repeatMode === "all" && queueModel.count > 0)
            || root.canPlayNextRecommendation)
    readonly property bool canPrevious: root.currentIndex > 0 || root.positionMs > 3000
        || root.windowHead.length > 0
        || (root.repeatMode === "all" && queueModel.count > 1)
    readonly property bool autoplayAvailable: {
        void root.queueVersion;
        if (queueModel.count === 0) return false;
        const last = queueModel.get(queueModel.count - 1);
        return Boolean(last && last.videoId && MusicSources.sourceKindOf(last.videoId) === "online");
    }

    readonly property ListModel queue: ListModel { id: queueModel }
    readonly property int maxQueueSize: 2000

    property int queueVersion: 0
    property int queueTotalCount: 0
    readonly property bool queueTruncated: root.queueTotalCount > queueModel.count
    property var windowHead: []
    property var windowTail: []
    readonly property bool hasWindowMore: root.windowHead.length > 0 || root.windowTail.length > 0
    property var originalQueueOrder: []
    property var recommendationUids: ({})

    property var queuePager: null
    property bool queueHasMore: false
    property bool queueLoadingMore: false
    property bool queueMoreError: false
    property int queueSerial: 0
    property var pendingQueueOps: []
    property bool queueOpInFlight: false
    property int queueOpIdSerial: 0
    property int activeQueueOpId: 0

    // Footer recommendations batch stored per queueSerial (not per track or panel).
    property int queueRecRequestSerial: 0
    property int queueRecQueueSerial: -1
    property bool queueRecLoading: false
    property bool queueRecLoaded: false
    property string queueRecError: ""
    property var queueRecRaw: []
    property bool queueRecExhaustedTried: false
    // Filters of the recommendations ({ id, label }). For YouTube they come with the song's radio
    // (MusicBackend op "related" with `queue`) and belong to `queueRecAnchor`, the song asked for;
    // for local and server songs they are worked out from what was played here.
    property var queueRecFilters: []
    property string queueRecFilter: ""
    property string queueRecAnchor: ""

    property int undoSerial: 0
    property var lastRemoval: null
    property bool pendingRestoreSelect: false
    property real pendingRestorePosMs: 0

    property int uidSerial: 0
    property int trackSerial: 0
    property int lastRecordedSerial: -1
    property int lastPlayCountSerial: -1
    property int _seekGuardSerial: 0
    property real _seekGuardTargetMs: -1
    property double _seekGuardUntilMs: 0
    signal seekRequested()

    function _clearSeekGuard(): void {
        root._seekGuardTargetMs = -1;
        root._seekGuardUntilMs = 0;
    }

    function _acceptStatusPosition(incomingPosMs: real): bool {
        if (root._seekGuardTargetMs < 0) return true;
        if (Date.now() >= root._seekGuardUntilMs) {
            root._clearSeekGuard();
            return true;
        }
        if (Math.abs(incomingPosMs - root._seekGuardTargetMs) <= 2500) {
            root._clearSeekGuard();
            return true;
        }
        return false;
    }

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
        case "mpv_missing":
            return Translation.tr("mpv is not installed. Install it to play music");
        case "rate_limited":
            return Translation.tr("Too many requests to the service. Wait a moment and try again");
        case "keyring":
        case "keyring_unavailable":
            return Translation.tr("The system keyring is locked or not running");
        case "backend":
            return Translation.tr("The playback engine could not be installed");
        case "unavailable":
            return Translation.tr("This song was removed or is not available in your country");
        case "age_restricted":
            return Translation.tr("This song is age-restricted. Sign in with your YouTube account to play it");
        case "age_unconfirmed":
            return Translation.tr("This song is age-restricted. Confirm your age on YouTube with this account, then try again");
        case "not_delivered":
            return Translation.tr("YouTube did not deliver this song now. Try again in a moment");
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
        case "server":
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

    function bumpQueueVersion(): void {
        root.queueVersion++;
    }

    function _syncMixQueueIfActive(): void {
        if (!MusicMix.playback.active || queueModel.count === 0 || root.currentIndex < 0) return;
        MusicMix.playback.syncQueue(root.queueRowsCopy(), root.currentIndex);
    }

    function syncQueueTotal(): void {
        root.queueTotalCount = root.windowHead.length + queueModel.count + root.windowTail.length;
    }

    function sendQueueWindow(serial: int, previousIndex: int, newIndex: int): void {
        if (MusicMix.playback.active) {
            root._syncMixQueueIfActive();
            return;
        }
        const ids = [];
        for (let i = 0; i < queueModel.count; i++) ids.push(queueModel.get(i).videoId);
        root.enqueueBackendOp(done => {
            if (serial !== root.queueSerial) { if (done) done(); return; }
            if (MusicStore.backend.fake.length > 0) {
                Qt.callLater(() => { if (done) done(); });
                return;
            }
            MusicStore.backend.call({
                op: "queueWindow",
                ids: ids,
                index: newIndex,
                previousIndex: previousIndex,
                hasWindowHead: root.windowHead.length > 0
            }, res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) root.reconcileQueue(serial, "");
            });
        });
    }

    function sendQueueSetOrPlay(ids, startIndex: int, hasWindowHead: bool, cb): void {
        if (MusicMix.playback.active) MusicMix.playback.stopPlayback();
        if (hasWindowHead && MusicStore.backend.fake.length === 0) {
            MusicStore.backend.call({
                op: "queueSet",
                ids: ids,
                index: startIndex,
                hasWindowHead: true
            }, cb);
        } else {
            MusicStore.backend.play(ids, startIndex, cb);
        }
    }

    function maybeSlideWindowForIndex(serial: int, expectedIndex: int, expectedVideoId: string): void {
        if (serial !== root.queueSerial) return;
        if (expectedIndex !== root.currentIndex) return;
        if (expectedVideoId && root.current?.videoId !== expectedVideoId) return;
        const dir = QueueLogic.shouldSlideDirection(queueModel.count, root.windowHead.length, root.windowTail.length, expectedIndex, 25);
        if (dir === "forward") root.slideWindowForward();
        else if (dir === "backward") root.slideWindowBackward();
    }

    function rewindowAndPlay(targetGlobalIndex: int): void {
        const total = root.windowHead.length + queueModel.count + root.windowTail.length;
        if (total <= 0) return;
        const clampedGlobal = Math.max(0, Math.min(total - 1, targetGlobalIndex));
        const all = root.windowHead.concat(root.queueRowsCopy()).concat(root.windowTail);
        const bounds = QueueLogic.computeWindowBounds(all.length, clampedGlobal, root.maxQueueSize);
        const clampedIdx = clampedGlobal - bounds.start;
        const serial = root.queueSerial;
        queueModel.clear();
        const ids = [];
        for (let i = bounds.start; i < bounds.end; i++) {
            queueModel.append(all[i]);
            ids.push(all[i].videoId);
        }
        if (queueModel.count === 0) return;
        root.windowHead = bounds.start > 0 ? all.slice(0, bounds.start) : [];
        root.windowTail = bounds.end < all.length ? all.slice(bounds.end) : [];
        root.syncQueueTotal();
        root.bumpQueueVersion();
        root.applyCurrentFromQueue(clampedIdx);
        if (MusicMix.playback.active) {
            root.startMix(MusicMix.playback.activePlaylistId, clampedIdx, 0, false);
            return;
        }
        root.error = null;
        root.state = "loading";
        root.runQueueOp(done => {
            if (serial !== root.queueSerial) { if (done) done(); return; }
            root.sendQueueSetOrPlay(ids, clampedIdx, root.windowHead.length > 0, res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) {
                    root.state = "error";
                    root.error = { kind: res?.error || "playback_failed", message: res?.error || "" };
                    root.playbackFailed(root.current?.title ?? "", res?.error || "");
                }
            });
        });
    }

    function slideWindowForward(): void {
        const plan = QueueLogic.computeWindowSlide("forward", root.windowHead.length, queueModel.count, root.windowTail.length, root.currentIndex, root.maxQueueSize, 50);
        if (!plan) return;
        const serial = root.queueSerial;
        const previousIndex = root.currentIndex;

        if (plan.dropCount > 0) {
            const movedHead = [];
            for (let i = 0; i < plan.dropCount; i++) {
                const copy = QueueLogic.copyRow(queueModel.get(0));
                if (copy) movedHead.push(copy);
                queueModel.remove(0);
            }
            root.windowHead = root.windowHead.concat(movedHead);
            root.currentIndex = plan.newIndex;
        }

        const incoming = root.windowTail.slice(0, plan.takeCount);
        root.windowTail = root.windowTail.slice(plan.takeCount);
        for (let i = 0; i < incoming.length; i++) {
            if (incoming[i] && incoming[i].videoId) queueModel.append(incoming[i]);
        }
        root.syncQueueTotal();
        root.bumpQueueVersion();
        root.sendQueueWindow(serial, previousIndex, root.currentIndex);
    }

    function slideWindowBackward(): void {
        const plan = QueueLogic.computeWindowSlide("backward", root.windowHead.length, queueModel.count, root.windowTail.length, root.currentIndex, root.maxQueueSize, 50);
        if (!plan) return;
        const serial = root.queueSerial;
        const previousIndex = root.currentIndex;

        if (plan.dropCount > 0) {
            const movedTail = [];
            for (let i = 0; i < plan.dropCount; i++) {
                const lastIdx = queueModel.count - 1;
                const copy = QueueLogic.copyRow(queueModel.get(lastIdx));
                if (copy) movedTail.unshift(copy);
                queueModel.remove(lastIdx);
            }
            root.windowTail = movedTail.concat(root.windowTail);
        }

        const incoming = root.windowHead.slice(root.windowHead.length - plan.takeCount);
        root.windowHead = root.windowHead.slice(0, root.windowHead.length - plan.takeCount);
        for (let i = incoming.length - 1; i >= 0; i--) {
            if (incoming[i] && incoming[i].videoId) queueModel.insert(0, incoming[i]);
        }
        root.currentIndex = plan.newIndex;
        root.syncQueueTotal();
        root.bumpQueueVersion();
        root.sendQueueWindow(serial, previousIndex, root.currentIndex);
    }

    function markRecommendation(uid: string): void {
        if (!uid) return;
        const next = Object.assign({}, root.recommendationUids);
        next[uid] = true;
        root.recommendationUids = next;
    }

    function isRecommendation(index: int): bool {
        if (index < 0 || index >= queueModel.count) return false;
        const uid = queueModel.get(index)?.uid || "";
        return Boolean(uid && root.recommendationUids[uid]);
    }

    function queueUids(): var {
        const out = [];
        for (let i = 0; i < queueModel.count; i++) out.push(queueModel.get(i).uid || "");
        return out;
    }

    function queueRowsCopy(): var {
        const out = [];
        for (let i = 0; i < queueModel.count; i++) out.push(QueueLogic.copyRow(queueModel.get(i)));
        return out;
    }

    function applyOrderToModel(order): void {
        const n = queueModel.count;
        if (!QueueLogic.isValidOrder(order, n)) return;
        const currentUid = (root.currentIndex >= 0 && root.currentIndex < n) ? queueModel.get(root.currentIndex).uid : "";
        const oldUids = root.queueUids();
        const targetUids = order.map(idx => oldUids[idx]);
        for (let targetPos = 0; targetPos < n; targetPos++) {
            const wantUid = targetUids[targetPos];
            let foundAt = -1;
            for (let j = targetPos; j < n; j++) {
                if (queueModel.get(j).uid === wantUid) {
                    foundAt = j;
                    break;
                }
            }
            if (foundAt > targetPos) queueModel.move(foundAt, targetPos, 1);
        }
        if (currentUid) {
            for (let i = 0; i < queueModel.count; i++) {
                if (queueModel.get(i).uid === currentUid) {
                    root.currentIndex = i;
                    break;
                }
            }
        }
        root.bumpQueueVersion();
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
        const artistNames = (typeof item.artistNames === "string" && item.artistNames.length > 0)
            ? item.artistNames
            : artistsList.map(a => typeof a === "string" ? a : a?.name ?? "").join("\n");
        const artistIds = (typeof item.artistIds === "string" && item.artistIds.length > 0)
            ? item.artistIds
            : (item.artistIds ? listOf(item.artistIds) : artistsList.map(a => a?.id ?? "")).map(x => x || "").join("\n");
        return {
            uid: String(++root.uidSerial) + ":" + (item.videoId || ""),
            videoId: item.videoId || "",
            title: item.title || "",
            artistsText: artistsText,
            // ListModel turns arrays into sub-models: names and ids travel as joined strings.
            artistNames: artistNames,
            artistIds: artistIds,
            albumName: typeof item.album === "string" ? item.album : (item.albumName || item.album?.name || ""),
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
        root._clearSeekGuard();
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
            uid: row.uid,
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
        if (root.queueHasMore && !root.queueLoadingMore && !root.queueMoreError
                && queueModel.count - index <= 8) {
            Qt.callLater(root.loadMoreQueue);
        }
    }

    function resetQueueRecommendations(): void {
        root.queueRecRequestSerial++;
        root.queueRecQueueSerial = -1;
        root.queueRecLoading = false;
        root.queueRecLoaded = false;
        root.queueRecError = "";
        root.queueRecRaw = [];
        root.queueRecExhaustedTried = false;
        root.queueRecFilters = [];
        root.queueRecFilter = "";
        root.queueRecAnchor = "";
    }

    function isKnownSong(item): bool {
        return Number(item?.playCount || 0) > 0 || MusicStats.playsOf(String(item?.videoId || "")) > 0;
    }
    function passesRecFilter(item): bool {
        if (root.queueRecFilter === "" || root.queueRecAnchor === "" || MusicSources.sourceKindOf(root.queueRecAnchor) === "online") return true;
        return root.isKnownSong(item) === (root.queueRecFilter === "familiar");
    }
    function recFilterLabel(filter): string {
        switch (filter.kind) {
        case "familiar": return Translation.tr("Familiar");
        case "discover": return Translation.tr("Discover");
        case "popular": return Translation.tr("Popular");
        case "deep": return Translation.tr("Deep cuts");
        }
        return String(filter.title || "");
    }
    // Another filter over the same radio. The songs on screen stay until the new ones arrive.
    function setQueueRecFilter(id: string): void {
        if (id === root.queueRecFilter || root.queueRecQueueSerial !== root.queueSerial || !root.queueRecAnchor) return;
        if (MusicSources.sourceKindOf(root.queueRecAnchor) !== "online") {
            root.queueRecFilter = id;
            return;
        }
        root.cancelQueueRecommendationsRequest();
        const before = root.queueRecFilter;
        root.queueRecFilter = id;
        const current = root.current?.videoId || "";
        const seed = id === "" && MusicSources.sourceKindOf(current) === "online" ? current : root.queueRecAnchor;
        root.fetchQueueRecommendations(true, seed, false, "online", false, before);
    }

    function clearQueueRecommendations(notifyBackend: bool): void {
        root.resetQueueRecommendations();
        if (notifyBackend && queueModel.count > 0) {
            MusicStore.backend.call({
                op: "queueRecommendations",
                tracks: [],
                currentId: root.current?.videoId || ""
            }, () => {});
        }
    }

    function cancelQueueRecommendationsRequest(): void {
        root.queueRecRequestSerial++;
        root.queueRecLoading = false;
        root.queueRecError = "";
    }

    function queuedVideoIds(): var {
        const queued = ({});
        const curVid = root.current?.videoId || "";
        if (curVid) queued[curVid] = true;
        if (Array.isArray(root.windowHead)) {
            for (let i = 0; i < root.windowHead.length; i++) {
                const v = root.windowHead[i]?.videoId || "";
                if (v) queued[v] = true;
            }
        }
        if (Array.isArray(root.windowTail)) {
            for (let i = 0; i < root.windowTail.length; i++) {
                const v = root.windowTail[i]?.videoId || "";
                if (v) queued[v] = true;
            }
        }
        for (let i = 0; i < queueModel.count; i++) {
            const v = queueModel.get(i)?.videoId || "";
            if (v) queued[v] = true;
        }
        return queued;
    }

    function filterOnlineRecommendationTracks(rawList): var {
        const src = Array.isArray(rawList) ? rawList : [];
        const queued = root.queuedVideoIds();
        const seen = ({});
        const out = [];
        for (let i = 0; i < src.length; i++) {
            const item = src[i];
            const vid = String(item?.videoId || "");
            if (!vid || queued[vid] || seen[vid]) continue;
            if (MusicSources.sourceKindOf(vid) !== "online") continue;
            seen[vid] = true;
            out.push(item);
        }
        return out;
    }

    function loadedRecommendations(limit): var {
        const most = Number(limit) > 0 ? Number(limit) : 10;
        if (!Boolean(MusicStore.sessionPrivacyReady) || Boolean(MusicStore.sessionPrivate))
            return [];
        if (root.queueRecQueueSerial !== root.queueSerial || !root.queueRecLoaded)
            return [];
        if (root.queueHasMore || root.windowTail.length > 0)
            return [];
        const src = Array.isArray(root.queueRecRaw) ? root.queueRecRaw : [];
        const queued = root.queuedVideoIds();
        const seen = ({});
        const out = [];
        for (let i = 0; i < src.length; i++) {
            const item = src[i];
            const vid = String(item?.videoId || "");
            if (!vid || queued[vid] || seen[vid]) continue;
            if (!MusicSources.isTrackPlayable(item) || !root.passesRecFilter(item))
                continue;
            seen[vid] = true;
            out.push(item);
            if (out.length >= most) break;
        }
        return out;
    }

    function fetchQueueRecommendations(force: bool, seedVideoId: string, isSourceTrack: bool, sourceKind: string, exhausted, filterBefore): void {
        if (!Boolean(MusicStore.sessionPrivacyReady) || Boolean(MusicStore.sessionPrivate)
                || !seedVideoId || queueModel.count === 0
                || root.queueHasMore || root.windowTail.length > 0)
            return;
        if (root.queueRecLoading && root.queueRecQueueSerial === root.queueSerial)
            return;
        const loadedForQueue = root.queueRecLoaded && root.queueRecQueueSerial === root.queueSerial;
        const isExhaustionRefetch = !force && loadedForQueue;
        if (isExhaustionRefetch && (!Boolean(exhausted) || root.queueRecExhaustedTried))
            return;
        const reqId = ++root.queueRecRequestSerial;
        const reqQueueSerial = root.queueSerial;
        const reqIsSource = Boolean(isSourceTrack);
        const switching = filterBefore !== undefined;
        // A chosen filter goes on from its own song; without one, from the song playing.
        const reqSeed = !reqIsSource && root.queueRecFilter !== "" && root.queueRecAnchor !== ""
            && MusicSources.sourceKindOf(root.queueRecAnchor) === "online" ? root.queueRecAnchor : seedVideoId;
        const reqSourceKind = String(sourceKind || MusicSources.sourceKindOf(reqSeed));
        const more = loadedForQueue && !switching && reqSeed === root.queueRecAnchor;
        root.queueRecQueueSerial = reqQueueSerial;
        root.queueRecLoading = true;
        root.queueRecError = "";
        const handleReply = res => {
            if (reqId !== root.queueRecRequestSerial
                    || reqQueueSerial !== root.queueSerial
                    || Boolean(MusicStore.sessionPrivate))
                return;
            root.queueRecLoading = false;
            if (switching && (!res?.ok || !(res.data?.tracks?.length > 0))) {
                // Keep what was there: the filter had nothing, or did not answer.
                root.queueRecFilter = filterBefore;
                MusicStore.toast(res?.ok ? Translation.tr("No songs with this filter") : Translation.tr("Could not load suggestions"), "filter_list", res?.ok ? "info" : "error", "", null);
                return;
            }
            if (!res || typeof res !== "object" || !res.ok) {
                root.queueRecError = reqIsSource
                    ? (MusicSources.formatError(res?.error) || Translation.tr("Could not load suggestions"))
                    : Translation.tr("Could not load suggestions");
                if (!more) root.queueRecFilter = "";     // a new song may not have it
                root.queueRecLoaded = true;
                if (isExhaustionRefetch) root.queueRecExhaustedTried = true;
                return;
            }
            const d = res.data;
            const raw = Array.isArray(d) ? d
                : Array.isArray(d?.tracks) ? d.tracks
                : Array.isArray(d?.items) ? d.items
                : null;
            if (!raw) {
                root.queueRecError = Translation.tr("Could not load suggestions");
                root.queueRecLoaded = true;
                if (isExhaustionRefetch) root.queueRecExhaustedTried = true;
                return;
            }
            const cleaned = raw.filter(item => item && typeof item === "object" && String(item.videoId || "").length > 0);
            // Asked again because they are running out: what is left stays first, the new ones follow.
            const queuedNow = root.queuedVideoIds();
            const left = isExhaustionRefetch ? root.queueRecRaw.filter(item => !queuedNow[String(item.videoId)]) : [];
            const known = ({});
            for (const item of left) known[String(item.videoId)] = true;
            const isNew = item => !queuedNow[String(item.videoId)] && !known[String(item.videoId)];
            root.queueRecRaw = left.concat(cleaned);
            root.queueRecAnchor = reqSeed;
            if (reqIsSource) {
                // Worth offering only when there are songs on both sides.
                const known = root.queueRecRaw.filter(root.isKnownSong).length;
                root.queueRecFilters = known > 0 && known < root.queueRecRaw.length
                    ? ["familiar", "discover"].map(k => ({ id: k, label: root.recFilterLabel({ kind: k }) })) : [];
                if (!root.queueRecFilters.some(f => f.id === root.queueRecFilter)) root.queueRecFilter = "";
            } else if (Array.isArray(d?.filters)) {
                root.queueRecFilters = d.filters.map(f => ({ id: String(f.id), label: root.recFilterLabel(f) }));
            }
            root.queueRecLoaded = true;
            root.queueRecError = "";
            if (!reqIsSource && reqSourceKind === "online") {
                const onlineTracks = root.filterOnlineRecommendationTracks(root.queueRecRaw);
                root.queueRecExhaustedTried = !onlineTracks.some(isNew);
                MusicStore.backend.call({
                    op: "queueRecommendations",
                    tracks: onlineTracks,
                    currentId: root.current?.videoId || ""
                }, () => {});
            } else {
                root.queueRecExhaustedTried = !cleaned.some(isNew);
            }
        };
        if (reqIsSource) {
            MusicSources.request({ op: "sourceRelated", videoId: reqSeed }, handleReply);
        } else {
            MusicStore.backend.call({ op: "related", queue: true, videoId: reqSeed, filter: root.queueRecFilter,
                more: more, limit: MusicStyle.radioLimit }, handleReply);
        }
    }

    function resetQueuePager(): void {
        if (MusicMix.playback.active) MusicMix.playback.stopPlayback();
        root.queueSerial++;
        root.resetQueueRecommendations();
        root.queuePager = null;
        root.queueHasMore = false;
        root.queueLoadingMore = false;
        root.queueMoreError = false;
        root.pendingQueueOps = [];
        root.queueOpInFlight = false;
        root.activeQueueOpId = 0;
        root.lastRemoval = null;
        root.recommendationUids = ({});
        root._autoRows = ({});
        root._placed = ({});
        root._feedAskedFor = "";
        root._companyFor = "";
        root._misfits = 0;
        root.originalQueueOrder = [];
        root.shuffled = false;
        root.windowHead = [];
        root.windowTail = [];
        root.queueTotalCount = 0;
        root.pendingRestoreSelect = false;
        root.pendingRestorePosMs = 0;
    }

    function enqueueBackendOp(fn): void {
        const serial = root.queueSerial;
        root.pendingQueueOps.push({ serial: serial, fn: fn });
        root.flushQueueOps();
    }

    function flushQueueOps(): void {
        if (root.queueOpInFlight) return;
        while (root.pendingQueueOps.length > 0) {
            const next = root.pendingQueueOps.shift();
            if (next.serial !== root.queueSerial) continue;
            const opId = ++root.queueOpIdSerial;
            root.activeQueueOpId = opId;
            root.queueOpInFlight = true;
            let finished = false;
            next.fn(() => {
                if (finished) return;
                finished = true;
                if (root.activeQueueOpId !== opId) return;
                root.queueOpInFlight = false;
                root.activeQueueOpId = 0;
                root.flushQueueOps();
            });
            return;
        }
    }

    function runQueueOp(fn): void {
        root.enqueueBackendOp(fn);
    }

    function reconcileQueue(serial: int, warningText: string): void {
        if (serial !== root.queueSerial) return;
        MusicStore.backend.call({ op: "queue" }, res => {
            if (serial !== root.queueSerial) return;
            if (!res || !res.ok || !Array.isArray(res.data?.ids)) {
                if (warningText) MusicStore.toast(warningText, "queue_music", "error", "", null);
                return;
            }
            const backendIds = res.data.ids;
            const backendIndex = typeof res.data.index === "number" ? res.data.index : -1;
            const prevUid = (root.currentIndex >= 0 && root.currentIndex < queueModel.count)
                ? queueModel.get(root.currentIndex).uid : "";
            const prevPos = root.positionMs;
            const existing = root.queueRowsCopy();
            const reconciled = QueueLogic.reconcileRowsByOccurrence(
                existing,
                backendIds,
                id => root.normalizeTrack({ videoId: id }, root.current?.source || "", "", "")
            );
            queueModel.clear();
            for (const row of reconciled.rows) {
                if (row && row.videoId) queueModel.append(row);
            }
            root.syncQueueTotal();
            root.bumpQueueVersion();
            if (root.shuffled) {
                const liveSet = {};
                for (let i = 0; i < queueModel.count; i++) liveSet[queueModel.get(i).uid] = true;
                root.originalQueueOrder = root.originalQueueOrder.filter(u => liveSet[u]);
            }
            if (queueModel.count === 0) {
                root.currentIndex = -1;
                root.current = null;
                root.positionMs = 0;
                root.durationMs = 0;
                root.state = "idle";
            } else if (backendIndex >= 0 && backendIndex < queueModel.count) {
                const newUid = queueModel.get(backendIndex).uid;
                if (newUid === prevUid) {
                    root.currentIndex = backendIndex;
                    root.positionMs = prevPos;
                } else {
                    root.applyCurrentFromQueue(backendIndex);
                    const syncedVid = root.current?.videoId || "";
                    Qt.callLater(() => root.maybeSlideWindowForIndex(serial, backendIndex, syncedVid));
                }
            }
            if (warningText) MusicStore.toast(warningText, "sync", "error", "", null);
        });
    }

    function initQueuePager(continuation, initialRawCount, sourceName, sourcePage, sourceId, initialTracks): void {
        if (!continuation || queueModel.count >= root.maxQueueSize) return;
        const q = continuation.query || null;
        const baseParams = continuation.params || q?.params || null;
        const cursor = continuation.cursor !== undefined ? (continuation.cursor || "") : (q?.cursor || "");
        const hasMore = continuation.hasMore !== undefined ? Boolean(continuation.hasMore) : Boolean(q?.hasMore);
        if (!baseParams || !hasMore) return;
        const seen = {};
        for (const t of initialTracks || []) {
            if (t?.videoId) seen[t.videoId] = (seen[t.videoId] || 0) + 1;
        }
        root.queuePager = {
            params: Object.assign({}, baseParams, { limit: Math.min(50, Math.max(20, Number(baseParams.limit || 50))) }),
            cursor: cursor,
            query: q,
            querySerial: q ? q.serial : -1,
            querySyncedCount: q ? (q.items?.length || 0) : initialRawCount,
            loadedRawCount: q ? (q.items?.length || 0) : initialRawCount,
            sourceName: sourceName || "",
            sourcePage: sourcePage || "",
            sourceId: sourceId || "",
            filter: typeof continuation.filter === "function" ? continuation.filter : null,
            shuffled: Boolean(continuation.shuffled),
            seenIds: seen
        };
        root.queueHasMore = true;
        root.queueLoadingMore = false;
        root.queueMoreError = false;
    }

    function appendQueueBatch(rawItems, pager): int {
        if (!rawItems || !rawItems.length || !pager) return 0;
        let list = Array.from(rawItems);
        if (pager.filter) list = list.filter(t => pager.filter(t));
        const room = Math.max(0, root.maxQueueSize - queueModel.count);
        if (room <= 0) return 0;

        // Normalize in original batch order first so occurrences keep their original order
        // when unshuffling later.
        const normalizedBatch = [];
        for (let i = 0; i < list.length && normalizedBatch.length < room; i++) {
            const norm = normalizeTrack(list[i], pager.sourceName, pager.sourcePage, pager.sourceId);
            if (!norm || !norm.videoId) continue;
            normalizedBatch.push(norm);
        }
        if (normalizedBatch.length === 0) return 0;

        if (root.shuffled) {
            for (let i = 0; i < normalizedBatch.length; i++) {
                root.originalQueueOrder.push(normalizedBatch[i].uid);
            }
        }

        const batchOrder = QueueLogic.computeBatchIndices(normalizedBatch.length, pager.shuffled);
        const serial = root.queueSerial;
        let added = 0;
        for (let i = 0; i < batchOrder.display.length; i++) {
            if (queueModel.count >= root.maxQueueSize) break;
            const norm = normalizedBatch[batchOrder.display[i]];
            if (!norm || !norm.videoId) continue;
            queueModel.append(norm);
            pager.seenIds[norm.videoId] = (pager.seenIds[norm.videoId] || 0) + 1;
            if (MusicMix.playback.active) { added++; continue; }
            const vid = norm.videoId;
            root.enqueueBackendOp(done => {
                MusicStore.backend.queueInsert(vid, false, res => {
                    if (done) done();
                    if (serial !== root.queueSerial) return;
                    if (!res || !res.ok) root.reconcileQueue(serial, "");
                });
            });
            added++;
        }
        if (added > 0) {
            root._syncMixQueueIfActive();
            root.syncQueueTotal();
            root.bumpQueueVersion();
        }
        return added;
    }

    function finishQueuePage(serial, pager, nextCursor, hasMore): void {
        if (serial !== root.queueSerial || pager !== root.queuePager) return;
        pager.cursor = nextCursor || "";
        const more = Boolean(hasMore && pager.cursor && queueModel.count < root.maxQueueSize);
        root.queueHasMore = more;
        root.queueLoadingMore = false;
        root.queueMoreError = false;
        if (!more) root.queuePager = null;
    }

    function recoverQueueCursor(serial, pager, skipRemaining, cursor, depth): void {
        if (serial !== root.queueSerial || pager !== root.queuePager) return;
        if (depth >= 40) {
            root.finishQueuePage(serial, pager, "", false);
            return;
        }
        const req = Object.assign({}, pager.params);
        if (cursor) req.cursor = cursor;
        MusicStore.backend.call(req, result => {
            if (serial !== root.queueSerial || pager !== root.queuePager) return;
            if (!result.ok) {
                root.queueLoadingMore = false;
                root.queueMoreError = true;
                return;
            }
            const d = result.data;
            const raw = Array.isArray(d) ? d : (d?.items || d?.tracks || []);
            const nextCursor = d?.cursor || "";
            const hasMore = Boolean(nextCursor && d?.hasMore !== false);
            if (raw.length <= skipRemaining) {
                if (!hasMore || raw.length === 0) {
                    root.finishQueuePage(serial, pager, "", false);
                    return;
                }
                root.recoverQueueCursor(serial, pager, skipRemaining - raw.length, nextCursor, depth + 1);
                return;
            }
            const fresh = raw.slice(skipRemaining);
            pager.loadedRawCount += fresh.length;
            root.appendQueueBatch(fresh, pager);
            root.finishQueuePage(serial, pager, nextCursor, hasMore);
        });
    }

    function loadMoreQueue(): void {
        const pager = root.queuePager;
        if (!pager || !root.queueHasMore || root.queueLoadingMore) return;
        if (queueModel.count >= root.maxQueueSize) {
            root.queueHasMore = false;
            root.queuePager = null;
            return;
        }
        const serial = root.queueSerial;

        // If the originating page's MusicQuery is still alive and already paged ahead,
        // consume its newly loaded items directly instead of re-using a spent cursor.
        const q = pager.query;
        if (q && q.serial === pager.querySerial) {
            const qItems = q.items || [];
            if (qItems.length > pager.querySyncedCount) {
                const delta = qItems.slice(pager.querySyncedCount);
                pager.querySyncedCount = qItems.length;
                pager.loadedRawCount = Math.max(pager.loadedRawCount, qItems.length);
                root.appendQueueBatch(delta, pager);
                root.finishQueuePage(serial, pager, q.cursor || "", q.hasMore);
                return;
            }
            if (q.cursor) pager.cursor = q.cursor;
        } else {
            pager.query = null;
        }

        root.queueLoadingMore = true;
        root.queueMoreError = false;
        if (!pager.cursor) {
            root.recoverQueueCursor(serial, pager, pager.loadedRawCount, "", 0);
            return;
        }
        const usedCursor = pager.cursor;
        const req = Object.assign({}, pager.params, { cursor: usedCursor });
        MusicStore.backend.call(req, result => {
            if (serial !== root.queueSerial || pager !== root.queuePager) return;
            if (!result.ok) {
                if (result.error === "cursor_expired" || result.error === "notFound") {
                    pager.cursor = "";
                    root.recoverQueueCursor(serial, pager, pager.loadedRawCount, "", 0);
                } else {
                    root.queueLoadingMore = false;
                    root.queueMoreError = true;
                }
                return;
            }
            const d = result.data;
            const raw = Array.isArray(d) ? d : (d?.items || d?.tracks || []);
            const nextCursor = d?.cursor || "";
            const hasMore = Boolean(nextCursor && d?.hasMore !== false);
            // Keep the originating MusicQuery in sync if it still holds the cursor we just spent.
            const liveQ = pager.query;
            if (liveQ && liveQ.serial === pager.querySerial && liveQ.cursor === usedCursor) {
                liveQ.apply(result, true);
                pager.querySyncedCount = liveQ.items?.length || (pager.querySyncedCount + raw.length);
            }
            pager.loadedRawCount += raw.length;
            root.appendQueueBatch(raw, pager);
            root.finishQueuePage(serial, pager, nextCursor, hasMore);
        });
    }

    function playMixedCollection(playlistId: string, items, startIndex: int, sourceName: string, sourcePage: string, continuation): void {
        if (!items || !items.length) return;
        const idx = Math.max(0, Math.min(items.length - 1, startIndex || 0));
        if (!items[idx]?.videoId) return;
        const playable = [];
        let selectedIdx = 0;
        for (let i = 0; i < items.length; i++) {
            const norm = normalizeTrack(items[i], sourceName || "", sourcePage || "playlist", playlistId || "");
            if (!norm || !norm.videoId) continue;
            if (i === idx) selectedIdx = playable.length;
            playable.push(norm);
        }
        if (playable.length === 0) return;

        if (!MusicMix.available) {
            MusicMix.notifyUnavailable();
            root.playCollection(items, startIndex, sourceName, sourcePage, playlistId, continuation);
            return;
        }

        const bounds = QueueLogic.computeWindowBounds(playable.length, selectedIdx, root.maxQueueSize);
        const clampedIdx = selectedIdx - bounds.start;
        root.resetQueuePager();
        queueModel.clear();
        for (let i = bounds.start; i < bounds.end; i++) queueModel.append(playable[i]);
        if (queueModel.count === 0) return;
        root.windowHead = bounds.start > 0 ? playable.slice(0, bounds.start) : [];
        root.windowTail = bounds.end < playable.length ? playable.slice(bounds.end) : [];
        root.syncQueueTotal();
        root.bumpQueueVersion();
        root.initQueuePager(continuation, items.length, sourceName, sourcePage, playlistId, playable);
        root.startMix(playlistId, clampedIdx, 0, false);
    }

    property string _mixReadyUid: ""
    function startMix(pid: string, index: int, position: real, paused: bool): void {
        if (index < 0 || index >= queueModel.count) return;
        const row = queueModel.get(index);
        if (!MusicMix.playback.active && root.state === "playing" && !paused && position > 0
                && index === root.currentIndex && root._mixReadyUid !== row.uid) {
            // Turned on in the middle of a song: it keeps playing while the mixer fetches it.
            const uid = row.uid;
            const quiet = root._mixByItself;
            root._mixByItself = false;
            MusicMix.playback.prepare(QueueLogic.copyRow(row), res => {
                if (!res?.ok) root._mixRefused = uid;
                if (!res?.ok && root.current?.uid === uid) {
                    if (!quiet) MusicStore.toast(Translation.tr("Could not load this song in the mixer"), "error", "error", "", null);
                    return;
                }
                root._mixReadyUid = uid;
                root.startMix(pid, root.currentIndex, root.positionMs, root.state === "paused");
            });
            return;
        }
        if (!MusicMix.playback.active && MusicStore.backend.started) MusicStore.backend.stop(null);
        const serial = root.queueSerial;
        root.pendingRestoreSelect = false;
        root._clearSeekGuard();
        if (root.currentIndex !== index || root.current?.uid !== queueModel.get(index).uid)
            root.applyCurrentFromQueue(index);
        root.positionMs = position;
        root.error = null;
        root.state = paused ? "paused" : "loading";
        MusicMix.playback.playMixedCollection(pid || "queue", root.queueRowsCopy(), index, position, paused, res => {
            if (serial !== root.queueSerial) return;
            if (!res?.ok) {
                root._mixRefused = root.current?.uid || "";
                root.restoreNormalQueue(position, root.state === "paused");
                return;
            }
            if (root.state === "loading") root.state = "playing";
            root.syncMixEndMode();
            root._syncMixQueueIfActive();
        });
    }

    function restoreNormalQueue(position: real, paused: bool): void {
        const serial = root.queueSerial;
        const index = root.currentIndex;
        if (index < 0 || index >= queueModel.count) return;
        MusicMix.playback.stopPlayback();
        root.pendingRestoreSelect = true;
        root.pendingRestorePosMs = position;
        root.positionMs = position;
        root.state = paused ? "paused" : "loading";
        MusicStore.backend.call({
            op: "queueRestore", ids: root.queueRowsCopy().map(t => t.videoId),
            index: index, hasWindowHead: root.windowHead.length > 0
        }, res => {
            if (serial !== root.queueSerial || MusicMix.playback.active || !root.pendingRestoreSelect) return;
            if (!res?.ok) {
                root.pendingRestoreSelect = false;
                root.state = "error";
                root.playbackFailed(root.current?.title || "", res?.error || "queue_restore_failed");
                return;
            }
            if (root.state === "loading") root.resume();
        });
    }

    function leaveMix(): void {
        if (MusicMix.playback.active) root.restoreNormalQueue(root.positionMs, root.state === "paused");
    }

    function toggleQueueMix(): bool {
        if (queueModel.count === 0) return false;
        if (MusicMix.playback.preparing) {
            MusicStore.mixAlways = false;
            MusicMix.playback.cancelPrepare();
            MusicMix.setMixEnabled(root.current?.sourceId || "queue", false, null);
            return false;
        }
        if (!MusicMix.playback.active && !MusicMix.available) {
            MusicMix.notifyUnavailable();
            return false;
        }
        const pid = (MusicMix.playback.active ? MusicMix.playback.activePlaylistId : root.current?.sourceId) || "queue";
        const enabling = !MusicMix.playback.active;
        MusicStore.mixAlways = enabling;
        root._mixByItself = false;
        root._mixRefused = "";
        MusicMix.setMixEnabled(pid, enabling, root.queueRowsCopy());
        if (enabling && !MusicMix.playback.active && !MusicMix.playback.preparing) root.startMix(pid, Math.max(0, root.currentIndex), root.positionMs, root.state === "paused");
        return enabling;
    }

    function playCollection(items, startIndex, sourceName, sourcePage, sourceId, continuation): void {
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
        // Pick a contiguous sliding window of at most maxQueueSize items that includes selectedIdx,
        // keeping the head and tail continuations in memory.
        const bounds = QueueLogic.computeWindowBounds(playable.length, selectedIdx, root.maxQueueSize);
        const clampedIdx = selectedIdx - bounds.start;
        root.resetQueuePager();
        const serial = root.queueSerial;
        queueModel.clear();
        const ids = [];
        for (let i = bounds.start; i < bounds.end; i++) {
            queueModel.append(playable[i]);
            ids.push(playable[i].videoId);
        }
        if (queueModel.count === 0) return;
        root.windowHead = bounds.start > 0 ? playable.slice(0, bounds.start) : [];
        root.windowTail = bounds.end < playable.length ? playable.slice(bounds.end) : [];
        root.syncQueueTotal();
        root.bumpQueueVersion();
        root.initQueuePager(continuation, items.length, sourceName || "", sourcePage || "", sourceId || "", playable);
        MusicStore.backend.setVolume(root.muted ? 0 : root.volume * 100, null);
        MusicStore.backend.setAutoplay(Boolean(root.autoplay), null);
        applyCurrentFromQueue(clampedIdx);
        const startVid = root.current?.videoId || "";
        root.error = null;
        root.state = "loading";
        root.sendQueueSetOrPlay(ids, clampedIdx, root.windowHead.length > 0, res => {
            if (serial !== root.queueSerial) return;
            if (!res || !res.ok) {
                root.state = "error";
                root.error = { kind: res?.error || "playback_failed", message: res?.error || "" };
                root.playbackFailed(root.current?.title ?? "", res?.error || "");
                return;
            }
            root.maybeSlideWindowForIndex(serial, clampedIdx, startVid);
        });
    }

    // Files opened from a file manager, in the library or not: played at once in Now Playing.
    property int openFilesSerial: 0
    function playFiles(paths): void {
        const serial = ++root.openFilesSerial;
        MusicStore.backend.call({ op: "sourceCatalog", source: "files", paths: paths }, res => {
            if (serial !== root.openFilesSerial) return;
            const tracks = res?.ok ? Array.from(res.data?.tracks || []) : [];
            if (!tracks.length) {
                MusicStore.toast(Translation.tr("Could not open this file"), "error", "error", "", null);
                return;
            }
            root.playCollection(tracks, 0, Translation.tr("Opened files"));
            MusicStore.nowPlayingOpen = true;
        });
    }

    function playShuffled(items, sourceName, sourcePage, sourceId, continuation): void {
        if (!items || !items.length) return;
        const playable = [];
        for (let i = 0; i < items.length; i++) {
            const norm = normalizeTrack(items[i], sourceName, sourcePage || "", sourceId || "");
            if (norm && norm.videoId) playable.push(norm);
        }
        if (!playable.length) return;
        const originalUids = playable.map(t => t.uid);
        const shuffled = QueueLogic.shuffledCopy(playable);
        const bounds = QueueLogic.computeWindowBounds(shuffled.length, 0, root.maxQueueSize);
        root.resetQueuePager();
        const serial = root.queueSerial;
        queueModel.clear();
        const ids = [];
        for (let i = bounds.start; i < bounds.end; i++) {
            queueModel.append(shuffled[i]);
            ids.push(shuffled[i].videoId);
        }
        if (queueModel.count === 0) return;
        root.windowHead = [];
        root.windowTail = bounds.end < shuffled.length ? shuffled.slice(bounds.end) : [];
        root.syncQueueTotal();
        root.shuffled = true;
        root.originalQueueOrder = originalUids;
        root.bumpQueueVersion();
        const cont = continuation ? Object.assign({}, continuation, { shuffled: true }) : null;
        root.initQueuePager(cont, items.length, sourceName || "", sourcePage || "", sourceId || "", shuffled);
        MusicStore.backend.setVolume(root.muted ? 0 : root.volume * 100, null);
        MusicStore.backend.setAutoplay(Boolean(root.autoplay), null);
        applyCurrentFromQueue(0);
        const startVid = root.current?.videoId || "";
        root.error = null;
        root.state = "loading";
        MusicStore.backend.play(ids, 0, res => {
            if (serial !== root.queueSerial) return;
            if (!res || !res.ok) {
                root.state = "error";
                root.error = { kind: res?.error || "playback_failed", message: res?.error || "" };
                root.playbackFailed(root.current?.title ?? "", res?.error || "");
                return;
            }
            root.maybeSlideWindowForIndex(serial, 0, startVid);
        });
    }

    // Restore a saved session queue paused at `index` and `positionMs`, without starting audio.
    // The first Play/resume sends `queueSelect { index, position: seconds }`.
    // `live`: the backend is already playing this queue (MusicHandoff); only the rows are missing.
    function restoreSession(rows, index, positionMs, live): void {
        if (!rows || typeof rows.length !== "number" || rows.length === 0) return;
        const normalized = [];
        const recUids = ({});
        for (let i = 0; i < rows.length; i++) {
            const norm = normalizeTrack(rows[i], rows[i]?.source || "", rows[i]?.sourcePage || "", rows[i]?.sourceId || "");
            if (norm && norm.videoId) {
                normalized.push(norm);
                if (rows[i]?.isRecommendation === true && norm.uid)
                    recUids[norm.uid] = true;
            }
        }
        if (normalized.length === 0) return;
        const rawIdx = Math.max(0, Math.min(normalized.length - 1, Math.floor(Number(index || 0))));
        const bounds = QueueLogic.computeWindowBounds(normalized.length, rawIdx, root.maxQueueSize);
        const clampedIdx = rawIdx - bounds.start;
        const clampedPosMs = Math.max(0, Number(positionMs || 0));

        root.resetQueuePager();
        root.recommendationUids = recUids;
        const serial = root.queueSerial;
        queueModel.clear();
        const ids = [];
        for (let i = bounds.start; i < bounds.end; i++) {
            queueModel.append(normalized[i]);
            ids.push(normalized[i].videoId);
        }
        if (queueModel.count === 0) return;
        root.windowHead = bounds.start > 0 ? normalized.slice(0, bounds.start) : [];
        root.windowTail = bounds.end < normalized.length ? normalized.slice(bounds.end) : [];
        root.syncQueueTotal();
        root.bumpQueueVersion();
        applyCurrentFromQueue(clampedIdx);
        root.positionMs = root.durationMs > 0
            ? Math.min(Math.max(0, root.durationMs - root.seekEndGuardMs), clampedPosMs)
            : clampedPosMs;
        root.pendingRestorePosMs = root.positionMs;
        root.pendingRestoreSelect = true;
        root.error = null;
        root.state = "paused";
        MusicStore.backend.setVolume(root.muted ? 0 : root.volume * 100, null);
        MusicStore.backend.setAutoplay(Boolean(root.autoplay), null);
        const restoreVid = root.current?.videoId || "";
        if (live) return root.adoptPlayback(serial);
        MusicStore.backend.call({
            op: "queueRestore",
            ids: ids,
            index: clampedIdx,
            hasWindowHead: root.windowHead.length > 0
        }, res => {
            if (serial !== root.queueSerial) return;
            if (!res || !res.ok) {
                root.pendingRestoreSelect = false;
                root.pendingRestorePosMs = 0;
                root.state = "error";
                root.error = { kind: res?.error || "playback_failed", message: res?.error || "" };
                return;
            }
            root.maybeSlideWindowForIndex(serial, clampedIdx, restoreVid);
        });
    }

    // What another process needs to go on from here.
    function handoffState(): var {
        const payload = SessionHelpers.buildSessionPayload(queueModel, root.currentIndex, root.positionMs,
            SessionHelpers.MAX_LOGICAL_QUEUE_ROWS, root.windowHead, root.windowTail, root.recommendationUids);
        const at = {};
        for (let i = 0; i < queueModel.count; i++) at[queueModel.get(i).uid] = i;
        const pager = root.queueHasMore ? root.queuePager : null;
        return {
            rows: payload.rows, index: payload.index, positionMs: root.positionMs,
            live: root.hasTrack && !root.pendingRestoreSelect && ["playing", "paused", "loading"].includes(root.state),
            repeatMode: root.repeatMode, speed: root.speed,
            order: root.shuffled ? root.originalQueueOrder.map(u => at[u] ?? -1).filter(i => i >= 0) : null,
            pager: pager ? { params: pager.params, cursor: pager.query?.cursor || pager.cursor, hasMore: true,
                shuffled: pager.shuffled, name: pager.sourceName, page: pager.sourcePage, id: pager.sourceId } : null,
            recs: root.queueRecLoaded && !root.queueRecError && root.queueRecQueueSerial === root.queueSerial
                ? { raw: root.queueRecRaw, filters: root.queueRecFilters, filter: root.queueRecFilter, anchor: root.queueRecAnchor } : null
        };
    }
    function adoptState(data): void {
        if (!data?.rows?.length) return;
        root.restoreSession(data.rows, data.index, data.positionMs, data.live);
        if (data.order?.length) {
            root.originalQueueOrder = data.order.filter(i => i < queueModel.count).map(i => queueModel.get(i).uid);
            root.shuffled = true;
        }
        if (data.repeatMode) root.repeatMode = data.repeatMode;
        if (data.pager) root.initQueuePager(data.pager, queueModel.count, data.pager.name, data.pager.page, data.pager.id, root.queueRowsCopy());
        if (data.recs && data.live) {
            root.queueRecQueueSerial = root.queueSerial;
            root.queueRecRaw = data.recs.raw;
            root.queueRecFilters = data.recs.filters;
            root.queueRecFilter = data.recs.filter;
            root.queueRecAnchor = data.recs.anchor;
            root.queueRecLoaded = true;
        }
    }
    function adoptPlayback(serial: int): void {
        root.pendingRestoreSelect = false;
        root.pendingRestorePosMs = 0;
        MusicStore.backend.call({ op: "status" }, res => {
            if (serial !== root.queueSerial || !res?.ok) return;
            const d = res.data;
            if (d.idle) root.state = "idle";
            else {
                if (d.index >= 0 && d.index < queueModel.count && d.index !== root.currentIndex) root.applyCurrentFromQueue(d.index);
                if (typeof d.position === "number") root.positionMs = d.position * 1000;
                if (d.duration > 0) root.durationMs = d.duration * 1000;
                root.state = d.loading ? "loading" : d.paused ? "paused" : "playing";
            }
            // The queue may have moved on while the hands were changing.
            root.reconcileQueue(serial, "");
        });
    }

    // A song picked on its own (home, search, related): it plays at once and its own radio
    // becomes the queue, instead of the other songs of the card it was in.
    function playRadio(item, sourceName): void {
        const seedId = String(item?.videoId || "");
        if (!seedId) return;
        const kind = MusicSources.sourceKindOf(seedId);
        if (item.type === "episode" || kind === "local") {
            root.playCollection([item], 0, sourceName || "");
            return;
        }
        root.playCollection([item], 0, Translation.tr("Radio of %1").arg(item.title || ""));
        if (root.current?.videoId !== seedId) return;
        const serial = root.queueSerial;
        const fill = res => {
            if (serial !== root.queueSerial || !res?.ok) return;
            const raw = Array.isArray(res.data) ? res.data : res.data?.tracks || [];
            root.appendRadio(kind === "online" ? raw
                : raw.map(t => MusicSources.trackById(String(t?.videoId || "")) || MusicSources.normalizeTrack(t, kind) || t));
        };
        if (kind === "online")
            MusicStore.backend.call({ op: "related", queue: !MusicStore.sessionPrivate, videoId: seedId, limit: MusicStyle.radioLimit }, fill);
        else
            MusicSources.request({ op: "sourceRelated", videoId: seedId, instantMix: true }, fill);
    }

    function appendRadio(items): void {
        const serial = root.queueSerial;
        const known = root.queuedVideoIds();
        const source = root.current?.source || "";
        const order = root.shuffled ? root.originalQueueOrder.slice() : null;
        const ids = [];
        for (const t of items) {
            if (queueModel.count >= root.maxQueueSize) break;
            const vid = String(t?.videoId || "");
            if (!vid || known[vid] || !MusicSources.isTrackPlayable(t)) continue;
            const norm = root.normalizeTrack(t, source, "", "");
            if (!norm?.videoId) continue;
            known[vid] = true;
            queueModel.append(norm);
            if (order) order.push(norm.uid);
            root._autoRows[norm.uid] = true;
            ids.push(norm.videoId);
        }
        if (!ids.length) return;
        if (order) root.originalQueueOrder = order;
        root.syncQueueTotal();
        root.bumpQueueVersion();
        if (MusicMix.playback.active) { root._syncMixQueueIfActive(); return; }
        root.enqueueBackendOp(done => {
            let left = ids.length;
            let failed = false;
            for (const vid of ids) {
                MusicStore.backend.queueInsert(vid, false, res => {
                    if (!res?.ok) failed = true;
                    if (--left > 0) return;
                    if (done) done();
                    if (failed && serial === root.queueSerial) root.reconcileQueue(serial, "");
                });
            }
        });
    }

    // ── A queue that does not run out ──
    // Songs the app added by itself (radio, recommendations), not chosen one by one.
    property var _autoRows: ({})
    property string _feedAskedFor: ""

    function feedQueue(): void {
        if (queueModel.count === 0 || root.currentIndex < 0) return;
        const left = queueModel.count - 1 - root.currentIndex;
        const mixing = MusicMix.playback.active;
        if (root.queueHasMore) {
            const pager = root.queuePager;
            const pagedAhead = mixing && pager?.query && pager.query.serial === pager.querySerial
                && pager.query.items.length > pager.querySyncedCount;
            if ((pagedAhead || left < (mixing ? 10 : 3)) && !root.queueMoreError) root.loadMoreQueue();
            return;
        }
        // The mixer needs the next songs in the queue to prepare them, so recommendations
        // join it a few at a time.
        if (!mixing || left - root._misfits >= 5 || root.windowTail.length > 0 || root.repeatMode !== "off" || !root.autoplay) return;
        const recs = root.loadedRecommendations(6);
        if (recs.length > 0) {
            const before = queueModel.count;
            root.appendRadio(recs);
            for (let i = before; i < queueModel.count; i++) root.markRecommendation(queueModel.get(i).uid);
        }
        const seed = root.current?.videoId || "";
        if (recs.length >= 6 || !seed || root.queueRecLoading || root._feedAskedFor === seed) return;
        root._feedAskedFor = seed;      // once per song
        root.queueRecExhaustedTried = false;
        const kind = MusicSources.sourceKindOf(seed);
        root.fetchQueueRecommendations(false, seed, kind !== "online", kind, true);
    }

    // While a song plays, the ones ahead are analyzed and lined up so each goes well with the
    // one before it. What was placed by hand stays where it is.
    property var _placed: ({})
    readonly property int mixChoice: 12
    // The page owns the order of collection rows, including while analysis is
    // finishing. The live chooser only gets free queue entries and radio picks.
    function syncPlaylistOrder(): void {
        const playback = MusicMix.playback;
        if (!playback.active || playback.loadingTrack || playback.inTransition || root.shuffled) return;
        const pid = playback.activePlaylistId;
        if (!pid || pid !== root.current?.sourceId || !MusicMix.isMixEnabled(pid)) return;
        const ids = MusicMix.playlistOrderIds(pid);
        if (!ids?.length) return;
        const slots = [], rows = [];
        for (let i = 0; i < queueModel.count; ++i) {
            const row = queueModel.get(i);
            if (row.sourceId !== pid || !["playlist", "liked", "folder"].includes(row.sourcePage)
                || root._placed[row.uid] || root._autoRows[row.uid] || root.recommendationUids[row.uid]) continue;
            slots.push(i);
            rows.push({ videoId: row.videoId, index: i });
        }
        const sorted = MixLogic.applySavedOrder(rows, ids);
        if (sorted.every((row, i) => row.index === slots[i])) return;
        const order = Array.from({length: queueModel.count}, (_, i) => i);
        sorted.forEach((row, i) => order[slots[i]] = row.index);
        root.applyOrderToModel(order);
        root._syncMixQueueIfActive();
    }

    function improveNextMix(): void {
        if (!MusicMix.playback.active || MusicMix.playback.loadingTrack || MusicMix.playback.inTransition || root.repeatMode === "one") return;
        const start = MusicMix.playback.nextMixStartMs;
        if (start >= 0 && start - root.positionMs < 15000) return;
        const at = root.currentIndex + 1;
        const pid = MusicMix.playback.activePlaylistId;
        const state = MusicMix.stateOf(pid);
        const pinned = i => {
            if (i < 1 || i >= queueModel.count) return false;
            const tr = MixLogic.findTransition(state, queueModel.get(i - 1).videoId, queueModel.get(i).videoId);
            return tr && tr.mode !== "auto";
        };
        const free = i => {
            if (i >= queueModel.count || pinned(i) || pinned(i + 1)) return false;
            const row = queueModel.get(i), uid = row.uid;
            if (root.shuffled || root._placed[uid]) return false;
            if (root._autoRows[uid] || root.recommendationUids[uid]) return true;
            if (row.sourcePage === "playlist" || row.sourcePage === "liked") return false;
            // The page of a folder has an order of its own only with its Mix on.
            if (row.sourcePage === "folder" && MusicMix.isMixEnabled(row.sourceId)) return false;
            return MusicStore.mixOrder && !state.orderByHand;
        };
        if (root.currentIndex < 0) return;
        const ahead = [];
        // Further, once the first ones turned out not to go with this song.
        const reach = root.mixChoice * (root._companyFor === root.current?.videoId ? 2 : 1);
        for (let i = at; i < at + reach && free(i); i++) ahead.push(i);
        if (ahead.length === 0) return;
        root._analyzeAhead(ahead);
        const here = MusicMix.analysis.analysisOf(root.current?.videoId || "");
        const metas = ahead.map(i => MusicMix.analysis.analysisOf(queueModel.get(i).videoId));
        const ours = ahead.every(i => root._autoRows[queueModel.get(i).uid] || root.recommendationUids[queueModel.get(i).uid]);
        root._misfits = ours ? MixLogic.misfits(here, metas) : 0;
        if (ours && MixLogic.nothingFits(here, metas)) root._findCompany(null);
        const chain = MixLogic.chainAhead(here, metas);
        if (chain.every((from, i) => from === i)) return;
        const order = Array.from({length: queueModel.count}, (_, i) => i);
        chain.forEach((from, i) => order[at + i] = at + from);
        root.applyOrderToModel(order);
        root._syncMixQueueIfActive();
    }

    // Songs a radio brought that go with nothing around them wait at the end of the line, and do
    // not count as songs ahead: feedQueue goes on asking for others.
    property int _misfits: 0
    property string _companyFor: ""
    // Nothing in the radio goes well after this song: one or two the user likes, already analyzed
    // and known to fit, and another batch of recommendations.
    function _findCompany(songs): void {
        const seed = root.current?.videoId || "";
        if (!seed || root._companyFor === seed || !root.autoplay || root.repeatMode !== "off" || root.windowTail.length > 0 || root.queueHasMore) return;
        root._companyFor = seed;        // once per song
        const serial = root.queueSerial, queued = root.queuedVideoIds();
        const mine = (songs ?? MusicStore.familiar.songs()).filter(t => t?.videoId && !queued[t.videoId]);
        MusicMix.analysis.compatible(seed, mine.map(t => t.videoId), 2, ids => {
            if (serial !== root.queueSerial || root.current?.videoId !== seed || !MusicMix.playback.active) return;
            const before = queueModel.count;
            root.appendRadio(ids.map(id => mine.find(t => t.videoId === id)).filter(t => t));
            for (let i = before; i < queueModel.count; i++) root.markRecommendation(queueModel.get(i).uid);
            if (queueModel.count > before) return;      // appendRadio lines them up
            root._feedAskedFor = "";
            feedSoon.restart();
        });
    }

    // A radio is nobody's playlist, so nothing else has these analyzed.
    property var _askedAnalysis: ({})
    function _analyzeAhead(rows): void {
        const tracks = [];
        for (const i of rows) {
            const row = queueModel.get(i);
            if (root._askedAnalysis[row.videoId] || MusicMix.analysis.analysisOf(row.videoId) || row.durationMs > 900000) continue;
            root._askedAnalysis[row.videoId] = true;
            tracks.push(QueueLogic.copyRow(row));
        }
        const now = root.current;
        if (now?.videoId && !root._askedAnalysis[now.videoId] && !MusicMix.analysis.analysisOf(now.videoId)) {
            root._askedAnalysis[now.videoId] = true;
            tracks.unshift(now);
        }
        if (tracks.length > 0) MusicMix.analysis.analyzePlaylist("queue", tracks);
    }

    // ── Mix as a mode ──
    // Like shuffle, it stays on for whatever plays: the song starts at once in the normal
    // player and the mixer takes over when it has it.
    property string _mixRefused: ""
    property bool _mixByItself: false       // started without a click: a song it cannot get just plays on
    readonly property bool wantsMix: MusicMix.enabled && MusicStore.mixAlways && MusicMix.available && !MusicHandoff.leaving
        && !MusicMix.playback.active && !MusicMix.playback.preparing
        && root.state === "playing" && root.positionMs > 0 && root.hasTrack
        && !root.current?.isEpisode && root.durationMs > 30000 && root.durationMs < 900000
        && !MusicMix.isMixOff(root.current?.sourceId || "")
        && root.videoState === "off" && root._mixRefused !== root.current?.uid
    onWantsMixChanged: if (root.wantsMix) mixSoon.restart()
    Timer {
        id: mixSoon
        interval: 600
        onTriggered: {
            if (!root.wantsMix) return;
            root._mixByItself = true;
            root.startMix(root.current?.sourceId || "queue", root.currentIndex, root.positionMs, false);
        }
    }

    Timer {
        id: feedSoon
        interval: 300
        onTriggered: {
            root.syncPlaylistOrder();
            root.feedQueue();
            root.improveNextMix();
        }
    }
    onCurrentIndexChanged: feedSoon.restart()
    onQueueVersionChanged: feedSoon.restart()
    onQueueRecRawChanged: feedSoon.restart()
    Connections {
        target: MusicMix
        function onPlaylistStateChanged(pid) {
            if (pid === MusicMix.playback.activePlaylistId) root.syncPlaylistOrder();
        }
    }
    Connections {
        target: MusicMix.playback
        function onLoadingTrackChanged() { if (!MusicMix.playback.loadingTrack) feedSoon.restart(); }
        function onInTransitionChanged() { if (!MusicMix.playback.inTransition) feedSoon.restart(); }
    }
    Connections {
        target: MusicMix.analysis
        function onAnalysisVersionChanged() { feedSoon.restart(); }
    }

    function playRecommendation(items, index): void {
        if (!items || typeof items.length !== "number" || items.length === 0) return;
        const idx = Math.floor(Number(index));
        if (!Number.isFinite(idx) || idx < 0 || idx >= items.length) return;
        const canJumpNow = () => Boolean(MusicStore.sessionPrivacyReady)
            && !Boolean(MusicStore.sessionPrivate)
            && queueModel.count > 0
            && root.currentIndex >= 0
            && root.currentIndex < queueModel.count
            && Boolean(root.current?.videoId)
            && !root.queueHasMore
            && root.windowTail.length === 0;
        const targetItem = items[idx];
        const targetVid = String(targetItem?.videoId || "");
        if (!canJumpNow() || !targetVid || !MusicSources.isTrackPlayable(targetItem)) return;

        // Snapshot visible items up to the clicked target so UI updates cannot mutate the prefix.
        const rawSnapshot = [];
        for (let i = 0; i <= idx; i++) {
            const it = items[i];
            rawSnapshot.push((it && typeof it === "object") ? Object.assign({}, it) : null);
        }

        const serial = root.queueSerial;
        root.runQueueOp(done => {
            const finish = () => { if (done) done(); };
            if (serial !== root.queueSerial || !canJumpNow()) { finish(); return; }
            const queued = root.queuedVideoIds();
            if (queued[targetVid] || !MusicSources.isTrackPlayable(rawSnapshot[idx])) { finish(); return; }

            const seen = ({});
            const prefix = [];
            const prefixIds = [];
            const fallbackSource = root.current?.source || "";
            for (let i = 0; i < rawSnapshot.length; i++) {
                const it = rawSnapshot[i];
                const vid = String(it?.videoId || "");
                if (!vid || queued[vid] || seen[vid] || !MusicSources.isTrackPlayable(it)) continue;
                const norm = root.normalizeTrack(it, it.source || fallbackSource, "", "");
                if (!norm || !norm.videoId) continue;
                seen[vid] = true;
                prefix.push(norm);
                prefixIds.push(norm.videoId);
            }
            if (prefix.length === 0 || prefixIds[prefixIds.length - 1] !== targetVid) { finish(); return; }

            if (queueModel.count + prefix.length > root.maxQueueSize) {
                MusicStore.toast(Translation.tr("Queue is full (%1 songs max)").arg(root.maxQueueSize), "queue_music", "error", "", null);
                finish();
                return;
            }

            if (MusicMix.playback.active) {
                for (const row of prefix) queueModel.append(row);
                root.syncQueueTotal();
                root.bumpQueueVersion();
                root.selectTrack(queueModel.count - 1);
                finish();
                return;
            }
            const expectedSize = queueModel.count;
            const expectedIndex = root.currentIndex;
            const currentId = root.current.videoId;
            const wasPendingRestore = root.pendingRestoreSelect;
            const prevRestorePosMs = root.pendingRestorePosMs;
            const errText = Translation.tr("Could not jump to recommendation");
            root.pendingRestoreSelect = false;
            root.pendingRestorePosMs = 0;

            const isUnchanged = () => queueModel.count === expectedSize
                && root.currentIndex === expectedIndex
                && (root.current?.videoId || "") === currentId;

            const sendJump = () => {
                if (serial !== root.queueSerial || !canJumpNow() || !isUnchanged()) { finish(); return; }
                MusicStore.backend.call({
                    op: "queueJump",
                    ids: prefixIds,
                    expectedSize: expectedSize,
                    expectedIndex: expectedIndex,
                    currentId: currentId
                }, res => {
                    try {
                        if (serial !== root.queueSerial) return;
                        const localChanged = !isUnchanged();
                        if (!res || !res.ok || !Array.isArray(res.data?.ids)) {
                            if (wasPendingRestore && !localChanged) {
                                root.pendingRestoreSelect = true;
                                root.pendingRestorePosMs = prevRestorePosMs;
                            }
                            root.reconcileQueue(serial, errText);
                            return;
                        }
                        const backendIds = res.data.ids;
                        const expectedIds = root.queueRowsCopy().map(r => r?.videoId || "").concat(prefixIds);
                        const exactMatch = backendIds.length === expectedIds.length
                            && expectedIds.every((id, i) => String(backendIds[i] || "") === id);
                        const rawIndex = typeof res.data.index === "number" ? res.data.index : -1;
                        const targetIndex = (rawIndex >= 0 && rawIndex < backendIds.length)
                            ? rawIndex
                            : (exactMatch ? backendIds.length - 1 : -1);
                        const targetMatches = targetIndex >= 0 && String(backendIds[targetIndex] || "") === targetVid;
                        if (localChanged || !exactMatch || !targetMatches) {
                            root.reconcileQueue(serial, errText);
                            return;
                        }

                        const nextRecUids = Object.assign({}, root.recommendationUids);
                        const nextOrder = root.shuffled ? root.originalQueueOrder.slice() : null;
                        for (let i = 0; i < prefix.length; i++) {
                            queueModel.append(prefix[i]);
                            if (prefix[i].uid) {
                                nextRecUids[prefix[i].uid] = true;
                                if (nextOrder) nextOrder.push(prefix[i].uid);
                            }
                        }
                        root.recommendationUids = nextRecUids;
                        if (nextOrder) root.originalQueueOrder = nextOrder;
                        root.syncQueueTotal();
                        root.bumpQueueVersion();
                        root.applyCurrentFromQueue(targetIndex);
                        root.error = null;
                        root.state = "loading";
                        const jumpedVid = root.current?.videoId || "";
                        Qt.callLater(() => root.maybeSlideWindowForIndex(serial, targetIndex, jumpedVid));
                    } finally {
                        finish();
                    }
                });
            };

            if (wasPendingRestore)
                MusicStore.backend.setVolume(root.muted ? 0 : root.volume * 100, sendJump);
            else
                sendJump();
        });
    }

    function selectTrack(index: int): void {
        if (index < 0 || index >= queueModel.count) return;
        if (MusicMix.playback.active) {
            root.startMix(MusicMix.playback.activePlaylistId, index, 0, false);
            return;
        }
        const wasPendingRestore = root.pendingRestoreSelect;
        root.pendingRestoreSelect = false;
        root.pendingRestorePosMs = 0;
        const serial = root.queueSerial;
        applyCurrentFromQueue(index);
        const selectedVideoId = root.current?.videoId || "";
        root.error = null;
        state = "loading";
        root.runQueueOp(done => {
            const sendSelect = () => {
                if (serial !== root.queueSerial) { if (done) done(); return; }
                MusicStore.backend.queueSelect(index, result => {
                    if (done) done();
                    if (serial !== root.queueSerial) return;
                    if (!result || !result.ok) {
                        root.state = "error";
                        root.error = { kind: result?.error || "playback_failed", message: result?.error || "" };
                        return;
                    }
                    root.maybeSlideWindowForIndex(serial, index, selectedVideoId);
                });
            };
            if (wasPendingRestore)
                MusicStore.backend.setVolume(root.muted ? 0 : root.volume * 100, sendSelect);
            else
                sendSelect();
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
        if (MusicMix.playback.active) {
            MusicMix.playback.pausePlayback();
            return;
        }
        if (!root.pendingRestoreSelect) MusicStore.backend.pause(null);
    }

    function resume(): void {
        if (!root.hasTrack) return;
        if (MusicMix.playback.active) {
            root.state = "playing";
            MusicMix.playback.resumePlayback();
            return;
        }
        if (root.pendingRestoreSelect && root.currentIndex >= 0) {
            const serial = root.queueSerial;
            const targetIdx = root.currentIndex;
            const posSec = Math.max(0, root.pendingRestorePosMs / 1000.0);
            root.pendingRestoreSelect = false;
            root.pendingRestorePosMs = 0;
            root.error = null;
            root.state = "loading";
            root.runQueueOp(done => {
                MusicStore.backend.setVolume(root.muted ? 0 : root.volume * 100, () => {
                    if (serial !== root.queueSerial) { if (done) done(); return; }
                    MusicStore.backend.call({ op: "queueSelect", index: targetIdx, position: posSec }, res => {
                        if (done) done();
                        if (serial !== root.queueSerial) return;
                        if (!res || !res.ok) {
                            root.state = "error";
                            root.error = { kind: res?.error || "playback_failed", message: res?.error || "" };
                        }
                    });
                });
            });
            return;
        }
        root.state = "playing";
        MusicStore.backend.resume(null);
    }

    function stop(): void {
        root._clearSeekGuard();
        root.pendingRestoreSelect = false;
        root.pendingRestorePosMs = 0;
        root.state = "idle";
        root.positionMs = 0;
        root.videoState = "off";
        root.error = null;
        if (MusicMix.playback.active && root.currentIndex >= 0 && root.currentIndex < queueModel.count) {
            root.restoreNormalQueue(0, true);
            root.state = "idle";
            return;
        }
        if (MusicMix.playback.active) MusicMix.playback.stopPlayback();
        MusicStore.backend.stop(null);
    }

    function clear(): void {
        root.resetQueuePager();
        stop();
        queueModel.clear();
        root.bumpQueueVersion();
        root.currentIndex = -1;
        root.current = null;
        root.durationMs = 0;
    }

    readonly property int seekEndGuardMs: 1500

    function seek(ms: real): void {
        if (!root.hasTrack) return;
        // Never onto the very end: an absolute seek there ends the file and the backend
        // advances the queue (a drag released at, or past, the right edge skipped the song).
        const rawMs = Math.max(0, Number(ms) || 0);
        const clamped = root.durationMs > 0
            ? Math.max(0, Math.min(Math.max(0, root.durationMs - root.seekEndGuardMs), rawMs))
            : rawMs;
        const guardSerial = ++root._seekGuardSerial;
        root._seekGuardTargetMs = clamped;
        root._seekGuardUntilMs = Date.now() + 2600;
        root.positionMs = clamped;
        if (root.pendingRestoreSelect) {
            root.pendingRestorePosMs = clamped;
            root._clearSeekGuard();
            root.seekRequested();
            return;
        }
        if (MusicMix.playback.active && MusicMix.playback.loadingTrack) {
            root.startMix(MusicMix.playback.activePlaylistId, root.currentIndex, clamped, root.state === "paused");
            root.seekRequested();
            return;
        }
        if (MusicMix.playback.active) {
            MusicMix.playback.seekPlayback(clamped, res => {
                if (guardSerial !== root._seekGuardSerial) return;
                if (res && res.ok) {
                    root._clearSeekGuard();
                    if (res.data?.promoted && typeof res.data?.index === "number"
                        && res.data.index >= 0 && res.data.index < queueModel.count) {
                        root.applyCurrentFromQueue(res.data.index);
                        if (typeof res.data?.duration === "number" && res.data.duration > 0)
                            root.durationMs = res.data.duration * 1000;
                        root.positionMs = Math.max(0, Number(res.data.position || 0) * 1000);
                    } else if (typeof res.data?.position === "number") {
                        root.positionMs = Math.max(0, res.data.position * 1000);
                    } else {
                        root._seekGuardUntilMs = Math.min(root._seekGuardUntilMs, Date.now() + 350);
                    }
                } else {
                    root._clearSeekGuard();
                }
            });
            root.seekRequested();
            return;
        }
        MusicStore.backend.seek(clamped / 1000.0, res => {
            if (guardSerial !== root._seekGuardSerial) return;
            if (res && res.ok) {
                root._seekGuardUntilMs = Math.min(root._seekGuardUntilMs, Date.now() + 650);
            } else {
                root._clearSeekGuard();
            }
        });
        root.seekRequested();
    }

    // ── Audio settings the backend holds only while its process lives ───────
    readonly property bool canChangeSpeed: !!root.current?.isEpisode
    readonly property real speed: root.canChangeSpeed ? MusicStore.episodeSpeed : 1
    property real _sentSpeed: 1
    function _audioCall(params): void {
        if (MusicStore.backend.started) MusicStore.backend.request(params, () => {});
    }
    function _syncSpeed(): void {
        if (root.speed === root._sentSpeed || !MusicStore.backend.started) return;
        root._sentSpeed = root.speed;
        root._audioCall({ op: "speed", value: root.speed });
    }
    onSpeedChanged: root._syncSpeed()
    Connections {
        target: MusicStore
        function onNormalizeChanged() { root._audioCall({ op: "normalize", enabled: MusicStore.normalize }); }
        function onSleepAtTrackEndChanged() {
            root._audioCall({ op: "stopAfter", enabled: MusicStore.sleepAtTrackEnd });
            root.syncMixEndMode();
        }
    }
    Connections {
        target: MusicStore.backend
        function onWorkerStarted() {
            root._sentSpeed = 1;
            root._audioCall({ op: "normalize", enabled: MusicStore.normalize });
            if (MusicStore.sleepAtTrackEnd) root._audioCall({ op: "stopAfter", enabled: true });
            root._syncSpeed();
        }
    }

    // A podcast picks up where it stopped, whatever played in between.
    function resumeEpisode(): void {
        if (!root.current?.isEpisode || root.positionMs > 3000) return;
        const at = MusicStats.episodePosition(root.current.videoId);
        if (at <= 0 || (root.durationMs > 0 && at >= root.durationMs - root.seekEndGuardMs)) return;
        const serial = root.trackSerial;
        root.seek(at);
        MusicStore.toast(Translation.tr("Continuing from %1").arg(MusicStyle.formatTime(at)), "resume", "info",
            Translation.tr("Start over"), () => { if (serial === root.trackSerial) root.seek(0); });
    }

    function next(): void {
        if (!root.canNext) return;
        if (MusicMix.playback.active && !root.canPlayNextRecommendation) {
            const target = root.windowHead.length + root.currentIndex + 1;
            if (root.currentIndex + 1 < queueModel.count) root.selectTrack(root.currentIndex + 1);
            else root.rewindowAndPlay(root.windowTail.length ? target : 0);
            return;
        }
        if (root.currentIndex + 1 >= queueModel.count && root.windowTail.length === 0 && root.repeatMode !== "all") {
            const recs = root.loadedRecommendations();
            if (recs.length > 0) {
                root.playRecommendation(recs, 0);
                return;
            }
        }
        root.pendingRestoreSelect = false;
        root.pendingRestorePosMs = 0;
        if (root.currentIndex + 1 >= queueModel.count) {
            if (root.windowTail.length > 0) {
                root.slideWindowForward();
            } else if (root.windowHead.length > 0 && root.repeatMode === "all") {
                root.rewindowAndPlay(0);
                return;
            }
        }
        const target = QueueLogic.computeNextIndex(root.currentIndex, queueModel.count, root.repeatMode);
        if (target < 0) return;
        const serial = root.queueSerial;
        applyCurrentFromQueue(target);
        const targetVideoId = root.current?.videoId || "";
        root.error = null;
        root.state = "loading";
        root.runQueueOp(done => {
            MusicStore.backend.next(res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) {
                    root.state = "error";
                    return;
                }
                root.maybeSlideWindowForIndex(serial, target, targetVideoId);
            });
        });
    }

    function previous(): void {
        if (!root.hasTrack) return;
        if (MusicMix.playback.active) {
            if (root.positionMs > 3000) root.seek(0);
            else if (root.currentIndex > 0) root.selectTrack(root.currentIndex - 1);
            else if (root.windowHead.length) root.rewindowAndPlay(root.windowHead.length - 1);
            else if (root.repeatMode === "all") root.rewindowAndPlay(root.queueTotalCount - 1);
            else root.seek(0);
            return;
        }
        if (root.positionMs > 3000 || (root.currentIndex <= 0 && root.windowHead.length === 0 && !(root.repeatMode === "all" && (queueModel.count > 1 || root.windowTail.length > 0)))) {
            seek(0);
            return;
        }
        root.pendingRestoreSelect = false;
        root.pendingRestorePosMs = 0;
        if (root.currentIndex <= 0) {
            if (root.windowHead.length > 0) {
                root.slideWindowBackward();
            } else if (root.windowTail.length > 0 && root.repeatMode === "all") {
                root.rewindowAndPlay(root.windowHead.length + queueModel.count + root.windowTail.length - 1);
                return;
            }
        }
        const target = QueueLogic.computePreviousIndex(root.currentIndex, queueModel.count, root.positionMs, root.repeatMode);
        if (target < 0) return;
        const serial = root.queueSerial;
        applyCurrentFromQueue(target);
        const targetVideoId = root.current?.videoId || "";
        root.error = null;
        root.state = "loading";
        root.runQueueOp(done => {
            MusicStore.backend.previous(res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) {
                    root.state = "error";
                    return;
                }
                root.maybeSlideWindowForIndex(serial, target, targetVideoId);
            });
        });
    }

    function setVolume(v: real): void {
        const clamped = Math.max(0, Math.min(1, v));
        MusicStore.volume = clamped;
        if (clamped > 0 && MusicStore.muted) MusicStore.muted = false;
        MusicStore.backend.setVolume(MusicStore.muted ? 0 : clamped * 100, null);
        MusicMix.playback.setVolume(clamped);
        MusicMix.playback.setMuted(MusicStore.muted);
    }

    function adjustVolume(delta: real): void {
        setVolume(MusicStore.volume + delta);
    }

    function toggleMute(): void {
        MusicStore.muted = !MusicStore.muted;
        MusicStore.backend.setVolume(MusicStore.muted ? 0 : MusicStore.volume * 100, null);
        MusicMix.playback.setMuted(MusicStore.muted);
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

    function syncAutoplayFromStore(): void {
        if (root._autoplayUserToggled) return;
        const saved = Boolean(MusicStore.autoplay);
        root.autoplay = saved;
        if (MusicStore.backend.started || MusicStore.backend.worker.running)
            MusicStore.backend.setAutoplay(saved, null);
    }

    Component.onCompleted: {
        if (MusicStore.preferencesReady) root.syncAutoplayFromStore();
    }
    Connections {
        target: MusicStore.backend
        function onWorkerLost() {
            if (MusicMix.playback.active) return;
            if (root.state !== "playing" && root.state !== "loading") return;
            root.state = "error";
            root.error = { kind: "player_stopped", message: "" };
            root.playbackFailed(root.current?.title ?? "", root.describeError(root.error));
        }
    }

    Connections {
        target: MusicStore
        function onPreferencesReadyChanged() {
            if (MusicStore.preferencesReady) root.syncAutoplayFromStore();
        }
    }

    function setAutoplay(enabled: bool): void {
        const prev = root.autoplay;
        const next = Boolean(enabled);
        const serial = ++root._autoplayRequestSerial;
        root._autoplayUserToggled = true;
        root.autoplay = next;
        MusicStore.autoplay = next;
        MusicStore.backend.setAutoplay(next, res => {
            if (serial !== root._autoplayRequestSerial) return;
            if (!res || !res.ok) {
                root.autoplay = prev;
                MusicStore.autoplay = prev;
                MusicStore.toast(Translation.tr("Could not change autoplay setting"), "autoplay", "error", "", null);
            }
        });
    }

    function syncMixEndMode(): void {
        if (MusicMix.playback.active)
            MusicMix.playback.setRepeatOne(root.repeatMode === "one" || MusicStore.sleepAtTrackEnd);
    }
    onRepeatModeChanged: root.syncMixEndMode()

    function cycleRepeat(): void {
        const prev = root.repeatMode;
        const next = QueueLogic.nextRepeatMode(prev);
        root.repeatMode = next;
        MusicStore.backend.call({ op: "repeatMode", mode: next }, res => {
            if (!res || !res.ok) {
                root.repeatMode = prev;
                MusicStore.toast(Translation.tr("Could not change repeat mode"), "repeat", "error", "", null);
            }
        });
    }

    function toggleShuffle(): void {
        const n = queueModel.count;
        if (n <= 1 && root.windowTail.length === 0 && root.windowHead.length === 0) {
            root.shuffled = !root.shuffled;
            if (root.queuePager) root.queuePager.shuffled = root.shuffled;
            if (root.shuffled) root.originalQueueOrder = root.queueUids();
            else root.originalQueueOrder = [];
            return;
        }
        const serial = root.queueSerial;
        const currentUids = root.queueUids();
        const prevShuffled = root.shuffled;
        const prevOrig = root.originalQueueOrder.slice();
        const prevPagerShuffled = root.queuePager ? root.queuePager.shuffled : false;
        let order;

        if (!root.shuffled) {
            const fullOrig = [];
            for (let i = 0; i < root.windowHead.length; i++) fullOrig.push(root.windowHead[i].uid || "");
            for (let i = 0; i < currentUids.length; i++) fullOrig.push(currentUids[i]);
            for (let i = 0; i < root.windowTail.length; i++) fullOrig.push(root.windowTail[i].uid || "");
            root.originalQueueOrder = fullOrig;
            order = QueueLogic.computeShuffleOrder(currentUids, root.currentIndex);
            if (root.windowTail.length > 1) root.windowTail = QueueLogic.shuffledCopy(root.windowTail);
            root.shuffled = true;
        } else {
            order = QueueLogic.computeUnshuffleOrder(currentUids, root.originalQueueOrder, root.currentIndex);
            if (root.windowTail.length > 1) root.windowTail = QueueLogic.sortRowsByOriginalOrder(root.windowTail, root.originalQueueOrder);
            root.shuffled = false;
            root.originalQueueOrder = [];
        }
        if (root.queuePager) root.queuePager.shuffled = root.shuffled;

        if (QueueLogic.isIdentityOrder(order)) return;
        root.applyOrderToModel(order);
        root._syncMixQueueIfActive();
        if (MusicMix.playback.active) return;
        root.enqueueBackendOp(done => {
            MusicStore.backend.call({ op: "queueReorder", order: order }, res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) {
                    root.shuffled = prevShuffled;
                    root.originalQueueOrder = prevOrig;
                    if (root.queuePager) root.queuePager.shuffled = prevPagerShuffled;
                    root.reconcileQueue(serial, Translation.tr("Could not update queue order. Queue synced"));
                }
            });
        });
    }

    function queueRemove(index: int): void {
        if (index < 0 || index >= queueModel.count) return;
        const serial = root.queueSerial;
        const removingCurrent = index === root.currentIndex;
        const prevState = root.state;
        const prevPosMs = root.positionMs;
        const wasPendingRestore = root.pendingRestoreSelect;
        const wasActive = prevState === "playing" || prevState === "loading" || prevState === "paused";
        const removedRow = QueueLogic.copyRow(queueModel.get(index));

        queueModel.remove(index);
        if (root.shuffled && removedRow?.uid) {
            root.originalQueueOrder = QueueLogic.removeUidFromOrder(root.originalQueueOrder, removedRow.uid);
        }
        root.syncQueueTotal();
        root.bumpQueueVersion();

        if (queueModel.count === 0) {
            root.pendingRestoreSelect = false;
            root.pendingRestorePosMs = 0;
            root.currentIndex = -1;
            root.current = null;
            root.durationMs = 0;
            stop();
        } else if (removingCurrent) {
            root.pendingRestoreSelect = false;
            root.pendingRestorePosMs = 0;
            if (index < queueModel.count) {
                applyCurrentFromQueue(index);
                root.state = (wasActive && !wasPendingRestore) ? "loading" : "idle";
            } else {
                // Removed the last track while it was current: stop playback and sync metadata
                // to the previous track without starting audio.
                stop();
                applyCurrentFromQueue(queueModel.count - 1);
            }
        } else if (index < root.currentIndex) {
            root.currentIndex -= 1;
        }
        if (MusicMix.playback.active) {
            if (removingCurrent) root.startMix(MusicMix.playback.activePlaylistId, root.currentIndex, 0, prevState === "paused");
            else root._syncMixQueueIfActive();
            const token = ++root.undoSerial;
            root.lastRemoval = { token: token, serial: serial, index: index, row: removedRow, positionMs: prevPosMs };
            MusicStore.toast(Translation.tr("Removed from queue"), "undo", "info", Translation.tr("Undo"),
                () => root.undoLastRemoval(token));
            return;
        }

        root.enqueueBackendOp(done => {
            MusicStore.backend.queueRemove(index, res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) {
                    root.lastRemoval = null;
                    root.reconcileQueue(serial, Translation.tr("Could not remove song from queue. Queue synced"));
                    return;
                }
                const token = ++root.undoSerial;
                root.lastRemoval = {
                    token: token,
                    serial: serial,
                    index: index,
                    row: removedRow,
                    positionMs: removingCurrent ? prevPosMs : 0
                };
                MusicStore.toast(
                    Translation.tr("Removed from queue"),
                    "undo",
                    "info",
                    Translation.tr("Undo"),
                    () => root.undoLastRemoval(token)
                );
            });
        });
    }

    function undoLastRemoval(token: int): void {
        const entry = root.lastRemoval;
        if (!entry || entry.token !== token || entry.serial !== root.queueSerial) return;
        root.lastRemoval = null;
        if (!entry.row || !entry.row.videoId) return;
        if (queueModel.count === 0) {
            restoreSession([entry.row], 0, entry.positionMs || 0);
            return;
        }
        const serial = root.queueSerial;
        if (queueModel.count >= root.maxQueueSize) {
            if (root.windowTail.length > 0 && root.currentIndex < queueModel.count - 1) {
                const lastIdx = queueModel.count - 1;
                const lastRow = QueueLogic.copyRow(queueModel.get(lastIdx));
                queueModel.remove(lastIdx);
                root.windowTail = [lastRow].concat(root.windowTail);
                if (!MusicMix.playback.active) root.enqueueBackendOp(done => {
                    MusicStore.backend.queueRemove(lastIdx, res => {
                        if (done) done();
                        if (serial !== root.queueSerial) return;
                        if (!res || !res.ok) root.reconcileQueue(serial, "");
                    });
                });
            } else {
                MusicStore.toast(Translation.tr("Queue is full (%1 songs max)").arg(root.maxQueueSize), "queue_music", "error", "", null);
                return;
            }
        }
        const target = Math.max(0, Math.min(queueModel.count, entry.index));
        const restored = QueueLogic.copyRow(entry.row);
        const insertedAtEnd = queueModel.count;
        queueModel.insert(target, restored);
        if (target <= root.currentIndex) root.currentIndex += 1;
        if (root.shuffled) {
            const afterUid = target > 0 ? queueModel.get(target - 1).uid : "";
            root.originalQueueOrder = QueueLogic.insertUidInOrder(root.originalQueueOrder, restored.uid, afterUid, target === queueModel.count - 1);
        }
        root.syncQueueTotal();
        root.bumpQueueVersion();
        root._syncMixQueueIfActive();
        if (MusicMix.playback.active) return;

        const vid = restored.videoId;
        root.enqueueBackendOp(done => {
            if (target === root.currentIndex + 1) {
                MusicStore.backend.queueInsert(vid, true, res => {
                    if (done) done();
                    if (serial !== root.queueSerial) return;
                    if (!res || !res.ok) root.reconcileQueue(serial, Translation.tr("Could not undo removal. Queue synced"));
                });
            } else {
                MusicStore.backend.queueInsert(vid, false, res => {
                    if (serial !== root.queueSerial) { if (done) done(); return; }
                    if (!res || !res.ok) {
                        if (done) done();
                        root.reconcileQueue(serial, Translation.tr("Could not undo removal. Queue synced"));
                        return;
                    }
                    if (target === insertedAtEnd) {
                        if (done) done();
                        return;
                    }
                    MusicStore.backend.queueMove(insertedAtEnd, target, moveRes => {
                        if (done) done();
                        if (serial !== root.queueSerial) return;
                        if (!moveRes || !moveRes.ok) root.reconcileQueue(serial, Translation.tr("Could not undo removal. Queue synced"));
                    });
                });
            }
        });
    }

    // Tocar a seguir (next) ou Adicionar à fila. Without a queue it simply plays.
    // Several at once, in order, with one message.
    property bool _quietEnqueue: false
    function enqueueMany(items, next: bool): void {
        const list = Array.from(items || []).filter(t => t?.videoId);
        if (!list.length) return;
        if (list.length === 1) return root.enqueue(list[0], next);
        if (queueModel.count === 0) return root.playCollection(list, 0, "");
        root._quietEnqueue = true;
        for (const t of next ? list.reverse() : list) root.enqueue(t, next);
        root._quietEnqueue = false;
        MusicStore.toast((next ? Translation.tr("%1 songs play next") : Translation.tr("%1 songs added to the queue")).arg(list.length), "queue_music", "info", "", null);
    }

    function enqueue(item, next: bool): void {
        const quiet = root._quietEnqueue;
        const norm = normalizeTrack(item, item?.source || "", item?.sourcePage || "", item?.sourceId || "");
        if (!norm?.videoId) return;
        if (queueModel.count === 0) {
            playCollection([item], 0, "");
            return;
        }
        root._placed[norm.uid] = true;
        const serial = root.queueSerial;
        if (queueModel.count >= root.maxQueueSize) {
            if (next && root.currentIndex < queueModel.count - 1 && (root.windowTail.length > 0 || root.windowHead.length > 0)) {
                const lastIdx = queueModel.count - 1;
                const lastRow = QueueLogic.copyRow(queueModel.get(lastIdx));
                queueModel.remove(lastIdx);
                root.windowTail = [lastRow].concat(root.windowTail);
                if (!MusicMix.playback.active) root.enqueueBackendOp(done => {
                    MusicStore.backend.queueRemove(lastIdx, res => {
                        if (done) done();
                        if (serial !== root.queueSerial) return;
                        if (!res || !res.ok) root.reconcileQueue(serial, "");
                    });
                });
            } else if (!next && root.windowTail.length > 0) {
                root.windowTail = root.windowTail.concat([norm]);
                if (root.shuffled) root.originalQueueOrder.push(norm.uid);
                root.syncQueueTotal();
                root.bumpQueueVersion();
                if (!quiet) MusicStore.toast(Translation.tr("Added to queue"), "queue_music", "info", "", null);
                return;
            } else {
                MusicStore.toast(Translation.tr("Queue is full (%1 songs max)").arg(root.maxQueueSize), "queue_music", "error", "", null);
                return;
            }
        }
        const at = next ? root.currentIndex + 1 : queueModel.count;
        const afterUid = (next && root.currentIndex >= 0 && root.currentIndex < queueModel.count)
            ? queueModel.get(root.currentIndex).uid : "";
        queueModel.insert(at, norm);
        if (root.shuffled) {
            root.originalQueueOrder = QueueLogic.insertUidInOrder(root.originalQueueOrder, norm.uid, afterUid, !next);
        }
        root.syncQueueTotal();
        root.bumpQueueVersion();
        root._syncMixQueueIfActive();
        if (MusicMix.playback.active) return;
        const vid = norm.videoId;
        root.enqueueBackendOp(done => {
            MusicStore.backend.queueInsert(vid, next, res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) {
                    root.reconcileQueue(serial, Translation.tr("Could not add song to queue. Queue synced"));
                    return;
                }
                if (!quiet) MusicStore.toast(next ? Translation.tr("Playing next") : Translation.tr("Added to queue"), "queue_music", "info", "", null);
            });
        });
    }

    // Update active source history (recents) on playback load without changing playCount.
    function recordSourceHistory(videoId: string): void {
        if (!videoId || MusicStore.sessionPrivate) return;
        if (root.trackSerial === root.lastRecordedSerial) return;
        const kind = MusicSources.sourceKindOf(videoId);
        if (kind === "online" || kind !== MusicSources.current) return;
        root.lastRecordedSerial = root.trackSerial;

        const existing = MusicSources.tracksById?.[videoId];
        if (!existing) return;

        const hist = Array.isArray(MusicSources.history) ? MusicSources.history : [];
        const filtered = hist.filter(t => t && t.videoId !== videoId);
        MusicSources.history = [existing].concat(filtered).slice(0, 500);
    }

    // Increment active source playCount only when Kotlin confirms a listen via sourcePlayed.
    function recordSourcePlayCount(videoId: string): void {
        if (!videoId || MusicStore.sessionPrivate) return;
        const kind = MusicSources.sourceKindOf(videoId);
        if (kind === "online" || kind !== MusicSources.current) return;
        if (root.current?.videoId === videoId) {
            if (root.trackSerial === root.lastPlayCountSerial) return;
            root.lastPlayCountSerial = root.trackSerial;
        }

        const existing = MusicSources.tracksById?.[videoId];
        if (!existing) return;
        const updated = Object.assign({}, existing, { playCount: Number(existing.playCount || 0) + 1 });

        const nextMap = Object.assign({}, MusicSources.tracksById);
        nextMap[videoId] = updated;
        MusicSources.tracksById = nextMap;

        const tracks = Array.isArray(MusicSources.tracks) ? MusicSources.tracks : [];
        MusicSources.tracks = tracks.map(t => (t && t.videoId === videoId) ? updated : t);

        const hist = Array.isArray(MusicSources.history) ? MusicSources.history : [];
        if (hist.some(t => t && t.videoId === videoId))
            MusicSources.history = hist.map(t => (t && t.videoId === videoId) ? updated : t);
    }

    function queueMove(fromIndex: int, toIndex: int): void {
        if (fromIndex >= 0 && fromIndex < queueModel.count) root._placed[queueModel.get(fromIndex).uid] = true;
        root._moveRow(fromIndex, toIndex);
    }
    function _moveRow(fromIndex: int, toIndex: int): void {
        if (fromIndex < 0 || fromIndex >= queueModel.count) return;
        if (toIndex < 0 || toIndex >= queueModel.count || fromIndex === toIndex) return;
        const serial = root.queueSerial;
        queueModel.move(fromIndex, toIndex, 1);
        if (root.currentIndex === fromIndex)
            root.currentIndex = toIndex;
        else if (fromIndex < root.currentIndex && toIndex >= root.currentIndex)
            root.currentIndex -= 1;
        else if (fromIndex > root.currentIndex && toIndex <= root.currentIndex)
            root.currentIndex += 1;
        root.bumpQueueVersion();
        root._syncMixQueueIfActive();
        if (MusicMix.playback.active) return;
        root.enqueueBackendOp(done => {
            MusicStore.backend.queueMove(fromIndex, toIndex, res => {
                if (done) done();
                if (serial !== root.queueSerial) return;
                if (!res || !res.ok) {
                    root.reconcileQueue(serial, Translation.tr("Could not reorder queue. Queue synced"));
                }
            });
        });
    }

    Connections {
        target: MusicStore
        function onSessionPrivateChanged() {
            if (MusicStore.sessionPrivate) {
                root.clearQueueRecommendations(true);
            }
        }
    }

    Connections {
        target: MusicStore.backend
        function onPlaybackEvent(msg) {
            if (MusicMix.playback.active) return;
            const ev = msg?.event || "";
            if (ev === "loaded") {
                root.state = "playing";
                root.error = null;
                if (typeof msg.duration === "number" && msg.duration > 0)
                    root.durationMs = msg.duration * 1000;
                root.recordSourceHistory(root.current?.videoId || "");
                root.resumeEpisode();
            } else if (ev === "sourcePlayed") {
                root.recordSourcePlayCount(String(msg.videoId || ""));
            } else if (ev === "advanced") {
                if (typeof msg.index === "number" && msg.index >= 0) {
                    if (msg.index === queueModel.count && msg.track && msg.track.videoId) {
                        const norm = root.normalizeTrack(msg.track, root.current?.source || "", "", "");
                        if (norm) {
                            queueModel.append(norm);
                            root.markRecommendation(norm.uid);
                            root.bumpQueueVersion();
                        }
                    }
                    if (msg.index < queueModel.count) {
                        const serial = root.queueSerial;
                        const advIdx = msg.index;
                        root.applyCurrentFromQueue(advIdx);
                        const advVid = root.current?.videoId || "";
                        root.state = "loading";
                        Qt.callLater(() => root.maybeSlideWindowForIndex(serial, advIdx, advVid));
                    }
                }
            } else if (ev === "rewindowRequested") {
                const reqIdx = typeof msg.index === "number" ? msg.index : -1;
                const reqVid = String(msg.videoId || "");
                const reqTarget = typeof msg.targetGlobalIndex === "number" ? msg.targetGlobalIndex : -1;
                const curRow = (root.currentIndex >= 0 && root.currentIndex < queueModel.count)
                    ? queueModel.get(root.currentIndex) : null;
                if (reqTarget === 0
                        && root.repeatMode === "all"
                        && root.windowHead.length > 0
                        && root.windowTail.length === 0
                        && queueModel.count > 0
                        && reqIdx === root.currentIndex
                        && reqIdx === queueModel.count - 1
                        && reqVid.length > 0
                        && root.current?.videoId === reqVid
                        && curRow?.videoId === reqVid) {
                    root.rewindowAndPlay(0);
                }
            } else if (ev === "stoppedAfter") {
                // "Stop at the end of this track": the next one waits, ready to play.
                MusicStore.sleepAtTrackEnd = false;
                if (msg.waiting && msg.index >= 0 && msg.index < queueModel.count) {
                    root.applyCurrentFromQueue(msg.index);
                    root.pendingRestoreSelect = true;
                    root.pendingRestorePosMs = 0;
                    root.state = "paused";
                } else {
                    root.state = "idle";
                    root.positionMs = root.durationMs;
                }
                MusicStore.toast(Translation.tr("Stopped at the end of the track"), "bedtime", "info", "", null);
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

    Connections {
        target: MusicMix.playback
        function onActiveChanged() { feedSoon.restart(); }
        function onStatusUpdated(posMs, durMs, idx, inTransition, transitionProgress) {
            if (!MusicMix.playback.active) return;
            if (root.state === "loading") root.state = "playing";
            if (idx !== root.currentIndex) {
                // What sounds is what shows.
                if (MusicMix.playback.loadingTrack) return;
                root.applyCurrentFromQueue(idx);
                root._clearSeekGuard();
            }
            if (durMs > 0) root.durationMs = durMs;
            if (root._acceptStatusPosition(posMs))
                root.positionMs = posMs;
        }
        function onTrackChanged(idx, videoId, posMs, durMs) {
            if (!MusicMix.playback.active) return;
            if (idx < 0 || idx >= queueModel.count || queueModel.get(idx).videoId !== videoId) return;
            if (root.currentIndex !== idx) root.applyCurrentFromQueue(idx);
            const serial = root.queueSerial;
            Qt.callLater(() => {
                if (MusicMix.playback.active) root.maybeSlideWindowForIndex(serial, idx, videoId);
            });
            if (durMs > 0) root.durationMs = durMs;
            root._clearSeekGuard();
            root.positionMs = Math.max(0, posMs);
            if (root.state !== "paused") root.state = "playing";
        }
        function onPlaybackEnded() {
            if (!MusicMix.playback.active) return;
            root._clearSeekGuard();
            if (MusicStore.sleepAtTrackEnd) {
                MusicStore.sleepAtTrackEnd = false;
                if (root.currentIndex + 1 < queueModel.count) {
                    root.applyCurrentFromQueue(root.currentIndex + 1);
                    root.restoreNormalQueue(0, true);
                    return;
                }
            } else if (root.repeatMode === "one" || root.repeatMode === "all" || root.windowTail.length) {
                const pid = MusicMix.playback.activePlaylistId;
                if (root.repeatMode === "one") root.startMix(pid, root.currentIndex, 0, false);
                else {
                    root.rewindowAndPlay(root.windowTail.length ? root.windowHead.length + queueModel.count : 0);
                }
                return;
            }
            root.restoreNormalQueue(root.durationMs, true);
            root.state = "idle";
            root.positionMs = root.durationMs;
        }
        function onPlaybackError(detail) {
            root._clearSeekGuard();
            if (MusicMix.playback.active || detail === "mix_daemon_exited") {
                root.restoreNormalQueue(root.positionMs, root.state === "paused");
                return;
            }
            root.state = "error";
            root.error = { kind: "playback_failed", message: detail };
            root.playbackFailed(root.current?.title ?? "", detail);
        }
    }

    // Keep MPRIS in sync when minimized, at a lower polling frequency.
    Timer {
        interval: root.windowVisible ? 500 : 2000
        repeat: true
        running: root.state === "playing" && !MusicMix.playback.active && (root.windowVisible || MusicMpris.live) && MusicStore.backend.fake.length === 0
        onTriggered: {
            MusicStore.backend.status(res => {
                if (MusicMix.playback.active || !res.ok || !res.data || root.state !== "playing") return;
                if (!res.data.videoId) return;
                if (res.data.videoId !== root.current?.videoId) {
                    // Autoplay may append a recommendation beyond the user-selected list.
                    if (res.data.index !== queueModel.count) return;
                    const recSource = (res.data.track && res.data.track.videoId) ? res.data.track : res.data;
                    const norm = root.normalizeTrack(recSource, root.current?.source || "", "", "");
                    if (!norm) return;
                    queueModel.append(norm);
                    root.markRecommendation(norm.uid);
                    root.bumpQueueVersion();
                    root.applyCurrentFromQueue(res.data.index);
                }
                if (typeof res.data.lineIndex === "number") root.lineIndex = res.data.lineIndex;
                if (typeof res.data.position === "number") {
                    const incomingMs = res.data.position * 1000;
                    if (root._acceptStatusPosition(incomingMs))
                        root.positionMs = incomingMs;
                }
                if (typeof res.data.duration === "number" && res.data.duration > 0)
                    root.durationMs = res.data.duration * 1000;
                if (typeof res.data.paused === "boolean")
                    root.state = res.data.paused ? "paused" : "playing";
            });
        }
    }
}
