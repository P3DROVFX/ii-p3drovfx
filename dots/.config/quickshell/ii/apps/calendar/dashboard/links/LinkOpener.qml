pragma Singleton

import QtQuick
import Quickshell
import qs.services
import "LinkTypes.js" as Types

/**
 * Opens a {type, id} in the app that owns it (IMPLEMENTATION_PROMPT §11.8).
 * Items of this app (events, tasks, habits, spaces) go through
 * `internalRequested`, which the DashboardHost handles; the rest is a
 * detached IPC call that never waits for an answer.
 */
Singleton {
    id: root

    signal internalRequested(var ref)

    // A date kept in SpecialDates: { id } opens it, { day: "yyyy-mm-dd" } starts
    // a new one there. calendar.qml answers, from either section.
    signal dateRequested(var request)

    function ipc(target: string, fn: string, args): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", target, fn].concat(args ?? []));
    }

    function open(ref): void {
        const type = String(ref?.type ?? "");
        const id = String(ref?.id ?? "");
        if (id.length === 0)
            return;
        switch (type) {
        case "event":
        case "task":
        case "habit":
        case "space":
            root.internalRequested({ type: type, id: id });
            return;
        case "note":
            root.ipc("notes", "openNote", [id]);
            return;
        case "file":
            Qt.openUrlExternally("file://" + id);
            return;
        case "folder":
            root.ipc("filemanager", "openPath", [id]);
            return;
        case "email": {
            const parts = Types.emailParts(id);
            root.ipc("email", "openMessage", [parts.account, parts.message]);
            return;
        }
        case "reminder":
            root.ipc("clock", "openTab", ["reminders"]);
            return;
        case "focus":
            root.ipc("clock", "openTab", ["pomodoro"]);
            return;
        }
    }
}
