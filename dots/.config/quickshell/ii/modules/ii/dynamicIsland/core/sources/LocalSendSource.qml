pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.ii.dynamicIsland.core
import "../../../dock/utilities/UtilityFiles.js" as UtilityFiles

/**
 * Files on their way out, or a transfer asking to come in.
 *
 * The whole flow lives here, so that the drop target, the card and the strip are three views
 * of one state: where a drag can land, the files it left, the way they go and how it ended.
 *
 * The drop target is part of this too: while a drag hovers the island the activity must
 * stay up regardless of whether a transfer has started, or the drop target would vanish
 * from under the pointer.
 */
ContinuousSource {
    id: source

    activityId: "localSend"

    // ── Where a drag can land ────────────────────────────────────────────────
    /** Set by the surface while a drag is over the island. */
    property bool dragHovering: false
    /** What is dragged is text, which only the teleprompter takes. */
    property bool dragText: false
    /** The pointer, from the middle of the island: the one line that stays put while it grows. */
    property point dragOffset: Qt.point(0, 0)
    /** The island's width, live. */
    property real bodyWidth: 0
    /** The pointer, in the island's body. */
    readonly property point dragPoint: Qt.point(source.bodyWidth / 2 + source.dragOffset.x, source.dragOffset.y)
    /** Keys, left to right. Only what works right now: see SendModes. */
    readonly property var targets: {
        if (source.dragText)
            return ["prompter"];
        const list = [];
        if (source.allowed && SendModes.localSendReady)
            list.push("localSend");
        if (IslandPolicy.widgetEnabled("shelf"))
            list.push("shelf");
        if (source.allowed && IslandPolicy.phoneTargetEnabled && SendModes.phoneReady)
            list.push("phone");
        return list;
    }
    /** The one under the pointer, or "". */
    readonly property string dragTarget: source.dragHovering ? source.targetAt(source.dragPoint.x) : ""
    /** The box the targets ask the island for. */
    readonly property size dropBox: source.targets.length < 2 ? Qt.size(400, 120)
        : Qt.size(source.targets.length === 2 ? 460 : 620, 172)

    /** Equal shares of the body: the lit target widens, but what a point means never moves. */
    function targetAt(x) {
        const count = source.targets.length;
        if (count === 0 || source.bodyWidth <= 0)
            return "";
        return source.targets[Math.max(0, Math.min(count - 1, Math.floor(x / source.bodyWidth * count)))];
    }

    function nameOf(target) {
        return target === "localSend" ? "LocalSend" : target === "phone" ? KdeConnectService.backendName
            : target === "shelf" ? Translation.tr("Drop shelf") : target === "prompter" ? Translation.tr("Teleprompter") : "";
    }
    function symbolOf(target) {
        return target === "localSend" ? "near_me" : target === "phone" ? "smartphone"
            : target === "shelf" ? "shelves" : target === "prompter" ? "subtitles" : "share";
    }

    // ── What was dropped, and where it goes ──────────────────────────────────
    /** "localSend" or "phone" once files were dropped on it. */
    property string choice: ""
    /** Files staged for LocalSend from elsewhere (the bar's clock) are shown as well. */
    readonly property string route: source.choice !== "" ? source.choice
        : LocalSend.droppedFiles.length > 0 || LocalSend.sending ? "localSend" : ""
    property var phoneFiles: []
    readonly property var paths: source.route === "phone" ? source.phoneFiles : LocalSend.droppedFiles.map(file => file.path)
    property string pickedIp: ""
    /** LocalSend's: the picked device, else the first one found. */
    readonly property var peer: LocalSend.discoveredDevices.find(device => device.ip === source.pickedIp)
        ?? LocalSend.discoveredDevices[0] ?? null

    // ── How it goes ──────────────────────────────────────────────────────────
    /** "sent", "handed" (KDE Connect took it and says later), "failed", or "" until it ends. */
    property string outcome: ""
    property string trouble: ""
    /** What this send is about, kept after its files are let go. */
    property int count: 0
    property string destination: ""
    readonly property bool sending: source.route === "phone" ? source.transfers.some(t => PhoneTransfers.isOpen(t)) : LocalSend.sending
    /** "incoming", "sent", "handed", "failed", "sending", "ready" or "" for nothing to show. */
    readonly property string phase: LocalSend.currentTransfer !== null ? "incoming"
        : source.outcome !== "" ? source.outcome
        : source.sending ? "sending" : source.route !== "" ? "ready" : ""

    /** This send's files at ii link, which reports each one. */
    property var transferKeys: []
    readonly property var transfers: source.transferKeys.length === 0 ? []
        : PhoneTransfers.list.filter(t => source.transferKeys.includes(t.key))
    /** 0 to 1 over the whole send; -1 where nobody reports it. */
    readonly property real progress: source.transfers.length === 0 ? -1
        : source.transfers.reduce((sum, t) => sum + (!PhoneTransfers.isOpen(t) ? 1 : t.size > 0 ? Math.min(1, t.done / t.size) : 0), 0)
            / source.transfers.length

    /** Files landed on a target. False when it is not one that can take them any more. */
    function take(target, urls) {
        if (!source.targets.includes(target))
            return false;
        if (target === "shelf") {
            FileShelf.add(urls);
            return true;
        }
        const paths = UtilityFiles.dedupe(urls);
        if (paths.length === 0)
            return false;
        source.finish();
        if (target === "phone") {
            source.phoneFiles = paths;
        } else {
            for (const path of paths)
                LocalSend.addDroppedFile(path);
            LocalSend.startScanning();
        }
        source.choice = target;
        return true;
    }

    function removeFile(index) {
        if (source.route === "phone") {
            source.phoneFiles = source.phoneFiles.filter((path, i) => i !== index);
            if (source.phoneFiles.length === 0)
                source.finish();
        } else {
            LocalSend.removeDroppedFile(index);
        }
    }

    function send() {
        const phone = SendModes.phone;
        if (source.paths.length === 0 || (source.route === "phone" ? !phone || source.sending : !source.peer || LocalSend.sending))
            return;
        source.outcome = "";
        source.trouble = "";
        source.count = source.paths.length;
        if (source.route !== "phone") {
            source.choice = "localSend";
            source.pickedIp = source.peer.ip;
            source.destination = source.peer.name;
            LocalSend.sendToDevice(source.peer.ip);
            return;
        }
        source.destination = phone.name;
        const before = PhoneTransfers.list.map(t => t.key);
        for (const path of source.phoneFiles)
            KdeConnectService.shareUrl(phone.id, UtilityFiles.fileUri(path));
        if (phone.backend === "iitools") {
            source.transferKeys = PhoneTransfers.list.filter(t => t.dir === "out" && !before.includes(t.key)).map(t => t.key);
            if (source.transferKeys.length === 0)
                source.fail("");
        } else {
            // Its daemon only speaks at the end, and KdeConnectService passes that on as a notification.
            source.conclude("handed");
        }
    }

    /** Again to the same place, or back to picking one when that is not certain any more. */
    function retry() {
        if (source.route === "phone" || source.choice === "localSend" && source.peer?.ip === source.pickedIp)
            source.send();
        else
            source.outcome = "";
    }

    function cancel() {
        if (source.route === "phone") {
            // Waiting ones first: ending the running one would start the next.
            const open = source.transfers.filter(t => PhoneTransfers.isOpen(t));
            source.transferKeys = [];
            for (const t of open.filter(t => t.state === "queued").concat(open.filter(t => t.state !== "queued")))
                PhoneTransfers.cancel(t.key);
        } else {
            source._cancelling = true;
            LocalSend.cancelSend();
        }
    }

    /** The user is done with these files, sent or not. */
    function discard() {
        source.finish();
        LocalSend.clearDroppedFiles();
    }

    /**
     * The card folded. A phone transfer has an activity of its own from here (ProgressService),
     * with the same progress and a way to cancel it: two for one transfer would be one too many.
     */
    function folded() {
        if (source.route === "phone" && source.phase === "sending")
            source.finish();
    }

    function conclude(how) {
        source.outcome = how;
        ended.restart();
    }
    function fail(why) {
        source.trouble = why;
        source.conclude("failed");
    }
    /** The faces keep what they show while they fade, so what this send was about stays until the next. */
    function finish() {
        ended.stop();
        source.choice = "";
        source.outcome = "";
        source.trouble = "";
        source.transferKeys = [];
    }

    property Timer _ended: Timer {
        id: ended
        interval: 2600
        // A failure waits for an answer; whoever has seen a success is done with it.
        onTriggered: if (source.outcome !== "failed") source.finish()
    }

    // Deferred: letting go of the keys here would change the list that is being worked out.
    onTransfersChanged: Qt.callLater(source.settleTransfers)
    function settleTransfers() {
        if (source.transfers.length === 0 || source.outcome !== "" || source.transfers.some(t => PhoneTransfers.isOpen(t)))
            return;
        const failed = source.transfers.filter(t => t.state === "failed");
        if (failed.length > 0) {
            // Trying again is about the ones that did not arrive.
            source.phoneFiles = failed.map(t => t.path);
            source.count = failed.length;
            source.fail("");
            source.transferKeys = [];
        } else if (source.transfers.some(t => t.state === "done")) {
            source.conclude("sent");
        } else {
            source.finish(); // called off from the progress activity
        }
    }

    property bool _cancelling: false
    property Connections _localSend: Connections {
        target: LocalSend
        // Its files are let go a moment before it says it is done, while it is still sending.
        function onDroppedFilesChanged() {
            // A failed send started from another surface has no choice here, and ends with its files too.
            if (LocalSend.droppedFiles.length === 0 && source.choice !== "phone" && !LocalSend.sending && source.outcome !== "sent")
                source.finish();
        }
        function onSendingChanged() {
            if (!LocalSend.sending)
                return;
            source._cancelling = false;
            if (source.choice === "phone")
                return;
            // Started from another surface: it is still shown here. send() lets go of the last
            // outcome before it starts, so one still standing means this is not its doing.
            if (source.choice !== "localSend" || source.outcome !== "") {
                source.count = LocalSend.droppedFiles.length;
                source.destination = "";
            }
            ended.stop();
            source.outcome = "";
            source.trouble = "";
        }
        function onSendCompleted() {
            if (source.route === "localSend")
                source.conclude("sent");
        }
        // It can say so twice, in an event and in its exit code, and a cancelled send fails as well.
        function onSendFailed(message) {
            if (source.route === "localSend" && source.outcome === "" && !source._cancelling)
                source.fail(String(message));
        }
    }

    condition: LocalSend.currentTransfer !== null
        || LocalSend.droppedFiles.length > 0
        || LocalSend.sending
        || source.dragHovering
        || source.choice !== ""
        || source.outcome !== ""
}
