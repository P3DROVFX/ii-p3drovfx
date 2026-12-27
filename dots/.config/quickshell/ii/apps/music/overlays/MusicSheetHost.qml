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
    readonly property bool isMixProject: current?.kind === "mixProject"
    readonly property bool pushes: !isMixProject && width >= MusicStyle.sheetPushWidth
    property real topInset: 0          // the header stays reachable above the sheet

    function push(kind, args) {
        stack = stack.concat([{ kind: kind, args: args || ({}) }]);
    }
    function pop() {
        if (!stack.length) return;
        const it = sheet.item;
        if (it && "busy" in it && it.busy) return;
        if (isMixProject && MusicStyle.animate) {
            if (!leave.running) leave.start();
            return;
        }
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

    // The project sheet slides in over the page and back out.
    property real shown: 1
    onIsMixProjectChanged: {
        leave.stop();
        if (isMixProject && MusicStyle.animate) enter.restart();
        else shown = 1;
    }
    NumberAnimation {
        id: enter
        target: root
        property: "shown"
        from: 0; to: 1
        duration: MusicStyle.motionEnter.duration
        easing.type: MusicStyle.motionEnter.type
        easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
    }
    NumberAnimation {
        id: leave
        target: root
        property: "shown"
        to: 0
        duration: MusicStyle.motionFast.duration
        easing.type: Easing.InCubic
        onFinished: root.stack = root.stack.slice(0, -1)
    }

    anchors.fill: parent
    z: 22
    visible: open

    Rectangle {
        anchors.fill: parent
        visible: !root.pushes
        color: MusicStyle.colScrim
        opacity: Math.min(1, root.shown)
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
        anchors.topMargin: (root.isMixProject ? 0 : root.topInset) + MusicStyle.windowPadding
        width: Math.min(root.isMixProject ? 432 : MusicStyle.sheetWidth, root.width - MusicStyle.windowPadding * 2)
        focus: true
        opacity: Math.min(1, root.shown * 1.6)
        transform: Translate { x: (1 - root.shown) * 96 }
        // Recreated per stack entry so each sheet starts clean.
        sourceComponent: root.current ? sheets[root.current.kind] ?? null : null
        readonly property var sheets: ({ playlistEdit: editSheet, addToPlaylist: addSheet, addSongs: songsSheet, saveQueue: saveQueueSheet, mixProject: mixProjectSheet })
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
    Component {
        id: mixProjectSheet
        MixProjectSheet {
            args: root.current.args
            onDone: root.pop()
        }
    }
}
