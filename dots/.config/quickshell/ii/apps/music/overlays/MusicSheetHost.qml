pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// Hosts the side sheets as a stack (AddToPlaylist can stack a PlaylistEdit on top).
// Wide windows (≥ pushWidth) reserve room in the shell; narrower ones overlay with a scrim.
Item {
    id: root
    property var stack: []
    readonly property var current: stack.length ? stack[stack.length - 1] : null
    readonly property bool open: !!current
    readonly property bool pushes: width >= MusicStyle.sheetPushWidth
    property real topInset: 0          // the header stays reachable above the sheet

    function push(kind, args) {
        stack = stack.concat([{ kind: kind, args: args || ({}) }]);
    }
    function pop() {
        if (!stack.length) return;
        const it = sheet.item;
        if (it && "busy" in it && it.busy) return;
        stack = stack.slice(0, -1);
    }
    function requestClose() {
        if (!stack.length) return;
        const it = sheet.item;
        if (it && "busy" in it && it.busy) return;
        if (it && typeof it.closeRequested === "function") {
            it.closeRequested();
            return;
        }
        pop();
    }
    function closeAll() {
        stack = [];
    }

    anchors.fill: parent
    z: 22
    visible: open

    Rectangle {
        anchors.fill: parent
        visible: !root.pushes
        color: MusicStyle.colScrim
        MouseArea {
            anchors.fill: parent
            onClicked: root.requestClose()
        }
    }
    Loader {
        id: sheet
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: MusicStyle.windowPadding
        anchors.topMargin: root.topInset + MusicStyle.windowPadding
        width: Math.min(MusicStyle.sheetWidth, root.width - MusicStyle.windowPadding * 2)
        focus: true
        // Recreated per stack entry so each sheet starts clean.
        sourceComponent: root.current ? sheets[root.current.kind] ?? null : null
        readonly property var sheets: ({ playlistEdit: editSheet, addToPlaylist: addSheet, addSongs: songsSheet, saveQueue: saveQueueSheet })
        Keys.onEscapePressed: event => {
            event.accepted = true;
            root.requestClose();
        }
        onLoaded: if (item) item.forceActiveFocus()
    }
    Component {
        id: editSheet
        PlaylistEditSheet {
            args: root.current.args
            onDone: root.pop()
        }
    }
    Component {
        id: addSheet
        AddToPlaylistSheet {
            args: root.current.args
            onDone: root.pop()
            onCreateRequested: callback => root.push("playlistEdit", { onCreated: callback })
        }
    }
    Component {
        id: songsSheet
        AddSongsSheet {
            args: root.current.args
            onDone: root.pop()
        }
    }
    Component {
        id: saveQueueSheet
        SaveQueueSheet {
            args: root.current.args
            onDone: root.pop()
        }
    }
}
