import QtQuick
import QtQuick.Layouts
import qs.music

// Brief notices (§10.4): one at a time, queued; 4 s, 8 s with an action; waits
// while the pointer moves over it, but not for one that was left there.
Item {
    id: root
    property var queue: []
    property var current: null
    readonly property bool hovered: hover.hovered
    readonly property bool held: hovered && rest.running
    readonly property bool isError: current?.kind === "error"

    implicitHeight: box.implicitHeight
    visible: box.opacity > 0

    // The same notice again, or another of its group (which source is on), takes the place of the
    // one before it: in line, each would show for its full time after it stopped being true.
    function push(t) {
        const key = keyOf(t);
        queue = queue.filter(q => keyOf(q) !== key);
        if (!current || keyOf(current) === key)
            show(t);
        else
            queue = queue.concat([t]);
    }
    function keyOf(t): string {
        return t.group || t.text;
    }
    function next() {
        if (!queue.length) {
            current = null;
            return;
        }
        const t = queue[0];
        queue = queue.slice(1);
        show(t);
    }
    function show(t) {
        current = t;
        timer.interval = t.actionLabel ? MusicStyle.toastActionDuration : MusicStyle.toastDuration;
        if (!held) timer.restart();
    }

    Connections {
        target: MusicStore
        function onToastRequested(toast) { root.push(toast); }
    }

    Timer {
        id: timer
        running: !!root.current && !root.held
        onTriggered: root.next()
    }
    Timer {
        id: rest
        interval: MusicStyle.toastDuration
    }

    Rectangle {
        id: box
        width: parent.width
        implicitHeight: Math.max(MusicStyle.toastMinHeight, row.implicitHeight + MusicStyle.toastPad * 2)
        radius: MusicStyle.toastRadius
        color: root.isError ? MusicStyle.colErrorContainer : MusicStyle.colInverseSurface
        opacity: root.current ? 1 : 0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
        HoverHandler {
            id: hover
            onPointChanged: if (hovered) rest.restart()
        }

        RowLayout {
            id: row
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.toastPadLeft
            anchors.rightMargin: MusicStyle.toastPad
            spacing: MusicStyle.gap
            MusicIcon {
                visible: !!root.current?.icon
                symbol: root.current?.icon || ""
                size: MusicStyle.iconNormal
                color: root.isError ? MusicStyle.colOnSurface : MusicStyle.colInverseOnSurface
            }
            MusicText {
                Layout.fillWidth: true
                text: root.current?.text || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.isError ? MusicStyle.colOnSurface : MusicStyle.colInverseOnSurface
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.menuItemTextWeight
            }
            MusicButton {
                visible: !!root.current?.actionLabel
                label: root.current?.actionLabel || ""
                kind: root.isError ? "text" : "text-inverse"
                size: MusicStyle.buttonHeightSmall
                onClicked: {
                    const fn = root.current?.actionFn;
                    root.next();
                    if (fn) fn();
                }
            }
        }
    }
}
