pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.music

// The play queue for the shell, which passes it on to the phone (ii tools). MPRIS has no room
// for it: MusicMpris only publishes this socket's path (`ii:queue`), and what goes through it
// stays between two processes of the same user. JSON lines, both ways:
//   in   {"op":"watch","before":n,"after":n}   rows wanted around the current one
//        {"op":"select","id":uid}              play that row
//   out  {"index","total","start","more","rows":[{"id","title","artist","length","cover"}]}
//        on `watch` and on every change; `index` and `start` count from the queue's first row.
Scope {
    id: root
    property bool open: false
    // A new name every time: a server going away removes the file by name, and must not take the
    // one its successor (a reload, the process in the tray) has just made.
    property string address: ""
    onOpenChanged: {
        const folder = Quickshell.env("XDG_RUNTIME_DIR") || "";
        root.address = root.open && folder
            ? `${folder}/ii-music-queue-${Quickshell.processId}-${Date.now().toString(36)}.sock` : "";
    }

    signal changed()
    // A new track moves the index, the rows and the window in turn: one message for all.
    readonly property string stamp: `${MusicPlayer.queueVersion} ${MusicPlayer.currentIndex} ${MusicPlayer.queueTotalCount} ${MusicPlayer.queueHasMore}`
    onStampChanged: if (root.address) settle.restart()
    Timer { id: settle; interval: 60; onTriggered: root.changed() }

    readonly property int maxRows: 400

    // The player holds a window of a long queue; rows before and after it wait in plain arrays.
    function rowAt(i: int): var {
        const head = MusicPlayer.windowHead.length;
        if (i < head) return MusicPlayer.windowHead[i];
        if (i < head + MusicPlayer.queue.count) return MusicPlayer.queue.get(i - head);
        return MusicPlayer.windowTail[i - head - MusicPlayer.queue.count];
    }
    function total(): int {
        return MusicPlayer.windowHead.length + MusicPlayer.queue.count + MusicPlayer.windowTail.length;
    }
    function snapshot(before: int, after: int): var {
        const total = root.total();
        const index = MusicPlayer.currentIndex < 0 ? -1 : MusicPlayer.windowHead.length + MusicPlayer.currentIndex;
        const start = Math.max(0, index - before);
        const end = Math.min(total, Math.max(0, index) + after + 1, start + root.maxRows);
        const rows = [];
        for (let i = start; i < end; i++) {
            const row = root.rowAt(i);
            rows.push({
                id: String(row?.uid || ""),
                title: String(row?.title || ""),
                artist: String(row?.artistsText || ""),
                length: Math.round(Number(row?.durationMs || 0)),
                cover: MusicStyle.thumb(String(row?.coverUrl || ""), 180)
            });
        }
        return { index: index, total: total, start: start, more: Boolean(MusicPlayer.queueHasMore), rows: rows };
    }

    // By uid: the queue may have moved since the list was drawn.
    function select(uid: string): void {
        if (!uid) return;
        const total = root.total();
        for (let i = 0; i < total; i++) {
            if (root.rowAt(i)?.uid !== uid) continue;
            const local = i - MusicPlayer.windowHead.length;
            if (local === MusicPlayer.currentIndex) {
                if (!MusicPlayer.isPlaying && !MusicPlayer.isLoading) MusicPlayer.togglePlay();
            } else if (local >= 0 && local < MusicPlayer.queue.count) MusicPlayer.selectTrack(local);
            else MusicPlayer.rewindowAndPlay(i);
            return;
        }
    }

    SocketServer {
        active: root.address !== ""
        path: root.address
        handler: Socket {
            id: client
            property int before: 0
            property int after: -1      // nothing asked yet
            property string sent: ""
            function push(): void {
                if (!client.connected || client.after < 0) return;
                const text = JSON.stringify(root.snapshot(client.before, client.after));
                if (text === client.sent) return;
                client.sent = text;
                client.write(text + "\n");
                client.flush();
            }
            parser: SplitParser {
                onRead: line => {
                    let msg = null;
                    try { msg = JSON.parse(line); } catch (e) { return; }
                    if (msg?.op === "select") root.select(String(msg.id || ""));
                    else if (msg?.op === "watch") {
                        client.before = Math.max(0, Math.min(root.maxRows, Number(msg.before) || 0));
                        client.after = Math.max(0, Math.min(root.maxRows, Number(msg.after) || 0));
                        client.sent = "";
                        client.push();
                    }
                }
            }
            property Connections watcher: Connections {
                target: root
                function onChanged() { client.push(); }
            }
        }
    }
}
