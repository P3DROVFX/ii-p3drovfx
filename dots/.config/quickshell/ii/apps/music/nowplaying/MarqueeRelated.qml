pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets
import qs.services
import qs.music
import "MarqueeLayout.js" as Layout

// Related music as a wall of tiles: songs, then the artists and albums behind them, set in
// rows that always reach both edges (short names take wider letters).
Item {
    id: root
    property string filter: "all"           // all | song | artist | album
    readonly property int columns: Math.max(1, Math.min(4, Math.round(width / 405)))

    readonly property alias view: list
    readonly property alias entries: related.entries
    readonly property alias failed: related.failed
    readonly property alias loading: related.loading
    NowPlayingRelatedMusic {
        id: related
        filter: root.filter
        columns: root.columns
    }

    readonly property int tileHeight: 120
    readonly property int gap: 4
    readonly property int nameSize: width < 700 ? 30 : 46
    readonly property int fixed: 12 + 96 + 18 + 22
    Repeater {
        id: probes
        model: root.steps
        Text {
            required property var modelData
            visible: false
            textFormat: Text.PlainText
            font.family: MusicStyle.fontMain
            font.pixelSize: 200
            font.letterSpacing: -4
            font.variableAxes: modelData
        }
    }
    readonly property var steps: [MusicStyle.axesMarquee[0], MusicStyle.axesMarquee[1], MusicStyle.axesMarquee[2], MusicStyle.axesMarquee[3]]
    MusicText {
        id: captionProbe
        visible: false
        font.pixelSize: MusicStyle.textLabelSize
        font.weight: MusicStyle.textLabelWeight
    }
    property var rows: []
    function layoutRows(): void {
        if (root.width <= 0 || probes.count < root.steps.length) return;
        const out = [];
        for (let i = 0; i < root.entries.length; i += root.columns) {
            const part = root.entries.slice(i, i + root.columns);
            // A lone last tile would stretch across the wall: leave it out of a full page.
            if (part.length < root.columns && out.length >= 3) break;
            const names = root.steps.map((_, s) => part.map(e => {
                probes.itemAt(s).text = e.title;
                return Math.min(root.width * 0.5, probes.itemAt(s).implicitWidth * root.nameSize / 200);
            }));
            const captions = part.map(e => { captionProbe.text = e.sub; return Math.min(240, captionProbe.implicitWidth); });
            const cells = Layout.justify(names, captions, root.fixed, root.width, root.gap);
            out.push(cells.map((c, j) => Object.assign({ entry: part[j] }, c)));
        }
        root.rows = out;
    }
    onEntriesChanged: Qt.callLater(root.layoutRows)
    onWidthChanged: Qt.callLater(root.layoutRows)
    onNameSizeChanged: Qt.callLater(root.layoutRows)

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        spacing: root.gap
        model: root.rows
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        ScrollBar.vertical: MusicScrollBar {}
        TouchpadScrollHandler {
            flickable: list
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
        }
        delegate: Item {
            id: line
            required property var modelData
            required property int index
            width: list.width
            height: root.tileHeight
            Repeater {
                model: line.modelData
                AbstractButton {
                    id: tile
                    required property var modelData
                    required property int index
                    readonly property var entry: modelData.entry
                    readonly property bool first: line.index === 0
                    readonly property bool last: line.index === root.rows.length - 1
                    readonly property bool atEnd: index === line.modelData.length - 1
                    x: modelData.x
                    width: modelData.width
                    height: root.tileHeight
                    hoverEnabled: true
                    Accessible.role: Accessible.Button
                    Accessible.name: entry.title + ", " + entry.sub
                    onClicked: entry.run()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        enabled: Boolean(tile.entry.item)
                        acceptedButtons: Qt.RightButton
                        onTapped: point => {
                            const p = tile.mapToItem(null, point.position.x, point.position.y);
                            MusicStore.openMenu("track", tile.entry.item, null, p.x, p.y);
                        }
                    }
                    background: Rectangle {
                        topLeftRadius: tile.first && tile.index === 0 ? 32 : 8
                        topRightRadius: tile.first && tile.atEnd ? 32 : 8
                        bottomLeftRadius: tile.last && tile.index === 0 ? 32 : 8
                        bottomRightRadius: tile.last && tile.atEnd ? 32 : 8
                        color: tile.down ? MusicStyle.marqueeWellActive : tile.hovered || tile.visualFocus ? MusicStyle.marqueeWellHover : MusicStyle.marqueeWell
                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        MusicFocusRing {
                            active: tile.visualFocus
                            inset: true
                            radiusValue: 8
                            ringColor: MusicStyle.marqueeInk
                        }
                    }
                    contentItem: Item {
                        MusicCover {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            size: 96
                            radius: tile.entry.kind === "artist" ? 48 : 22
                            url: tile.entry.cover
                        }
                        Column {
                            x: 12 + 96 + 18
                            width: tile.width - x - 12
                            anchors.verticalCenter: parent.verticalCenter
                            MusicText {
                                width: parent.width
                                text: tile.entry.title
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                axes: root.steps[tile.modelData.step]
                                color: MusicStyle.marqueeInk
                                font.pixelSize: root.nameSize
                                font.letterSpacing: -root.nameSize * 0.02
                                lineHeightMode: Text.FixedHeight
                                lineHeight: Math.round(root.nameSize * 1.12)
                            }
                            MusicText {
                                width: parent.width
                                text: tile.entry.sub
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: MusicStyle.marqueeInk
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textLabelWeight
                            }
                        }
                    }
                }
            }
        }
    }

    // Loading: the wall, empty and breathing.
    Column {
        anchors.fill: parent
        spacing: root.gap
        visible: root.loading
        clip: true
        SequentialAnimation on opacity {
            running: root.loading && MusicStyle.animate
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.5; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.5; to: 1; duration: 700; easing.type: Easing.InOutSine }
        }
        Repeater {
            model: 3
            Row {
                id: ghost
                required property int index
                spacing: root.gap
                Repeater {
                    model: root.columns
                    Rectangle {
                        required property int index
                        width: (root.width - root.gap * (root.columns - 1)) / root.columns
                        height: root.tileHeight
                        color: MusicStyle.marqueeWell
                        radius: 8
                    }
                }
            }
        }
    }
    Column {
        anchors.centerIn: parent
        spacing: MusicStyle.gapLarge
        visible: !root.loading && root.entries.length === 0
        MusicText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.failed ? Translation.tr("Could not load related songs") : Translation.tr("No related songs")
            color: MusicStyle.marqueeInk
            font.pixelSize: MusicStyle.textCardTitleSize
            font.weight: MusicStyle.textCardTitleWeight
        }
        NowPlayingStageButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.failed
            symbol: "refresh"
            text: Translation.tr("Try again")
            bg: MusicStyle.marqueeWell
            bgHover: MusicStyle.marqueeWellHover
            bgActive: MusicStyle.marqueeWellActive
            ink: MusicStyle.marqueeInk
            onClicked: related.reload()
        }
    }
}
