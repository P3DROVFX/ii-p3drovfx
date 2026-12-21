pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

/**
 * Standalone BedtimeService bridge: reads bedtime config and night history
 * from Config and Persistent (states.json) with full API parity with
 * services/BedtimeService.qml.
 */
Singleton {
    id: root

    readonly property var opts: Config.options?.clockApp?.bedtime ?? ({})
    readonly property bool enabled: Boolean(opts.enable ?? false)
    readonly property string targetTime: String(opts.time ?? "23:30")
    readonly property var days: Array.from(opts.days ?? [true, true, true, true, true, true, true])
    readonly property int windDownMinutes: Number(opts.windDownMinutes ?? 30)
    readonly property int nightEndsHour: Number(opts.nightEndsHour ?? 5)
    readonly property int snoozeMinutes: Number(opts.snoozeMinutes ?? 5)
    readonly property int maxSnoozes: Number(opts.maxSnoozes ?? 3)
    readonly property int shutdownGraceSeconds: Number(opts.shutdownGraceSeconds ?? 30)
    readonly property int onTimeGraceMinutes: 10
    readonly property var nights: Array.from(Persistent.states?.bedtime?.nights ?? [])

    property int _tick: 0
    Timer {
        interval: 30000
        running: root.enabled
        repeat: true
        onTriggered: root._tick += 1
    }

    function dayKey(date) {
        const y = date.getFullYear();
        const m = String(date.getMonth() + 1).padStart(2, "0");
        const d = String(date.getDate()).padStart(2, "0");
        return `${y}-${m}-${d}`;
    }

    function parseKey(key) {
        const parts = String(key ?? "").split("-").map(Number);
        if (parts.length !== 3 || parts.some(isNaN))
            return new Date();
        return new Date(parts[0], parts[1] - 1, parts[2], 0, 0, 0, 0);
    }

    readonly property string tonightKey: {
        void root._tick;
        const now = new Date();
        if (now.getHours() < root.nightEndsHour) {
            const prev = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
            return root.dayKey(prev);
        }
        return root.dayKey(now);
    }

    function appliesTo(key) {
        const dt = root.parseKey(key);
        return Boolean(root.days[dt.getDay()]);
    }

    function targetFor(key, overrideTime) {
        const evening = root.parseKey(key);
        const parts = String(overrideTime || root.targetTime || "23:30").split(":").map(Number);
        const hh = isNaN(parts[0]) ? 23 : parts[0];
        const mm = isNaN(parts[1]) ? 30 : parts[1];
        const target = new Date(evening.getFullYear(), evening.getMonth(), evening.getDate(), hh, mm, 0, 0);
        if (hh < root.nightEndsHour)
            target.setDate(target.getDate() + 1);
        return target;
    }

    function recordFor(key) {
        return root.nights.find(n => String(n?.night ?? "") === String(key ?? "")) ?? null;
    }

    readonly property string phase: {
        void root._tick;
        if (!root.enabled || !root.appliesTo(root.tonightKey))
            return "none";
        const now = Date.now();
        const targetMs = root.targetFor(root.tonightKey).getTime();
        if (now >= targetMs)
            return "bedtime";
        if (root.windDownMinutes > 0 && now >= targetMs - root.windDownMinutes * 60000)
            return "windDown";
        return "none";
    }

    readonly property int minutesLate: {
        void root._tick;
        if (root.phase !== "bedtime")
            return 0;
        const targetMs = root.targetFor(root.tonightKey).getTime();
        return Math.max(0, Math.round((Date.now() - targetMs) / 60000));
    }

    function history(count) {
        const out = [];
        const today = root.parseKey(root.tonightKey);
        for (let i = count; i >= 1; i--) {
            const day = new Date(today.getFullYear(), today.getMonth(), today.getDate() - i);
            const key = root.dayKey(day);
            const record = root.recordFor(key);
            const target = root.targetFor(key, record?.target);
            const lastActive = Number(record?.lastActive ?? 0);
            const phoneLastActive = Number(record?.phoneLastActive ?? 0);
            const lateMinutes = lastActive > 0 ? Math.round((lastActive - target.getTime()) / 60000) : 0;
            out.push({
                night: key,
                target: target,
                lastActive: lastActive,
                phoneLastActive: phoneLastActive,
                lateMinutes: lateMinutes,
                estimated: false,
                onTime: lastActive > 0 && lateMinutes <= root.onTimeGraceMinutes,
                applies: root.appliesTo(key)
            });
        }
        return out;
    }

    function streak(list) {
        let n = 0;
        for (let i = list.length - 1; i >= 0; i--) {
            const night = list[i];
            if (!night.applies)
                continue;
            if (!night.onTime)
                break;
            n++;
        }
        return n;
    }

    function loadUsage(count) {}

    function formatLate(minutes) {
        const mins = Math.max(0, Math.round(Number(minutes ?? 0)));
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        if (h > 0)
            return m > 0 ? Translation.tr("%1h %2m").arg(h).arg(m) : Translation.tr("%1h").arg(h);
        return Translation.tr("%1m").arg(m);
    }
}
