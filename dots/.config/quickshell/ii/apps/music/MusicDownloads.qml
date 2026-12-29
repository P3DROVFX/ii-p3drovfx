pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services
import qs.music

// Direct download manager for ii Music (single songs, albums, and playlists).
// Reads options schema from scripts/ytmusic/download_options.json (single source of truth
// shared with download_music.py and Settings), reads preferences from Config.options.musicApp.downloads,
// and reuses shell MediaDownloaderService network options (proxy, rateLimit, extraArgs).
Singleton {
    id: root

    readonly property string defaultPath: FileUtils.trimFileProtocol(`${Directories.home}/Music/ii-music`)
    readonly property string toastGroup: "music-download"
    // Its own group: the progress notices replace one another and would hide it at once.
    readonly property string noticeGroup: "music-download-notice"
    readonly property int maxCollectionPages: 25
    readonly property int maxCollectionTracks: 1000
    readonly property string schemaPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/ytmusic/download_options.json`)
    readonly property string historyPath: FileUtils.trimFileProtocol(`${Directories.appsState}/music-downloads-history.json`)
    readonly property int maxHistoryEntries: 200

    readonly property FileView schemaFile: FileView {
        id: schemaFile
        path: root.schemaPath
        blockLoading: true
        printErrors: false
    }

    readonly property var schema: {
        try {
            const parsed = JSON.parse(schemaFile.text());
            if (parsed && parsed.defaults && Array.isArray(parsed.audioFormats) && Array.isArray(parsed.videoResolutions))
                return parsed;
        } catch (_) {}
        return {
            defaults: {
                configured: false,
                mediaType: "audio",
                audioFormat: "mp3",
                audioBitrate: 320,
                videoResolution: 720,
                organization: "subfolder",
                writeM3u: false,
                embedMetadata: true,
                embedCoverArt: true,
                embedLyrics: true
            },
            mediaTypes: [{ id: "audio", label: "Audio only", icon: "audiotrack" }, { id: "video", label: "Video (MP4)", icon: "movie" }],
            audioFormats: [{ id: "mp3", label: "MP3", lossy: true, vbrBytesPerSec: 30625 }],
            audioBitrates: [{ value: 0, label: "Best" }, { value: 320, label: "320 kbps" }, { value: 192, label: "192 kbps" }, { value: 128, label: "128 kbps" }],
            videoResolutions: [{ value: 720, label: "720p", bytesPerSec: 250000 }],
            organizations: [{ id: "subfolder", label: "Subfolder per collection", icon: "create_new_folder" }, { id: "flat", label: "Flat folder", icon: "folder" }],
            lowSpaceReserveBytes: 200 * 1024 * 1024,
            minFreeBytes: 10 * 1024 * 1024,
            defaultTrackSeconds: 210
        };
    }

    readonly property var defaults: root.schema.defaults
    readonly property var mediaTypeOptions: root.schema.mediaTypes
    readonly property var audioFormatOptions: root.schema.audioFormats
    readonly property var audioBitrateOptions: root.schema.audioBitrates
    readonly property var videoResolutionOptions: root.schema.videoResolutions
    readonly property var organizationOptions: root.schema.organizations
    readonly property real lowSpaceReserveBytes: Number(root.schema.lowSpaceReserveBytes || 200 * 1024 * 1024)
    readonly property real defaultTrackSeconds: Number(root.schema.defaultTrackSeconds || 210)

    readonly property var validMediaTypes: root.mediaTypeOptions.map(o => String(o.id))
    readonly property var validAudioFormats: root.audioFormatOptions.map(o => String(o.id))
    readonly property var validBitrates: root.audioBitrateOptions.map(o => Number(o.value))
    readonly property var validVideoResolutions: root.videoResolutionOptions.map(o => Number(o.value))
    readonly property var validOrganizations: root.organizationOptions.map(o => String(o.id))

    property int _prefsRev: 0
    Connections {
        target: Config
        function onOptionsChanged() { root._prefsRev++; }
    }
    readonly property var rawPrefs: {
        void root._prefsRev;
        return Object.assign({}, Config.options?.musicApp?.downloads ?? ({}));
    }
    readonly property var networkPrefs: {
        void root._prefsRev;
        const md = Config.options?.mediaDownloader ?? ({});
        return {
            proxy: String(md.proxy || "").trim(),
            rateLimit: Math.max(0, Number(md.rateLimit || 0) || 0),
            extraArgs: String(md.extraArgs || "").trim()
        };
    }

    readonly property bool configured: rawPrefs.configured === undefined ? Boolean(defaults.configured) : Boolean(rawPrefs.configured)
    readonly property string path: String(rawPrefs.path || "").trim() || defaultPath
    readonly property string mediaType: validMediaTypes.includes(rawPrefs.mediaType) ? rawPrefs.mediaType : defaults.mediaType
    readonly property string audioFormat: validAudioFormats.includes(rawPrefs.audioFormat) ? rawPrefs.audioFormat : defaults.audioFormat
    readonly property int audioBitrate: validBitrates.includes(Number(rawPrefs.audioBitrate)) ? Number(rawPrefs.audioBitrate) : Number(defaults.audioBitrate)
    readonly property int videoResolution: rawPrefs.videoResolution !== undefined && validVideoResolutions.includes(Number(rawPrefs.videoResolution))
        ? Number(rawPrefs.videoResolution) : Number(defaults.videoResolution)
    readonly property string organization: validOrganizations.includes(rawPrefs.organization) ? rawPrefs.organization : defaults.organization
    readonly property bool writeM3u: rawPrefs.writeM3u === undefined ? Boolean(defaults.writeM3u) : Boolean(rawPrefs.writeM3u)
    readonly property bool embedMetadata: rawPrefs.embedMetadata === undefined ? Boolean(defaults.embedMetadata) : Boolean(rawPrefs.embedMetadata)
    readonly property bool embedCoverArt: rawPrefs.embedCoverArt === undefined ? Boolean(defaults.embedCoverArt) : Boolean(rawPrefs.embedCoverArt)
    readonly property bool embedLyrics: rawPrefs.embedLyrics === undefined ? Boolean(defaults.embedLyrics) : Boolean(rawPrefs.embedLyrics)

    property var pendingSetupItem: null
    property var pendingSetupTracks: null
    property int _setupSeq: 0
    property var jobQueue: []
    property var activeJob: null
    property bool resolving: false
    property bool isDownloading: false
    property int currentIndex: 0
    property int totalTracks: 0
    property int trackPercent: 0
    property string currentTrackTitle: ""
    property string lastTargetDir: ""
    property real lastEstimatedBytes: 0
    property real lastFreeBytes: -1
    property string lastSpaceStatus: "unknown"
    property int _jobSeq: 0

    // Internal tracking for the running worker process
    property string _activeTargetDir: ""
    property int _activeDownloaded: 0
    property int _activeSkipped: 0
    property int _activeFailed: 0
    property real _activeTotalBytes: 0
    property bool _activeCancelled: false
    property bool _activeGotTerminalEvent: false
    property bool _activeHistoryRecorded: false
    property string _activePayload: ""
    property bool _shuttingDown: false

    // FIFO disk probe queue so rapid download requests never overwrite each other.
    property var _diskCallback: null
    property var _diskQueue: []

    readonly property bool busy: resolving || isDownloading
    readonly property int queuedCount: jobQueue.length
    readonly property int activeCount: (isDownloading ? 1 : 0) + jobQueue.length

    property var history: []
    property string _pendingHistoryJson: ""

    signal setupRequested(var item, var prefs, var initialTracks, bool resolvingTracks)
    signal setupTracksReady(var tracks, bool failed)
    signal downloadFinished()

    function openPanel(): void {
        MusicNav.go("history", { tab: "downloads" });
    }

    function _loadHistoryText(raw: string): void {
        if (!raw || !raw.trim()) {
            root.history = [];
            return;
        }
        try {
            const parsed = JSON.parse(raw);
            if (Array.isArray(parsed))
                root.history = parsed.slice(0, root.maxHistoryEntries);
        } catch (_) {}
    }

    function _saveHistory(syncDirect): void {
        const json = JSON.stringify(root.history.slice(0, root.maxHistoryEntries), null, 2) + "\n";
        root._pendingHistoryJson = json;
        if (syncDirect) {
            // Best-effort synchronous write during shutdown / Qt.quit().
            historyFile.setText(json);
            root._pendingHistoryJson = "";
            return;
        }
        if (!historyDirProc.running)
            historyDirProc.running = true;
    }

    function _recordHistory(job, status, downloaded, skipped, failed, total, bytes, targetDir, error, syncDirect): void {
        if (!job) return;
        const fmt = job.prefs?.mediaType === "video"
            ? (Number(job.prefs?.videoResolution) > 0 ? "MP4 " + Number(job.prefs.videoResolution) + "p" : "MP4")
            : String(job.prefs?.audioFormat || "mp3").toUpperCase();
        const entry = {
            id: job.id || Date.now(),
            kind: String(job.kind || "song"),
            title: String(job.title || ""),
            status: String(status || "done"),
            downloaded: Number(downloaded || 0),
            skipped: Number(skipped || 0),
            failed: Number(failed || 0),
            total: Number(total || (job.tracks ? job.tracks.length : 1)),
            bytes: Number(bytes || 0),
            targetDir: String(targetDir || root._activeTargetDir || root.path),
            format: fmt,
            error: String(error || ""),
            at: Date.now()
        };
        root.history = [entry].concat(root.history).slice(0, root.maxHistoryEntries);
        root._saveHistory(Boolean(syncDirect));
    }

    function clearHistory(): void {
        root.history = [];
        root._saveHistory(false);
    }

    readonly property FileView historyFile: FileView {
        id: historyFile
        path: root.historyPath
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
        onLoaded: root._loadHistoryText(text())
        onLoadFailed: root.history = []
    }

    readonly property Process historyDirProc: Process {
        id: historyDirProc
        command: ["sh", "-c", 'exec 9>&-; mkdir -p -- "$1"', "sh", FileUtils.trimFileProtocol(Directories.appsState)]
        onExited: code => {
            if (code === 0 && root._pendingHistoryJson.length > 0) {
                historyFile.setText(root._pendingHistoryJson);
                root._pendingHistoryJson = "";
            }
        }
    }

    Component.onCompleted: root._loadHistoryText(historyFile.text())

    function isLossyFormat(formatId): bool {
        const entry = root.audioFormatOptions.find(o => String(o.id) === String(formatId));
        return entry ? Boolean(entry.lossy) : false;
    }

    function formatLabel(optionsList, targetValue, valueKey): string {
        const key = valueKey || "id";
        const found = (optionsList || []).find(o => String(o[key]) === String(targetValue));
        return found ? Translation.tr(String(found.label)) : String(targetValue);
    }

    function currentPrefs() {
        return {
            configured: root.configured,
            path: root.path,
            mediaType: root.mediaType,
            audioFormat: root.audioFormat,
            audioBitrate: root.audioBitrate,
            videoResolution: root.videoResolution,
            organization: root.organization,
            writeM3u: root.writeM3u,
            embedMetadata: root.embedMetadata,
            embedCoverArt: root.embedCoverArt,
            embedLyrics: root.embedLyrics
        };
    }

    function _sanitizePrefValue(key: string, value) {
        switch (key) {
        case "configured":
        case "writeM3u":
        case "embedMetadata":
        case "embedCoverArt":
        case "embedLyrics":
            return Boolean(value);
        case "path":
            return String(value || "").trim() || root.defaultPath;
        case "mediaType":
            return root.validMediaTypes.includes(value) ? value : root.defaults.mediaType;
        case "audioFormat":
            return root.validAudioFormats.includes(value) ? value : root.defaults.audioFormat;
        case "audioBitrate":
            return root.validBitrates.includes(Number(value)) ? Number(value) : Number(root.defaults.audioBitrate);
        case "videoResolution":
            return root.validVideoResolutions.includes(Number(value)) ? Number(value) : Number(root.defaults.videoResolution);
        case "organization":
            return root.validOrganizations.includes(value) ? value : root.defaults.organization;
        default:
            return undefined;
        }
    }

    function savePreferences(prefs): void {
        if (!prefs || typeof Config.setShellOption !== "function")
            return;
        const keys = ["configured", "path", "mediaType", "audioFormat", "audioBitrate", "videoResolution", "organization", "writeM3u", "embedMetadata", "embedCoverArt", "embedLyrics"];
        for (let i = 0; i < keys.length; i++) {
            const key = keys[i];
            const clean = root._sanitizePrefValue(key, prefs[key]);
            if (clean !== undefined)
                Config.setShellOption("musicApp.downloads." + key, clean);
        }
    }

    function setPreference(key: string, value): void {
        if (typeof Config.setShellOption !== "function")
            return;
        const clean = root._sanitizePrefValue(key, value);
        if (clean === undefined)
            return;
        Config.setShellOption("musicApp.downloads." + key, clean);
    }

    function isOnlineVideoId(id): bool {
        const s = String(id || "").trim();
        return /^[A-Za-z0-9_-]{11}$/.test(s);
    }

    function canDownloadTrack(item): bool {
        if (!item) return false;
        const vid = String(item.videoId || "").trim();
        return isOnlineVideoId(vid) && MusicSources.sourceKindOf(vid) === "online";
    }

    function canDownloadCollection(item): bool {
        if (!item || item.videoId) return false;
        const id = String(item.browseId || item.playlistId || item.id || "").trim();
        if (!id) return false;
        if (id.startsWith("local:") || id.startsWith("jf-") || id.startsWith("pl:") || id.startsWith("m3u:"))
            return false;
        if (!MusicSources.online)
            return false;
        if (item.type === "album" && !!item.browseId)
            return true;
        if (item.type === "playlist" && !!(item.playlistId || item.id))
            return true;
        return !!item.playlistId && item.type !== "artist" && item.type !== "podcast";
    }

    function formatBytes(bytes): string {
        const b = Number(bytes);
        if (!isFinite(b) || b <= 0) return "0 B";
        const units = ["B", "KB", "MB", "GB", "TB"];
        let val = b;
        let idx = 0;
        while (val >= 1024 && idx < units.length - 1) {
            val /= 1024;
            idx++;
        }
        if (idx === 0) return Math.round(val) + " B";
        const decimals = val >= 100 || idx === 1 ? 0 : (val >= 10 ? 1 : 2);
        return val.toFixed(decimals) + " " + units[idx];
    }

    function trackDurationSeconds(track): real {
        if (!track) return 0;
        if (typeof track.duration === "number" && track.duration > 0)
            return track.duration;
        if (typeof track.durationSeconds === "number" && track.durationSeconds > 0)
            return track.durationSeconds;
        if (typeof track.durationMs === "number" && track.durationMs > 0)
            return track.durationMs / 1000;
        if (typeof track.duration === "string" && track.duration.indexOf(":") >= 0) {
            const parts = track.duration.trim().split(":").map(Number);
            if (parts.every(n => isFinite(n) && n >= 0)) {
                let sec = 0;
                for (let i = 0; i < parts.length; i++)
                    sec = sec * 60 + parts[i];
                return sec;
            }
        }
        return 0;
    }

    function estimateTrackBytes(track, prefs): real {
        const p = prefs || root.currentPrefs();
        const mediaType = p.mediaType === "video" ? "video" : "audio";
        const audioFormat = String(p.audioFormat || root.defaults.audioFormat);
        const audioBitrate = Number(p.audioBitrate ?? root.defaults.audioBitrate);
        const videoResolution = Number(p.videoResolution ?? root.defaults.videoResolution);
        const embedCover = p.embedCoverArt === undefined ? true : Boolean(p.embedCoverArt);
        const dur = root.trackDurationSeconds(track);
        const seconds = dur > 0 ? dur : root.defaultTrackSeconds;

        let bytesPerSec = 40000;
        let margin = 1.02;
        if (mediaType === "video") {
            const resEntry = root.videoResolutionOptions.find(o => Number(o.value) === videoResolution)
                || root.videoResolutionOptions.find(o => Number(o.value) === Number(root.defaults.videoResolution));
            bytesPerSec = Number(resEntry?.bytesPerSec || 250000);
            margin = 1.15;
        } else {
            const fmtEntry = root.audioFormatOptions.find(o => String(o.id) === audioFormat);
            if (fmtEntry && !fmtEntry.lossy) {
                bytesPerSec = Number(fmtEntry.bytesPerSec || 20000);
                margin = 1.08;
            } else if (audioBitrate > 0) {
                bytesPerSec = (audioBitrate * 1000) / 8;
                margin = 1.02;
            } else {
                bytesPerSec = Number(fmtEntry?.vbrBytesPerSec || 24000);
                margin = 1.08;
            }
        }
        const overhead = embedCover ? 262144 : 16384;
        return Math.round((seconds * bytesPerSec + overhead) * margin);
    }

    function estimateTracks(tracks, prefs) {
        const list = Array.isArray(tracks) ? tracks : [];
        let totalBytes = 0;
        let totalSeconds = 0;
        let unknownCount = 0;
        for (let i = 0; i < list.length; i++) {
            const d = root.trackDurationSeconds(list[i]);
            if (d > 0) totalSeconds += d;
            else {
                totalSeconds += root.defaultTrackSeconds;
                unknownCount++;
            }
            totalBytes += root.estimateTrackBytes(list[i], prefs);
        }
        return {
            bytes: totalBytes,
            trackCount: list.length,
            totalSeconds: totalSeconds,
            unknownCount: unknownCount,
            hasUnknownDuration: unknownCount > 0
        };
    }

    function spaceStatus(estimatedBytes, freeBytes): string {
        const est = Number(estimatedBytes);
        const free = Number(freeBytes);
        if (!isFinite(free) || free < 0) return "unknown";
        if (est > free) return "insufficient";
        if (free - est < root.lowSpaceReserveBytes) return "low";
        return "ok";
    }

    function probeDisk(dirPath, cb): void {
        const target = String(dirPath || root.path).trim() || root.defaultPath;
        const callback = typeof cb === "function" ? cb : null;
        if (diskProc.running) {
            root._diskQueue = root._diskQueue.concat([{ path: target, cb: callback }]);
            return;
        }
        root._diskCallback = callback;
        diskProc.command = ["sh", "-c", 'exec 9>&-; exec python3 "$1" "$2"', "sh", Directories.scriptPath + "/ytmusic/disk_space.py", target];
        diskProc.running = true;
    }

    function requestDownload(item): void {
        if (!canDownloadTrack(item) && !canDownloadCollection(item)) {
            MusicStore.toast(Translation.tr("This item cannot be downloaded."), "error", "error", "", null, root.toastGroup);
            return;
        }
        if (!root.configured) {
            root._openSetupDialog(item, root.currentPrefs(), null);
            return;
        }
        root._enqueueItem(item, null, false);
    }

    function _openSetupDialog(item, prefs, knownTracks): void {
        const seq = ++root._setupSeq;
        root.pendingSetupItem = item;
        const isTrack = canDownloadTrack(item);
        const initialTracks = isTrack ? [item] : (Array.isArray(knownTracks) ? knownTracks : []);
        const needResolve = !isTrack && initialTracks.length === 0;
        root.pendingSetupTracks = needResolve ? null : initialTracks;
        root.setupRequested(item, prefs || root.currentPrefs(), initialTracks, needResolve);
        if (!needResolve)
            return;
        const kind = item.type === "album" ? "album" : "playlist";
        const collectionId = String(kind === "album" ? item.browseId : (item.playlistId || item.id || "")).trim();
        const title = String(item.title || (kind === "album" ? Translation.tr("Album") : Translation.tr("Playlist"))).trim();
        root._fetchAllTracks(kind, collectionId, title, "", [], 0, (tracks, partial, capped) => {
            if (seq !== root._setupSeq)
                return;
            root.pendingSetupTracks = Array.isArray(tracks) ? tracks : [];
            if (partial) {
                MusicStore.toast(
                    Translation.tr("Only loaded %1 songs from “%2” (some pages failed)").arg(root.pendingSetupTracks.length).arg(title),
                    "warning", "info", "", null, root.noticeGroup
                );
            } else if (capped) {
                MusicStore.toast(
                    Translation.tr("Only loaded the first %1 songs from “%2”").arg(root.pendingSetupTracks.length).arg(title),
                    "warning", "info", "", null, root.noticeGroup
                );
            }
            root.setupTracksReady(root.pendingSetupTracks, false);
        }, true, () => {
            if (seq !== root._setupSeq)
                return;
            root.pendingSetupTracks = [];
            root.setupTracksReady([], true);
        });
    }

    function confirmSetup(prefs): void {
        const item = root.pendingSetupItem;
        const knownTracks = root.pendingSetupTracks;
        root._setupSeq++;
        root.pendingSetupItem = null;
        root.pendingSetupTracks = null;
        root.savePreferences(Object.assign({}, prefs, { configured: true }));
        if (item)
            root._enqueueItem(item, knownTracks, true);
    }

    function cancelSetup(): void {
        root._setupSeq++;
        root.pendingSetupItem = null;
        root.pendingSetupTracks = null;
    }

    function openFolder(dirPath): void {
        const target = String(dirPath || root.lastTargetDir || root.path).trim();
        if (!target) return;
        Quickshell.execDetached(["sh", "-c", 'exec 9>&-; mkdir -p -- "$1" && xdg-open "$1"', "sh", target]);
    }

    // Cancels only the active download; queued jobs continue next.
    function cancelCurrent(): void {
        if (worker.running) {
            root._activeCancelled = true;
            worker.signal(2); // SIGINT -> worker cleans up temp dir and emits cancelled
        } else if (root.activeJob) {
            const job = root.activeJob;
            root.activeJob = null;
            root.isDownloading = false;
            if (!root._activeHistoryRecorded) {
                root._activeHistoryRecorded = true;
                root._recordHistory(job, "cancelled", root._activeDownloaded, root._activeSkipped, root._activeFailed, root.totalTracks, root._activeTotalBytes, root._activeTargetDir, "", false);
            }
            Qt.callLater(() => root._startNextIfQueued());
        }
    }

    function clearQueue(): void {
        if (root.jobQueue.length === 0) return;
        root.jobQueue = [];
        MusicStore.toast(Translation.tr("Download queue cleared"), "clear_all", "info", "", null, root.toastGroup);
    }

    function cancelAll(): void {
        root.jobQueue = [];
        root.cancelCurrent();
    }

    function cancel(): void {
        root.cancelCurrent();
    }

    function shutdown(): void {
        if (root._shuttingDown) return;
        root._shuttingDown = true;
        root._diskQueue = [];
        root.jobQueue = [];
        const job = root.activeJob;
        if (job && !root._activeGotTerminalEvent && !root._activeHistoryRecorded) {
            root._activeCancelled = true;
            root._activeHistoryRecorded = true;
            root._recordHistory(
                job, "cancelled",
                root._activeDownloaded, root._activeSkipped, root._activeFailed,
                root.totalTracks, root._activeTotalBytes, root._activeTargetDir, "", true
            );
            if (root._activeDownloaded > 0)
                root.downloadFinished();
        }
        if (worker.running) {
            root._activeCancelled = true;
            worker.signal(2);
        }
    }

    function _trackPayload(item, index, total, fallbackAlbum) {
        const artists = Array.isArray(item.artists)
            ? item.artists.map(a => typeof a === "string" ? a : (a?.name || "")).filter(Boolean).join(", ")
            : "";
        const artistText = String(item.artistsText || artists || item.artist || "").trim();
        const albumName = typeof item.album === "string"
            ? item.album
            : String(item.album?.name || fallbackAlbum || "").trim();
        return {
            videoId: String(item.videoId || "").trim(),
            title: String(item.title || "").trim(),
            artist: artistText,
            album: albumName,
            duration: Math.round(root.trackDurationSeconds(item)),
            trackNumber: index + 1,
            totalTracks: total
        };
    }

    function _checkSpaceAndEnqueue(item, kind, title, tracks, prefs, skipLowPrompt): void {
        const est = root.estimateTracks(tracks, prefs);
        root.probeDisk(prefs.path, disk => {
            const freeBytes = disk?.ok ? Number(disk.freeBytes) : -1;
            const status = root.spaceStatus(est.bytes, freeBytes);
            root.lastEstimatedBytes = est.bytes;
            root.lastFreeBytes = freeBytes;
            root.lastSpaceStatus = status;

            const pushNow = () => {
                const payloadTracks = tracks.map((t, idx) => root._trackPayload(t, idx, tracks.length, kind === "album" ? title : ""));
                root._pushJob({
                    id: ++root._jobSeq,
                    kind: kind,
                    title: title,
                    tracks: payloadTracks,
                    prefs: prefs,
                    network: Object.assign({}, root.networkPrefs),
                    estimatedBytes: est.bytes,
                    freeBytes: freeBytes
                });
            };

            if (status === "insufficient") {
                const shortBy = Math.max(0, est.bytes - freeBytes);
                MusicStore.confirm({
                    icon: "sd_storage",
                    danger: true,
                    title: Translation.tr("Not enough storage space"),
                    body: Translation.tr("Downloading “%1” needs about %2, but only %3 is available. Free up space, lower the quality, or choose another folder.")
                        .arg(title)
                        .arg(root.formatBytes(est.bytes))
                        .arg(root.formatBytes(freeBytes)),
                    extraText: Translation.tr("Need about %1 more · %2").arg(root.formatBytes(shortBy)).arg(prefs.path),
                    action: Translation.tr("Change settings"),
                    actionIcon: "tune",
                    run: () => root._openSetupDialog(item, prefs, kind === "song" ? null : tracks)
                });
                return;
            }
            if (status === "low" && !skipLowPrompt) {
                const remaining = Math.max(0, freeBytes - est.bytes);
                MusicStore.confirm({
                    icon: "warning",
                    danger: false,
                    title: Translation.tr("Low storage space"),
                    body: Translation.tr("Downloading “%1” needs about %2 out of %3 available, leaving roughly %4 free. Continue anyway?")
                        .arg(title)
                        .arg(root.formatBytes(est.bytes))
                        .arg(root.formatBytes(freeBytes))
                        .arg(root.formatBytes(remaining)),
                    action: Translation.tr("Download anyway"),
                    actionIcon: "download",
                    run: pushNow
                });
                return;
            }
            pushNow();
        });
    }

    function _enqueueItem(item, knownTracks, skipLowPrompt): void {
        const prefsSnapshot = root.currentPrefs();
        if (canDownloadTrack(item)) {
            const title = String(item.title || item.videoId).trim();
            root._checkSpaceAndEnqueue(item, "song", title, [item], prefsSnapshot, Boolean(skipLowPrompt));
            return;
        }

        const kind = item.type === "album" ? "album" : "playlist";
        const collectionId = String(kind === "album" ? item.browseId : (item.playlistId || item.id || "")).trim();
        const title = String(item.title || (kind === "album" ? Translation.tr("Album") : Translation.tr("Playlist"))).trim();
        if (Array.isArray(knownTracks) && knownTracks.length > 0) {
            root._checkSpaceAndEnqueue(item, kind, title, knownTracks, prefsSnapshot, Boolean(skipLowPrompt));
            return;
        }
        root.resolving = true;
        MusicStore.toast(Translation.tr("Preparing download of “%1”…").arg(title), "download", "info", "", null, root.toastGroup);
        root._fetchAllTracks(kind, collectionId, title, "", [], 0, (tracks, partial, capped) => {
            root.resolving = false;
            if (!tracks || tracks.length === 0) {
                MusicStore.toast(
                    Translation.tr("Could not download “%1”: no downloadable songs found").arg(title),
                    "error", "error", "", null, root.toastGroup
                );
                return;
            }
            if (partial) {
                MusicStore.toast(
                    Translation.tr("Could not load the rest of “%1” — downloading %2 songs loaded so far").arg(title).arg(tracks.length),
                    "warning", "info", "", null, root.noticeGroup
                );
            } else if (capped) {
                MusicStore.toast(
                    Translation.tr("“%1” exceeded the download limit — downloading the first %2 songs").arg(title).arg(tracks.length),
                    "warning", "info", "", null, root.noticeGroup
                );
            }
            root._checkSpaceAndEnqueue(item, kind, title, tracks, prefsSnapshot, Boolean(skipLowPrompt));
        }, false, () => {
            root.resolving = false;
        });
    }

    function _fetchAllTracks(kind, collectionId, title, cursor, acc, pageNum, doneCb, silent, failCb): void {
        if (pageNum >= root.maxCollectionPages || acc.length >= root.maxCollectionTracks) {
            doneCb(acc, false, true);
            return;
        }
        MusicStore.backend.browse(kind, { id: collectionId }, "", cursor, result => {
            if (!result?.ok) {
                if (acc.length > 0) {
                    doneCb(acc, true, false);
                } else {
                    if (!silent) {
                        const reason = MusicPlayer.describeError({ kind: result?.error || "" }) || Translation.tr("could not load track list");
                        MusicStore.toast(
                            Translation.tr("Could not download “%1”: %2").arg(title).arg(reason),
                            "error", "error", "", null, root.toastGroup
                        );
                    }
                    if (typeof failCb === "function")
                        failCb();
                }
                return;
            }
            const data = result.data;
            const list = Array.isArray(data) ? data : (data?.tracks || data?.items || []);
            const nextAcc = acc.slice();
            let hitTrackCap = false;
            for (const row of list) {
                if (row && root.isOnlineVideoId(row.videoId) && MusicSources.sourceKindOf(row.videoId) === "online") {
                    if (nextAcc.length >= root.maxCollectionTracks) {
                        hitTrackCap = true;
                        break;
                    }
                    nextAcc.push(row);
                }
            }
            const nextCursor = String(result.cursor || data?.cursor || "").trim();
            const hasMore = data?.hasMore !== false && nextCursor.length > 0 && nextCursor !== cursor;
            if (hitTrackCap) {
                doneCb(nextAcc, false, true);
            } else if (hasMore && pageNum + 1 < root.maxCollectionPages) {
                root._fetchAllTracks(kind, collectionId, title, nextCursor, nextAcc, pageNum + 1, doneCb, silent, failCb);
            } else {
                doneCb(nextAcc, false, hasMore && pageNum + 1 >= root.maxCollectionPages);
            }
        });
    }

    function _pushJob(job): void {
        if (root.activeJob) {
            root.jobQueue = root.jobQueue.concat([job]);
            MusicStore.toast(
                Translation.tr("Queued “%1” for download").arg(job.title),
                "download", "info", "", null, root.toastGroup
            );
            return;
        }
        root._startJob(job);
    }

    function _startJob(job): void {
        root.activeJob = job;
        root.isDownloading = true;
        root.currentIndex = 0;
        root.totalTracks = job.tracks.length;
        root.trackPercent = 0;
        root.currentTrackTitle = job.tracks[0]?.title || job.title;
        root._activeTargetDir = job.prefs.path;
        root._activeDownloaded = 0;
        root._activeSkipped = 0;
        root._activeFailed = 0;
        root._activeTotalBytes = 0;
        root._activeCancelled = false;
        root._activeGotTerminalEvent = false;
        root._activeHistoryRecorded = false;
        root._activePayload = JSON.stringify({
            kind: job.kind,
            title: job.title,
            tracks: job.tracks,
            prefs: job.prefs,
            // Genius is one of the lyrics sources and needs the key of the user.
            network: Object.assign({ geniusKey: KeyringStorage.keyringData?.apiKeys?.genius ?? "" }, job.network || root.networkPrefs)
        }) + "\n";

        const sizeNote = (job.estimatedBytes > 0)
            ? (job.freeBytes >= 0
                ? " (~" + root.formatBytes(job.estimatedBytes) + " · " + Translation.tr("%1 free").arg(root.formatBytes(job.freeBytes)) + ")"
                : " (~" + root.formatBytes(job.estimatedBytes) + ")")
            : "";

        if (job.kind === "song") {
            MusicStore.toast(
                Translation.tr("Downloading “%1”%2…").arg(job.title).arg(sizeNote),
                "downloading", "info",
                Translation.tr("Cancel"), () => root.cancelCurrent(),
                root.toastGroup
            );
        } else {
            MusicStore.toast(
                Translation.tr("Downloading %1 songs from “%2”%3…").arg(job.tracks.length).arg(job.title).arg(sizeNote),
                "downloading", "info",
                Translation.tr("Cancel"), () => root.cancelCurrent(),
                root.toastGroup
            );
        }
        worker.running = true;
    }

    function _startNextIfQueued(): void {
        if (root._shuttingDown || root.jobQueue.length === 0)
            return;
        const nextJob = root.jobQueue[0];
        root.jobQueue = root.jobQueue.slice(1);
        root._startJob(nextJob);
    }

    function _errorLabel(reason: string): string {
        switch (reason) {
        case "age_restricted": return Translation.tr("age-restricted");
        case "unavailable": return Translation.tr("unavailable");
        case "network": return Translation.tr("network error");
        case "no_space": return Translation.tr("not enough disk space");
        case "mkdir_failed": return Translation.tr("cannot create download folder");
        default: return Translation.tr("download failed");
        }
    }

    function _handleEvent(line: string): void {
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (_) {
            return;
        }
        const ev = msg?.event;
        const job = root.activeJob;
        if (!ev || !job) return;

        if (ev === "start") {
            root._activeTargetDir = String(msg.targetDir || root._activeTargetDir);
            root.lastTargetDir = root._activeTargetDir;
            root.totalTracks = Number(msg.total || root.totalTracks);
        } else if (ev === "trackStart") {
            root.currentIndex = Number(msg.index || 0);
            root.totalTracks = Number(msg.total || root.totalTracks);
            root.trackPercent = 0;
            root.currentTrackTitle = String(msg.title || job.title);
            if (job.kind !== "song" && root.totalTracks > 1) {
                MusicStore.toast(
                    Translation.tr("Downloading %1/%2: %3").arg(root.currentIndex + 1).arg(root.totalTracks).arg(root.currentTrackTitle),
                    "downloading", "info",
                    Translation.tr("Cancel"), () => root.cancelCurrent(),
                    root.toastGroup
                );
            }
        } else if (ev === "progress") {
            root.trackPercent = Number(msg.percent || 0);
        } else if (ev === "trackDone") {
            if (msg.skipped) root._activeSkipped++;
            else {
                root._activeDownloaded++;
                if (Number(msg.bytes) > 0)
                    root._activeTotalBytes += Number(msg.bytes);
            }
        } else if (ev === "trackError") {
            root._activeFailed++;
            if (job.kind === "song" || msg.reason === "no_space") {
                MusicStore.toast(
                    Translation.tr("Could not download “%1” (%2)").arg(job.title).arg(root._errorLabel(String(msg.reason || ""))),
                    "error", "error", "", null, root.toastGroup
                );
            }
        } else if (ev === "done") {
            root._activeGotTerminalEvent = true;
            const targetDir = String(msg.targetDir || root._activeTargetDir || root.path);
            root.lastTargetDir = targetDir;
            const dl = Number(msg.downloaded || 0);
            const sk = Number(msg.skipped || 0);
            const fl = Number(msg.failed || 0);
            const tot = Number(msg.total || job.tracks.length);
            const savedBytes = Number(msg.totalBytes ?? root._activeTotalBytes ?? 0);
            const savedNote = savedBytes > 0 ? " (" + root.formatBytes(savedBytes) + ")" : "";
            const okCount = dl + sk;
            const histStatus = okCount === 0 ? "failed" : (fl > 0 ? "partial" : (sk > 0 && dl === 0 ? "skipped" : "done"));
            if (!root._activeHistoryRecorded) {
                root._activeHistoryRecorded = true;
                root._recordHistory(job, histStatus, dl, sk, fl, tot, savedBytes, targetDir, "", false);
            }
            if (dl > 0)
                root.downloadFinished();

            if (job.kind === "song") {
                if (dl > 0) {
                    MusicStore.toast(
                        Translation.tr("Downloaded “%1”%2").arg(job.title).arg(savedNote),
                        "download_done", "info",
                        Translation.tr("Open folder"), () => root.openFolder(targetDir),
                        root.toastGroup
                    );
                } else if (sk > 0) {
                    MusicStore.toast(
                        Translation.tr("“%1” is already downloaded").arg(job.title),
                        "download_done", "info",
                        Translation.tr("Open folder"), () => root.openFolder(targetDir),
                        root.toastGroup
                    );
                }
            } else {
                const ok = dl + sk;
                if (ok > 0) {
                    let summary = fl > 0
                        ? Translation.tr("Downloaded %1 of %2 from “%3”%4 (%5 failed)").arg(ok).arg(tot).arg(job.title).arg(savedNote).arg(fl)
                        : (sk > 0 && dl === 0
                            ? Translation.tr("All %1 songs from “%2” are already downloaded").arg(sk).arg(job.title)
                            : Translation.tr("Downloaded %1 songs from “%2”%3").arg(ok).arg(job.title).arg(savedNote));
                    MusicStore.toast(
                        summary,
                        "download_done", "info",
                        Translation.tr("Open folder"), () => root.openFolder(targetDir),
                        root.toastGroup
                    );
                } else {
                    MusicStore.toast(
                        Translation.tr("Could not download “%1”").arg(job.title),
                        "error", "error", "", null, root.toastGroup
                    );
                }
            }
        } else if (ev === "cancelled") {
            root._activeGotTerminalEvent = true;
            const savedBytes = Number(msg.totalBytes ?? root._activeTotalBytes ?? 0);
            if (!root._activeHistoryRecorded) {
                root._activeHistoryRecorded = true;
                root._recordHistory(job, "cancelled", root._activeDownloaded, root._activeSkipped, root._activeFailed, root.totalTracks, savedBytes, root._activeTargetDir, "", false);
            }
            if (root._activeDownloaded > 0)
                root.downloadFinished();
            MusicStore.toast(
                Translation.tr("Download cancelled"),
                "cancel", "info", "", null, root.toastGroup
            );
        } else if (ev === "error") {
            root._activeGotTerminalEvent = true;
            const errText = root._errorLabel(String(msg.reason || ""));
            if (!root._activeHistoryRecorded) {
                root._activeHistoryRecorded = true;
                root._recordHistory(job, "failed", root._activeDownloaded, root._activeSkipped, Math.max(1, root._activeFailed), root.totalTracks, root._activeTotalBytes, root._activeTargetDir, errText, false);
            }
            MusicStore.toast(
                Translation.tr("Could not download “%1” (%2)").arg(job.title).arg(errText),
                "error", "error", "", null, root.toastGroup
            );
        }
    }

    readonly property Process diskProc: Process {
        id: diskProc
        stdout: StdioCollector { id: diskOut }
        onExited: code => {
            let result = { ok: false, freeBytes: -1, totalBytes: -1, checkedPath: "", mountPoint: "" };
            if (code === 0) {
                try {
                    const parsed = JSON.parse(String(diskOut.text || "").trim());
                    if (parsed && parsed.ok)
                        result = parsed;
                } catch (_) {}
            }
            const cb = root._diskCallback;
            root._diskCallback = null;
            if (typeof cb === "function")
                cb(result);
            if (root._diskQueue.length > 0 && !root._shuttingDown) {
                const next = root._diskQueue[0];
                root._diskQueue = root._diskQueue.slice(1);
                Qt.callLater(() => root.probeDisk(next.path, next.cb));
            }
        }
    }

    readonly property Process worker: Process {
        id: worker
        command: [Directories.scriptPath + "/ytmusic/worker", "--download"]
        stdinEnabled: true
        stdout: SplitParser { onRead: data => root._handleEvent(data) }
        onStarted: {
            if (root._activePayload.length > 0) {
                worker.write(root._activePayload);
                root._activePayload = "";
            }
        }
        onExited: code => {
            const job = root.activeJob;
            const gotTerminal = root._activeGotTerminalEvent;
            const cancelled = root._activeCancelled;
            const recorded = root._activeHistoryRecorded;
            const dl = root._activeDownloaded;
            const sk = root._activeSkipped;
            const fl = root._activeFailed;
            const bytes = root._activeTotalBytes;
            const targetDir = root._activeTargetDir;
            const total = root.totalTracks;

            root.activeJob = null;
            root.isDownloading = false;
            root._activePayload = "";
            root._activeCancelled = false;
            root._activeGotTerminalEvent = false;
            root._activeHistoryRecorded = false;

            if (job && !gotTerminal) {
                if (!recorded) {
                    const status = cancelled ? "cancelled" : "failed";
                    const errText = cancelled ? "" : Translation.tr("Worker exited unexpectedly");
                    root._recordHistory(job, status, dl, sk, cancelled ? fl : Math.max(1, fl), total, bytes, targetDir, errText, false);
                }
                if (dl > 0)
                    root.downloadFinished();
                if (!root._shuttingDown) {
                    if (cancelled) {
                        MusicStore.toast(Translation.tr("Download cancelled"), "cancel", "info", "", null, root.toastGroup);
                    } else if (code !== 0 || !gotTerminal) {
                        MusicStore.toast(
                            Translation.tr("Could not download “%1”").arg(job.title),
                            "error", "error", "", null, root.toastGroup
                        );
                    }
                }
            }
            Qt.callLater(() => root._startNextIfQueued());
        }
    }
}
