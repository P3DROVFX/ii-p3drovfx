pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

/**
 * Standalone AlarmService bridge: reads live alarms/missed state from Persistent
 * (states.json) and forwards all mutations to the running shell via IPC.
 */
Singleton {
    id: root

    readonly property var alarms: Array.from(Persistent.states?.alarms ?? [])
    readonly property var missedAlarms: Array.from(Persistent.states?.alarmState?.missed ?? [])
    property int ringingAlarmIndex: -1
    property var wakeScheduledFor: null
    property bool mismatch: false

    function _call(method, args) {
        Quickshell.execDetached([
            "qs", "-c", "ii", "ipc", "call", "alarmService", "callJson",
            JSON.stringify({ m: String(method), a: args ?? [] })
        ]);
        Persistent.scheduleReload();
    }

    function nextOccurrence(alarm, fromDate) {
        if (!alarm || !alarm.enabled)
            return null;
        const now = fromDate instanceof Date ? fromDate : new Date();
        const parts = String(alarm.time ?? "00:00").split(":");
        const hh = parseInt(parts[0], 10);
        const mm = parseInt(parts[1], 10);
        if (isNaN(hh) || isNaN(mm))
            return null;

        const days = Array.isArray(alarm.days) ? alarm.days : [];
        const hasRepeat = days.some(d => Boolean(d));
        const skipUntil = Number(alarm.skipUntil ?? 0);

        for (let offset = 0; offset <= 8; offset++) {
            const candidate = new Date(now.getFullYear(), now.getMonth(), now.getDate() + offset, hh, mm, 0, 0);
            if (candidate.getTime() <= now.getTime())
                continue;
            if (skipUntil > 0 && candidate.getTime() <= skipUntil)
                continue;
            if (!hasRepeat || Boolean(days[candidate.getDay()]))
                return candidate;
        }
        return null;
    }

    function nextAlarm(fromDate) {
        const now = fromDate instanceof Date ? fromDate : new Date();
        let best = null;
        for (let i = 0; i < root.alarms.length; i++) {
            const alarm = root.alarms[i];
            const at = root.nextOccurrence(alarm, now);
            if (at && (!best || at.getTime() < best.at.getTime()))
                best = { index: i, alarm: alarm, at: at };
        }
        return best;
    }

    readonly property var nextAt: {
        const upcoming = root.nextAlarm(new Date());
        return upcoming ? upcoming.at : null;
    }

    function isSkipped(alarm) {
        if (!alarm)
            return false;
        return Number(alarm.skipUntil ?? 0) > Date.now();
    }

    function untilText(targetDate, fromDate) {
        if (!(targetDate instanceof Date))
            return "";
        const now = fromDate instanceof Date ? fromDate : new Date();
        const diffMin = Math.max(0, Math.round((targetDate.getTime() - now.getTime()) / 60000));
        const d = Math.floor(diffMin / 1440);
        const h = Math.floor((diffMin % 1440) / 60);
        const m = diffMin % 60;
        if (d > 0)
            return Translation.tr("in %1d %2h").arg(d).arg(h);
        if (h > 0)
            return m > 0 ? Translation.tr("in %1h %2m").arg(h).arg(m) : Translation.tr("in %1h").arg(h);
        if (m > 0)
            return Translation.tr("in %1m").arg(m);
        return Translation.tr("in <1m");
    }

    function alarmIndexForEvent(eventKey) {
        const key = String(eventKey ?? "");
        if (!key)
            return -1;
        return root.alarms.findIndex(a => String(a?.eventKey ?? "") === key);
    }

    function hasAlarmForEvent(eventKey) {
        return root.alarmIndexForEvent(eventKey) >= 0;
    }

    function addAlarm(time, label, days, sound, volume, snoozeMinutes, wake) {
        _call("addAlarm", [time, label, days, sound, volume, snoozeMinutes, wake]);
    }
    function updateAlarm(index, patch) { _call("updateAlarm", [index, patch]); }
    function deleteAlarm(index) { _call("deleteAlarm", [index]); }
    function toggleAlarm(index) { _call("toggleAlarm", [index]); }
    function duplicateAlarm(index) { _call("duplicateAlarm", [index]); }
    function skipNext(index) { _call("skipNext", [index]); }
    function unskip(index) { _call("unskip", [index]); }
    function dismissMissed(index) { _call("dismissMissed", [index]); }
    function addAlarmForEvent(event, leadMinutes) {
        if (!event) return false;
        _call("addAlarmForEvent", [event, leadMinutes]);
        return true;
    }
    function removeAlarmForEvent(eventKey) {
        const idx = root.alarmIndexForEvent(eventKey);
        if (idx >= 0) _call("deleteAlarm", [idx]);
        return idx >= 0;
    }
    function setAlarmForTask(task, time) { _call("setAlarmForTask", [task, time]); }
}
