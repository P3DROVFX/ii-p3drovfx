import QtQuick
import QtQuick.Layouts
import qs.music

// Brief notices (§10.4): one at a time, queued; 4 s, 8 s with an action; pauses on hover.
Item {
    id: root
    property var queue: []
    property var current: null
    readonly property bool isError: current?.kind === "error"

    implicitHeight: box.implicitHeight
    visible: box.opacity > 0

    function push(t) {
        queue = queue.concat([t]);
        if (!current) next();
    }
    function next() {
        if (!queue.length) {
            current = null;
            return;
        }
        current = queue[0];
        queue = queue.slice(1);
        timer.interval = current.actionLabel ? MusicStyle.toastActionDuration : MusicStyle.toastDuration;
        timer.restart();
    }

    Connections {
        target: MusicStore
        function onToastRequested(toast) { root.push(toast); }
    }

    Timer {
        id: timer
        running: !!root.current && !hover.hovered
        onTriggered: root.next()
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
        HoverHandler { id: hover }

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
                color: root.isError ? MusicStyle.colError : MusicStyle.colInverseOnSurface
            }
            MusicText {
                Layout.fillWidth: true
                text: root.current?.text || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.isError ? MusicStyle.colError : MusicStyle.colInverseOnSurface
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.menuItemTextWeight
            }
            MusicButton {
                visible: !!root.current?.actionLabel
                label: root.current?.actionLabel || ""
                kind: root.isError ? "error" : "text-inverse"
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
