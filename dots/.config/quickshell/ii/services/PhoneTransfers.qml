pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions

/**
 * Files going between this PC and a phone over ii link, both ways: what the island, the live
 * notification and the ii tools app show of them.
 *
 * Files for a phone wait their turn here, one at a time per phone: over the link's socket a
 * second file's header would drop the first, and lanes expire while the phone is busy.
 * IiLinkService feeds the helper's events in; nothing here talks to the network.
 */
Singleton {
    id: root

    /// Newest first: { key, dir: "out" | "in", dev, device, id, name, path, size, done, speed, state, batch, at }.
    /// `state` is queued | running | sent (the phone has yet to confirm) | done | failed | cancelled.
    property var list: []
    readonly property int keep: 20

    readonly property var _open: ["queued", "running", "sent"]
    function isOpen(t: var): bool {
        return root._open.includes(t.state);
    }

    // ── To the phone ────────────────────────────────────────────────────

    property int _serial: 1
    function send(dev: string, device: string, path: string): void {
        const id = 800000 + root._serial++;
        root._add({ dir: "out", dev: dev, device: device, id: id, name: path.split("/").pop(), path: path, size: 0, state: "queued" });
        root._pump(dev);
    }
    function _pump(dev: string): void {
        const mine = root.list.filter(t => t.dir === "out" && t.dev === dev);
        if (mine.some(t => t.state === "running" || t.state === "sent"))
            return;
        const next = mine.filter(t => t.state === "queued").pop(); // the list is newest first
        if (!next)
            return;
        root._set(next.key, { state: "running" });
        IiLinkService.send({ op: "sendFile", dev: dev, id: next.id, path: next.path, purpose: "share" });
    }
    function cancel(key: string): void {
        const t = root.list.find(x => x.key === key);
        if (t?.dir !== "out" || !root.isOpen(t))
            return;
        if (t.state !== "queued")
            IiLinkService.send({ op: "cancelFile", dev: t.dev, id: t.id });
        root._end(key, "cancelled");
    }
    function cancelSending(): void {
        // The waiting ones first, or each one cancelled would let the next start.
        const open = root.list.filter(t => t.dir === "out" && root.isOpen(t));
        for (const t of open.filter(t => t.state === "queued").concat(open.filter(t => t.state !== "queued")))
            root.cancel(t.key);
    }
    function retry(key: string): void {
        const t = root.list.find(x => x.key === key);
        if (t?.dir !== "out" || root.isOpen(t) || IiLinkService.connections[t.dev] === undefined)
            return;
        root.list = root.list.filter(x => x.key !== key);
        root.send(t.dev, t.device, t.path);
    }
    function clear(): void {
        root.list = root.list.filter(t => root.isOpen(t));
    }

    // ── What the helper and the phone say ───────────────────────────────

    function incoming(dev: string, device: string, id: var, name: string, size: real): void {
        root._add({ dir: "in", dev: dev, device: device, id: Number(id), name: name, path: "", size: size, state: "running" });
    }
    function _find(dir: string, dev: string, id: var): var {
        return root.list.find(t => t.dir === dir && t.dev === dev && t.id === Number(id) && root.isOpen(t)) ?? null;
    }
    function progress(dir: string, dev: string, id: var, done: real, size: real): void {
        const t = root._find(dir, dev, id);
        if (!t)
            return;
        const now = Date.now(), span = now - t.seen;
        const fields = { done: done, size: size > 0 ? size : t.size };
        if (span >= 200) {
            const speed = Math.max(0, done - t.done) * 1000 / span;
            fields.speed = t.speed > 0 ? t.speed * 0.7 + speed * 0.3 : t.done > 0 ? speed : 0;
            fields.seen = now;
        }
        root._set(t.key, fields);
    }
    /// The bytes left this PC; the phone still says whether it kept them.
    function sent(dev: string, id: var): void {
        const t = root._find("out", dev, id);
        if (!t)
            return;
        root._set(t.key, { state: "sent", done: t.size, seen: Date.now() });
        confirm.restart();
    }
    function finished(dir: string, dev: string, id: var, path: string): void {
        const t = root._find(dir, dev, id);
        if (t)
            root._end(t.key, "done", path ? { path: path, name: path.split("/").pop() } : {});
    }
    /// `why` is the phone's code, if it was the phone that refused: disabled, too_large, write…
    function failed(dir: string, dev: string, id: var, why: var): void {
        const t = root._find(dir, dev, id);
        if (t)
            root._end(t.key, "failed", { why: String(why ?? "") });
    }

    Timer { // an app that never confirms must not hold the next file back
        id: confirm
        interval: 45000
        onTriggered: {
            for (const t of root.list.filter(t => t.state === "sent")) {
                if (Date.now() - t.seen >= confirm.interval - 500)
                    root._end(t.key, "done");
                else
                    confirm.restart();
            }
        }
    }
    Connections {
        target: IiLinkService
        function onConnectionsChanged(): void {
            for (const t of root.list.filter(t => root.isOpen(t) && IiLinkService.connections[t.dev] === undefined)) {
                // A lane outlives the link's socket: while bytes move, the helper has the last word.
                if (IiLinkService.running && t.state === "running" && t.done > 0)
                    continue;
                root._end(t.key, "failed");
            }
        }
    }

    // ── The list ────────────────────────────────────────────────────────

    /// Files that follow each other are one batch: one live card, one notification at the end.
    property var _batch: ({ out: 0, in: 0 })
    function _add(t: var): void {
        if (!root.list.some(x => x.dir === t.dir && root.isOpen(x))) {
            root._batch[t.dir]++;
            root._began[t.dir] = Date.now();
            late.restart();
        }
        const now = Date.now();
        const item = Object.assign({ key: `${t.dir}:${t.dev}:${t.id}:${now}`, done: 0, speed: 0, batch: root._batch[t.dir], at: now, seen: now }, t);
        const open = [item, ...root.list];
        let ended = 0;
        // What a batch still going already did stays: its count needs them.
        root.list = open.filter(x => root.isOpen(x) || x.batch === root._batch[x.dir] || ++ended <= root.keep);
        root._show(t.dir);
    }
    function _set(key: string, fields: var): void {
        const at = root.list.findIndex(t => t.key === key);
        if (at < 0)
            return;
        const next = root.list.slice();
        next[at] = Object.assign({}, next[at], fields);
        root.list = next;
        root._show(next[at].dir);
    }
    function _end(key: string, state: string, more: var): void {
        const t = root.list.find(x => x.key === key);
        if (!t)
            return;
        root._set(key, Object.assign({ state: state, speed: 0, at: Date.now() }, state === "done" ? { done: t.size } : {}, more ?? {}));
        if (t.dir === "out")
            root._pump(t.dev);
        if (!root.list.some(x => x.dir === t.dir && root.isOpen(x)))
            root._batchOver(t.dir);
    }

    // ── Live notification and island ────────────────────────────────────

    property var _began: ({ out: 0, in: 0 })
    property var _shown: ({ out: false, in: false })
    readonly property int grace: 700 // a photo is there before a card would be readable
    Timer {
        id: late
        interval: root.grace
        onTriggered: {
            root._show("out");
            root._show("in");
        }
    }

    function sizeText(bytes: real): string {
        const units = ["B", "KB", "MB", "GB"];
        let v = bytes, u = 0;
        while (v >= 1024 && u < units.length - 1) {
            v /= 1024;
            u++;
        }
        return `${v.toFixed(u < 2 || v >= 100 ? 0 : 1)} ${units[u]}`;
    }
    function _files(dir: string): var {
        return root.list.filter(t => t.dir === dir && t.batch === root._batch[dir]);
    }
    function _show(dir: string): void {
        const files = root._files(dir);
        const now = files.find(t => t.state === "running" || t.state === "sent") ?? files.find(t => t.state === "queued");
        if (!now || Date.now() - root._began[dir] < root.grace - 20)
            return;
        const over = files.filter(t => !root.isOpen(t)).length;
        const part = now.size > 0 ? Math.min(1, now.done / now.size) : 0;
        const progress = (over + part) / files.length;
        const percent = Math.round(progress * 100);
        const out = dir === "out";
        const status = files.length > 1
            ? (out ? Translation.tr("Sending %1 files to %2") : Translation.tr("Receiving %1 files from %2")).arg(files.length).arg(now.device)
            : (out ? Translation.tr("Sending to %1") : Translation.tr("Receiving from %1")).arg(now.device);
        const left = now.speed > 0 && now.size > 0 ? Math.ceil((now.size - now.done) / now.speed) : 0;
        const amount = now.size > 0 ? Translation.tr("%1 of %2").arg(root.sizeText(now.done)).arg(root.sizeText(now.size)) : "";
        const speed = now.speed > 0 ? `${root.sizeText(now.speed)}/s` : "";
        const eta = files.length === 1 && left > 0 ? (left >= 60 ? Translation.tr("%1 min").arg(Math.ceil(left / 60)) : Translation.tr("%1 s").arg(left)) : "";
        root._shown[dir] = true;
        ProgressService.reportLiveJob(`phoneTransfer:${dir}`, {
            appName: "ii tools",
            icon: out ? "send_to_mobile" : "mobile_arrow_down",
            percent: percent,
            message: status,
            speedText: speed,
            progressText: amount,
            etaText: eta,
            cancel: out ? () => root.cancelSending() : null
        }, Object.assign({
            appName: "ii tools",
            appIcon: "ii-iitools",
            iconName: out ? "send_to_mobile" : "mobile_arrow_down",
            status: status,
            chipLabel: eta ? Translation.tr("Time left") : files.length > 1 ? Translation.tr("File") : Translation.tr("Progress"),
            chipValue: eta || (files.length > 1 ? `${Math.min(files.length, over + 1)}/${files.length}` : `${percent}%`),
            detail: [now.name, amount, speed].filter(Boolean).join(" · "),
            progress: progress,
            indeterminate: files.length === 1 && now.size <= 0
        }, out ? { actionLabel: Translation.tr("Cancel"), actionIcon: "close", onAction: () => root.cancelSending() } : {}));
    }
    function _batchOver(dir: string): void {
        const files = root._files(dir);
        const done = files.filter(t => t.state === "done"), failed = files.filter(t => t.state === "failed");
        const state = failed.length > 0 ? "failed" : done.length > 0 ? "completed" : "cleared";
        if (root._shown[dir]) {
            root._shown[dir] = false;
            ProgressService.finishLiveJob(`phoneTransfer:${dir}`, state, state === "failed" ? Translation.tr("Transfer failed") : Translation.tr("Transfer complete"));
        }
        // Files that arrive have the corner popup; the ones that leave had nothing.
        if (dir !== "out" || state === "cleared")
            return;
        const device = files[0].device, bad = state === "failed";
        Notifications.publishInternalNotification({
            appName: "ii tools",
            appIcon: "ii-iitools",
            category: bad ? "transfer.error" : "transfer.complete",
            summary: bad ? Translation.tr("Could not send to %1").arg(device) : Translation.tr("Sent to %1").arg(device),
            body: bad && files.length > 1 ? Translation.tr("%1 of %2 files did not arrive").arg(failed.length).arg(files.length)
                : files.length > 1 ? Translation.tr("%1 files").arg(done.length) : files[0].name,
            urgency: bad ? "critical" : "normal",
            sound: bad
        });
    }
}
