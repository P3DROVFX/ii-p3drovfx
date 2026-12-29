pragma ComponentBehavior: Bound
import QtQml
import "../MusicMixLogic.js" as MixLogic

QtObject {
    id: root
    required property var backend

    property int analysisVersion: 0
    property var analysisMap: ({})
    property int progressVersion: 0
    property var analysisProgress: ({})
    property int errorVersion: 0
    property var analysisErrors: ({})

    function receive(msg): void {
        if (msg.event === "analysisReady") {
            const vid = String(msg.videoId || "");
            if (vid && msg.summary) {
                const next = Object.assign({}, root.analysisMap);
                const before = next[vid];
                next[vid] = msg.summary;
                if (before) root.forgetPlans();
                root.analysisMap = next;
                root.analysisVersion++;
                if (root.analysisErrors[vid]) {
                    const errs = Object.assign({}, root.analysisErrors);
                    delete errs[vid];
                    root.analysisErrors = errs;
                    root.errorVersion++;
                }
            }
        } else if (msg.event === "analysisFailed" || msg.event === "analysisError") {
            const vid = String(msg.videoId || "");
            if (vid) {
                const errs = Object.assign({}, root.analysisErrors);
                errs[vid] = String(msg.error || msg.message || "analysis_failed");
                root.analysisErrors = errs;
                root.errorVersion++;
            }
        } else if (msg.event === "analysisProgress") {
            const pid = String(msg.playlistId || "");
            if (pid) {
                const next = Object.assign({}, root.analysisProgress);
                next[pid] = {
                    done: Number(msg.done || 0),
                    total: Number(msg.total || 0),
                    active: !!msg.active
                };
                root.analysisProgress = next;
                root.progressVersion++;
            }
        }
    }

    function disconnectBackend(): void {
        root.analysisProgress = {};
        root.progressVersion++;
    }

    function analysisOf(videoId: string): var {
        void root.analysisVersion;
        if (!videoId) return null;
        return root.analysisMap[videoId] || null;
    }

    // ── What the automatic mixer will do between two songs ──
    property var plans: ({})
    property int plansVersion: 0
    property var _wantedPlans: ({})
    property int _plansTicket: 0

    function planOf(fromId: string, toId: string): var {
        void root.plansVersion;
        const key = fromId + "->" + toId;
        const plan = root.plans[key];
        if (plan) return plan;
        if (root.analysisOf(fromId) && root.analysisOf(toId) && !root._wantedPlans[key]) {
            root._wantedPlans[key] = [fromId, toId];
            Qt.callLater(root._askPlans);
        }
        return null;
    }
    function _askPlans(): void {
        const pairs = Object.values(root._wantedPlans).filter(p => Array.isArray(p)).slice(0, 200);
        if (pairs.length === 0 || !root.backend.available) return;
        for (const p of pairs) root._wantedPlans[p[0] + "->" + p[1]] = true;
        const ticket = root._plansTicket;
        root.backend.request({ op: "autoPlans", pairs: pairs }, res => {
            if (ticket !== root._plansTicket) return;
            for (const p of pairs) delete root._wantedPlans[p[0] + "->" + p[1]];
            if (!res.ok || !res.data?.plans) return;
            root.plans = Object.assign({}, root.plans, res.data.plans);
            root.plansVersion++;
        });
    }
    // Which of these songs, among the ones analyzed before, go well after this one. Best first.
    function compatible(videoId: string, ids, limit: int, cb): void {
        if (!root.backend.available) { cb([]); return; }
        root.backend.request({ op: "compatible", videoId: videoId, ids: ids, limit: limit, most: MixLogic.GOOD_PAIR }, res => {
            const songs = res.ok ? Array.from(res.data?.songs || []) : [];
            if (songs.length > 0) {
                const next = Object.assign({}, root.analysisMap);
                for (const song of songs) next[song.videoId] = song;
                root.analysisMap = next;
                root.analysisVersion++;
            }
            cb(songs.map(s => String(s.videoId)));
        });
    }
    function forgetPlans(): void {
        ++root._plansTicket;
        root._wantedPlans = ({});
        root.plans = ({});
        root.plansVersion++;
    }

    function progressOf(playlistId: string): var {
        void root.progressVersion;
        if (!playlistId) return null;
        return root.analysisProgress[playlistId] || null;
    }

    function analyzePlaylist(playlistId: string, tracks): void {
        if (!root.backend.available || !playlistId || !Array.isArray(tracks) || tracks.length === 0) return;
        const payload = tracks.map(t => ({
            videoId: String(t?.videoId || ""),
            localPath: t?.localPath || t?.path || ""
        })).filter(t => t.videoId.length > 0);
        if (payload.length === 0) return;
        root.backend.request({ op: "analyzePlaylist", playlistId: playlistId, tracks: payload }, res => {
            if (!res.ok || !res.data || !res.data.cached) return;
            const cached = res.data.cached;
            const keys = Object.keys(cached);
            if (keys.length === 0) return;
            const next = Object.assign({}, root.analysisMap);
            for (const k of keys) next[k] = cached[k];
            root.analysisMap = next;
            root.analysisVersion++;
        });
    }
    function errorOf(videoId: string): string {
        void root.errorVersion;
        if (!videoId) return "";
        return root.analysisErrors[videoId] || "";
    }

    function retryTrack(playlistId: string, track): void {
        if (!playlistId || !track?.videoId) return;
        const vid = String(track.videoId);
        if (root.analysisErrors[vid]) {
            const errs = Object.assign({}, root.analysisErrors);
            delete errs[vid];
            root.analysisErrors = errs;
            root.errorVersion++;
        }
        root.analyzePlaylist(playlistId, [track]);
    }

    function overrideTrackBpm(videoId: string, localPath: string, newBpm: real, cb): void {
        if (!videoId || !(newBpm > 0)) return;
        const clamped = Math.round(Math.max(45, Math.min(220, Number(newBpm))) * 10) / 10;
        root.backend.request({
            op: "overrideBpm",
            videoId: videoId,
            localPath: localPath || "",
            bpm: clamped
        }, cb);
    }
}
