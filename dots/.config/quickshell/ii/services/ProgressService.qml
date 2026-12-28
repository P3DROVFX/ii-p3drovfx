pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var jobs: []
    readonly property bool hasActiveJobs: jobs.length > 0

    // Central formatting helpers
    function formatBytes(bytes) {
        if (bytes <= 0) return "0 B";
        const k = 1024;
        const dm = 1;
        const sizes = ['B', 'KB', 'MB', 'GB', 'TB'];
        const i = Math.floor(Math.log(bytes) / Math.log(k));
        return parseFloat((bytes / Math.pow(k, i)).toFixed(dm)) + ' ' + sizes[i];
    }

    function formatSpeed(bytesPerSec) {
        if (bytesPerSec <= 0) return "";
        return formatBytes(bytesPerSec) + "/s";
    }

    function formatEta(seconds) {
        if (seconds <= 0 || !isFinite(seconds)) return "";
        if (seconds < 60) return Translation.tr("%1 left").arg(Math.ceil(seconds) + "s");
        let mins = Math.floor(seconds / 60);
        let secs = Math.ceil(seconds % 60);
        if (mins < 60) {
            return Translation.tr("%1 left").arg(mins + "m " + secs + "s");
        }
        let hours = Math.floor(mins / 60);
        let remMins = mins % 60;
        return Translation.tr("%1 left").arg(hours + "h " + remMins + "m");
    }

    // Monitor for the org.kde.JobViewServer session DBus process
    Process {
        id: monitorProc
        running: Config.ready && !Config.options.bar.floatingNotch.disableProgress
        command: ProcUtils.pdeath(ProcUtils.nativeHelper(Quickshell.shellPath("services/jobview_monitor")))
        onExited: (code, status) => {
            if (Config.ready && !Config.options.bar.floatingNotch.disableProgress)
                monitorRestartTimer.restart();
        }
        
        stdout: SplitParser {
            onRead: line => {
                if (!line || line.length === 0) return;
                try {
                    let ev = JSON.parse(line);
                    root.handleEvent(ev);
                } catch(e) {
                    console.warn("[ProgressService] Bad JSON:", e.message);
                }
            }
        }
    }

    Timer {
        id: monitorRestartTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (Config.ready && !Config.options.bar.floatingNotch.disableProgress && !monitorProc.running)
                monitorProc.running = true;
        }
    }

    // Monitor Notifications list for GTK/Nautilus progress hints
    Connections {
        target: Notifications
        function onListChanged() {
            root.scanNotificationsForProgress();
        }
    }

    // Periodically clean up finished jobs
    Timer {
        id: cleanupTimer
        interval: 1000
        repeat: true
        running: root.jobs.some(j => j.state === "completed" || j.state === "failed" || j.state === "cleared")
        onTriggered: {
            let now = Date.now();
            let newJobs = [];
            let changed = false;
            for (let i = 0; i < root.jobs.length; i++) {
                let job = root.jobs[i];
                if (job.state === "completed" || job.state === "failed" || job.state === "cleared") {
                    if (!job.completedTime) {
                        job.completedTime = now;
                        changed = true;
                    }
                    if (now - job.completedTime > 3000) { // Keep complete visible for 3 seconds
                        changed = true;
                        continue;
                    }
                }
                newJobs.push(job);
            }
            if (changed) {
                root.jobs = newJobs;
            }
        }
    }

    function handleEvent(ev) {
        if (ev.event === "update") {
            let idx = -1;
            for (let i = 0; i < root.jobs.length; i++) {
                if (root.jobs[i].id === ev.id && root.jobs[i].source === "dbus") {
                    idx = i;
                    break;
                }
            }
            let job = {
                id: ev.id,
                appName: ev.appName || "Dolphin",
                appIcon: ev.appIcon || "system-file-manager",
                percent: ev.percent !== undefined ? ev.percent : 0,
                message: ev.message || "",
                speed: ev.speed || 0,
                processed: ev.processed || 0,
                total: ev.total || 0,
                unit: ev.unit || "",
                state: ev.state || "running",
                source: "dbus"
            };

            // Format speed & sizes
            job.speedText = job.speed > 0 ? formatSpeed(job.speed) : "";
            if (job.total > 0) {
                job.progressText = formatBytes(job.processed) + " / " + formatBytes(job.total);
                if (job.speed > 0 && job.total > job.processed) {
                    let remainingBytes = job.total - job.processed;
                    job.etaText = formatEta(remainingBytes / job.speed);
                } else {
                    job.etaText = "";
                }
            } else if (job.processed > 0) {
                job.progressText = formatBytes(job.processed);
                job.etaText = "";
            } else {
                job.progressText = "";
                job.etaText = "";
            }

            let newJobs = root.jobs.slice();
            if (idx !== -1) {
                newJobs[idx] = job;
            } else {
                newJobs.push(job);
            }
            root.jobs = newJobs;
        } else if (ev.event === "terminate" || ev.event === "clear") {
            let idx = -1;
            for (let i = 0; i < root.jobs.length; i++) {
                if (root.jobs[i].id === ev.id && root.jobs[i].source === "dbus") {
                    idx = i;
                    break;
                }
            }
            if (idx !== -1) {
                let newJobs = root.jobs.slice();
                newJobs[idx].percent = 100;
                newJobs[idx].state = "completed";
                newJobs[idx].completedTime = Date.now();
                root.jobs = newJobs;
            }
        }
    }

    /**
     * A long job the shell runs itself - a media download, a speed test - by a stable id.
     *
     * `job` carries what the island draws: `percent`, `message`, `appName`, and optionally
     * `icon` (a Material Symbol for the face), `speedText`, `etaText` and `cancel` (what the
     * card's Cancel does). Called again with the same id, it updates the job in place.
     */
    function reportShellJob(id, job) {
        let next = root.jobs.filter(j => !(j.source === "shell" && j.id === id));
        next.push(Object.assign({
            percent: 0,
            message: "",
            appName: "",
            speed: 0,
            processed: 0,
            total: 0,
            unit: "",
            speedText: "",
            progressText: "",
            etaText: "",
            cancel: null
        }, job, { id: id, source: "shell", state: "running" }));
        root.jobs = next;
    }

    /**
     * Ends a shell job: "completed" and "failed" linger for the usual few seconds (with
     * `doneText` replacing the message, if given), "cleared" - a cancel - leaves at once.
     */
    function finishShellJob(id, state, doneText) {
        const index = root.jobs.findIndex(j => j.source === "shell" && j.id === id);
        if (index === -1)
            return;
        if (state === "cleared") {
            root.jobs = root.jobs.filter((j, i) => i !== index);
            return;
        }
        let next = root.jobs.slice();
        next[index] = Object.assign({}, next[index], {
            state: state,
            percent: state === "completed" ? 100 : next[index].percent,
            doneText: doneText ?? "",
            completedTime: Date.now()
        });
        root.jobs = next;
    }

    // ── Shell jobs with a live notification (video render, …) ──
    // id -> the live notification's id, or null once the user dismissed it by hand: the
    // island keeps the job, the card does not come back until the job ends. Never a number
    // for "dismissed": internal notifications count down from -1, so -1 is a real card.
    property var _liveJobNotifs: ({})

    /**
     * A shell job (`reportShellJob`) that also shows as a live notification card.
     *
     * `live` is the card: `appName`, `appIcon` (freedesktop, for the notification),
     * `iconName` (Material Symbol), `status`, `detail`, `chipLabel`, `chipValue`,
     * `progress` (0..1, or -1 for none), `indeterminate`, and optionally an action button
     * (`actionLabel`, `actionIcon`, `onAction`). The card is quiet: it goes into the list
     * without a popup, since whoever started the job is already looking at it.
     */
    function reportLiveJob(id, job, live) {
        root.reportShellJob(id, job);
        const nid = root._liveJobNotifs[id];
        if (nid === null)
            return;
        const existing = nid !== undefined ? Notifications.findTrackedNotification(nid) : null;
        if (nid !== undefined && !existing) {
            const dismissed = Object.assign({}, root._liveJobNotifs);
            dismissed[id] = null;
            root._liveJobNotifs = dismissed;
            return;
        }
        if (existing) {
            existing.summary = live.status ?? "";
            existing.body = live.detail ?? "";
            existing.liveData = live;
            return;
        }
        const createdId = Notifications.publishInternalNotification({
            appName: live.appName ?? "",
            appIcon: live.appIcon ?? "",
            summary: live.status ?? "",
            body: live.detail ?? "",
            live: true,
            liveData: live,
            quiet: true
        });
        if (createdId !== null && createdId !== undefined) {
            const next = Object.assign({}, root._liveJobNotifs);
            next[id] = createdId;
            root._liveJobNotifs = next;
        }
    }

    /** Ends a `reportLiveJob`: the island lingers as `finishShellJob` does, the card goes. */
    function finishLiveJob(id, state, doneText) {
        root.finishShellJob(id, state, doneText);
        const nid = root._liveJobNotifs[id];
        if (nid === undefined)
            return;
        if (nid !== null && Notifications.findTrackedNotification(nid))
            Notifications.discardNotification(nid);
        const next = Object.assign({}, root._liveJobNotifs);
        delete next[id];
        root._liveJobNotifs = next;
    }

    function scanNotificationsForProgress() {
        let now = Date.now();
        let nextJobs = root.jobs.filter(j => j.source !== "notification");
        let changed = false;

        for (let i = 0; i < Notifications.list.length; i++) {
            let notif = Notifications.list[i];
            let hasProgress = notif.notification && notif.notification.hints && notif.notification.hints.value !== undefined;
            if (hasProgress) {
                let val = parseInt(notif.notification.hints.value);
                let job = {
                    id: "notif_" + notif.notificationId,
                    appName: notif.appName || "Notification",
                    appIcon: notif.appIcon || "system-file-manager",
                    percent: val,
                    message: notif.summary || notif.body || "",
                    speed: 0,
                    processed: 0,
                    total: 0,
                    unit: "",
                    state: val >= 100 ? "completed" : "running",
                    source: "notification",
                    speedText: "",
                    progressText: notif.body || ""
                };
                if (job.state === "completed") {
                    job.completedTime = now;
                }
                nextJobs.push(job);
                changed = true;
            }
        }

        if (changed || root.jobs.some(j => j.source === "notification")) {
            root.jobs = nextJobs;
        }
    }

    // ── Standalone File Manager live transfer bridge (Dynamic Island + Live Notification) ──
    property var _fmLiveNotifs: ({})
    property var _fmFinishedIds: ({})
    property var _fmLastSeq: ({})

    function _pruneFmFinishedIds(now) {
        const src = root._fmFinishedIds;
        let pruned = null;
        for (const key in src) {
            if (now - src[key] > 60000) {
                if (!pruned) pruned = Object.assign({}, src);
                delete pruned[key];
            }
        }
        if (pruned)
            root._fmFinishedIds = pruned;
    }

    function _syncFmLiveNotification(id, data) {
        const nid = root._fmLiveNotifs[id];
        const existing = (nid !== undefined && nid !== null) ? Notifications.findTrackedNotification(nid) : null;
        const pct = Math.max(0, Math.min(100, Number(data.percent ?? 0)));
        const opIcon = data.icon || (data.op === "move" ? "drive_file_move"
            : (data.op === "extract" || data.op === "compress" ? "folder_zip" : "content_copy"));
        const statusText = String(data.message || data.label || Translation.tr("Transferring files…"));
        const detailParts = [];
        if (data.progressText) detailParts.push(String(data.progressText));
        if (data.speedText) detailParts.push(String(data.speedText));
        if (data.status === "paused") detailParts.push(Translation.tr("Paused"));
        const detail = detailParts.join(" · ");
        const liveData = {
            appName: "File Manager",
            iconName: opIcon,
            iconPath: "",
            status: statusText,
            chipLabel: data.etaText ? "" : Translation.tr("Progress"),
            chipValue: data.etaText ? String(data.etaText) : (pct + "%"),
            detail: detail,
            progress: pct / 100.0,
            indeterminate: data.indeterminate === true
        };
        if (existing) {
            existing.summary = statusText;
            existing.body = detail;
            existing.liveData = liveData;
            return;
        }
        const createdId = Notifications.publishInternalNotification({
            appName: "File Manager",
            appIcon: "system-file-manager",
            summary: statusText,
            body: detail,
            live: true,
            liveData: liveData,
            quiet: true
        });
        if (createdId !== null && createdId !== undefined) {
            const next = Object.assign({}, root._fmLiveNotifs);
            next[id] = createdId;
            root._fmLiveNotifs = next;
        }
    }

    function _clearFmLiveNotification(id) {
        const nid = root._fmLiveNotifs[id];
        if (nid !== undefined && nid !== null) {
            if (Notifications.findTrackedNotification(nid))
                Notifications.discardNotification(nid);
            const next = Object.assign({}, root._fmLiveNotifs);
            delete next[id];
            root._fmLiveNotifs = next;
        }
    }

    IpcHandler {
        target: "fileTransfer"

        function update(payloadJson: string): void {
            let data;
            try { data = JSON.parse(payloadJson); } catch (e) { return; }
            const id = String(data.id ?? "").trim();
            if (!id) return;
            if (root._fmFinishedIds[id] !== undefined)
                return;
            if (data.seq !== undefined && data.seq !== null) {
                const seq = Number(data.seq);
                const prevSeq = root._fmLastSeq[id];
                if (isFinite(seq) && prevSeq !== undefined && seq <= prevSeq)
                    return;
                if (isFinite(seq)) {
                    const nextSeq = Object.assign({}, root._fmLastSeq);
                    nextSeq[id] = seq;
                    root._fmLastSeq = nextSeq;
                }
            }
            const pct = Math.max(0, Math.min(100, Math.round(Number(data.percent ?? 0))));
            const opIcon = String(data.icon ?? (data.op === "move" ? "drive_file_move"
                : (data.op === "extract" || data.op === "compress" ? "folder_zip" : "content_copy")));
            root.reportShellJob("fm_" + id, {
                appName: "File Manager",
                appIcon: "system-file-manager",
                icon: opIcon,
                percent: pct,
                message: String(data.message ?? data.label ?? ""),
                speed: Number(data.speed ?? 0),
                processed: Number(data.done ?? 0),
                total: Number(data.total ?? 0),
                speedText: String(data.speedText ?? ""),
                progressText: String(data.progressText ?? ""),
                etaText: String(data.etaText ?? "")
            });
            root._syncFmLiveNotification(id, data);
        }

        function finish(payloadJson: string): void {
            let data;
            try { data = JSON.parse(payloadJson); } catch (e) { return; }
            const id = String(data.id ?? "").trim();
            if (!id) return;
            const now = Date.now();
            root._pruneFmFinishedIds(now);
            const nextFin = Object.assign({}, root._fmFinishedIds);
            nextFin[id] = now;
            root._fmFinishedIds = nextFin;
            if (root._fmLastSeq[id] !== undefined) {
                const nextSeq = Object.assign({}, root._fmLastSeq);
                delete nextSeq[id];
                root._fmLastSeq = nextSeq;
            }
            const state = String(data.state ?? "completed");
            const doneText = String(data.doneText ?? "");
            root.finishShellJob("fm_" + id, state, doneText);
            root._clearFmLiveNotification(id);
            if (data.notifyUnfocused === true && state !== "cleared") {
                Notifications.publishInternalNotification({
                    appName: "File Manager",
                    appIcon: "system-file-manager",
                    category: state === "failed" ? "transfer.error" : "transfer.complete",
                    summary: String(data.summary ?? doneText ?? Translation.tr("Transfer complete")),
                    body: String(data.body ?? ""),
                    urgency: state === "failed" ? "critical" : "normal",
                    sound: true
                });
            }
        }
    }
}
