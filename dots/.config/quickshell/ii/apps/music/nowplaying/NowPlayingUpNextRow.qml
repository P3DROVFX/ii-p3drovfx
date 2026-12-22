pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.services
import qs.music

// One song of NowPlayingUpNext, queued (with the drag handle) or recommended (`index` -1, with
// a button that adds it to the queue).
AbstractButton {
    id: row
    required property var view             // NowPlayingUpNext
    required property var song
    property int index: -1
    property bool playing: false
    property bool played: false
    property bool first: false
    property bool last: false
    property bool lifted: false
    signal chosen()
    function openMenu(anchor, x: real, y: real): void {
        MusicStore.openMenu(row.index >= 0 ? "queue" : "track", row.song, anchor, x, y, row.index);
    }

    readonly property color ink: row.playing ? row.view.nowInk : row.view.ink
    readonly property color sub: row.playing ? row.view.nowInk : row.view.sub
    readonly property real lengthMs: Number(song?.durationMs || Number(song?.duration || 0) * 1000) || 0
    readonly property bool unavailable: song?.available === false
    readonly property string artist: MusicStore.subtitle(song) || Translation.tr("Unknown artist")
    readonly property bool columned: row.view.big && !row.view.narrow     // artist in its own column
    height: row.view.rowHeight
    hoverEnabled: true
    Accessible.role: Accessible.ListItem
    Accessible.name: [song?.title, artist].filter(Boolean).join(", ")
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    onClicked: {
        if (unavailable) MusicStore.toast(Translation.tr("This song is not available"), "block", "info", "", null);
        else row.chosen();
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            const p = row.mapToItem(null, point.position.x, point.position.y);
            row.openMenu(null, p.x, p.y);
        }
    }
    Keys.onMenuPressed: row.openMenu(row, 0, 0)

    background: Rectangle {
        readonly property real upper: row.first || row.lifted ? row.view.outer : 8
        readonly property real lower: row.last || row.lifted ? row.view.outer : 8
        topLeftRadius: upper
        topRightRadius: upper
        bottomLeftRadius: lower
        bottomRightRadius: lower
        color: row.playing ? row.view.nowBg : row.down || row.lifted ? row.view.rowActive : row.hovered || row.visualFocus ? row.view.rowHover : row.view.rowColor
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: row.visualFocus
            inset: true
            radiusValue: parent.upper
            ringColor: row.ink
        }
    }

    contentItem: Item {
        opacity: row.played ? 0.65 : 1
        Item {
            id: coverBox
            x: 10
            width: row.view.coverSize
            height: parent.height
            MusicCover {
                anchors.centerIn: parent
                size: row.view.coverSize
                radius: row.view.coverRadius
                url: row.song?.coverUrl || row.song?.thumbnail || ""
            }
        }
        Column {
            id: names
            anchors.left: coverBox.right
            anchors.leftMargin: row.view.big ? 16 : 10
            anchors.right: row.columned ? artistCol.left : length.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            MusicText {
                width: parent.width
                text: row.song?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.ink
                opacity: row.unavailable ? 0.6 : 1
                axes: row.view.big ? MusicStyle.axesMarqueeText : null
                font.pixelSize: row.view.titleSize
                font.letterSpacing: row.view.big ? -row.view.titleSize * 0.02 : 0
                font.weight: MusicStyle.textTitleRowWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(row.view.titleSize * 1.24)
            }
            MusicText {
                width: parent.width
                visible: !row.columned
                text: row.artist
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.sub
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
        MusicText {
            id: artistCol
            visible: row.columned
            width: 200
            anchors.right: length.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: row.artist
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: row.ink
            font.pixelSize: 16
            font.weight: Font.DemiBold
        }
        MusicText {
            id: length
            width: row.view.big ? 56 : 44
            anchors.right: grip.left
            anchors.rightMargin: row.view.big ? 16 : 4
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: row.lengthMs > 0 ? MusicStyle.formatTime(row.lengthMs) : ""
            color: row.view.big ? row.ink : row.sub
            font.pixelSize: row.view.big ? 15 : 13
            font.weight: Font.DemiBold
            font.features: MusicStyle.tabular
        }
        Item {
            id: grip
            width: row.view.big ? 44 : 40
            height: parent.height
            anchors.right: parent.right
            anchors.rightMargin: row.view.big ? 10 : 2
            visible: row.index >= 0 && !row.played
            MusicIcon {
                anchors.centerIn: parent
                symbol: !row.playing ? "drag_indicator" : MusicPlayer.isPlaying ? "graphic_eq" : "pause"
                size: 22
                color: row.ink
                opacity: gripMouse.containsMouse || row.lifted || row.playing ? 1 : 0.75
            }
            MouseArea {
                id: gripMouse
                anchors.fill: parent
                enabled: !row.playing
                hoverEnabled: true
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                function viewY(mouse): real { return gripMouse.mapToItem(row.view, mouse.x, mouse.y).y; }
                onPressed: mouse => row.view.beginDrag(row.index, viewY(mouse))
                onPositionChanged: mouse => {
                    if (!pressed) return;
                    row.view.pointerY = viewY(mouse);
                    row.view.updateDrag();
                }
                onReleased: row.view.endDrag()
                onCanceled: row.view.endDrag()
            }
        }
        NowPlayingStageButton {
            anchors.right: parent.right
            anchors.rightMargin: row.view.big ? 10 : 2
            anchors.verticalCenter: parent.verticalCenter
            visible: row.index < 0
            implicitWidth: grip.width
            implicitHeight: 40
            symbol: "add"
            iconPx: 22
            label: Translation.tr("Add to queue")
            bg: "transparent"
            bgHover: row.view.rowActive
            bgActive: row.view.rowActive
            ink: row.ink
            onClicked: MusicPlayer.enqueue(row.song, false)
        }
    }
}
