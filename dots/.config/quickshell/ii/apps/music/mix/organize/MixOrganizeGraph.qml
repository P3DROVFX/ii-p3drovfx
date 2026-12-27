pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.services
import qs.music
import "../../MusicMixLogic.js" as MixLogic

// Synchronized before/after cover rows, bezier threads, junction badges, and BPM line chart.
// Virtualizes covers horizontally so sets from 3 to 300 songs stay fast and responsive.
Rectangle {
    id: root

    property var tracks: []          // Original/current order track objects
    property var orderedIds: []      // Proposed order videoIds
    property var customPairs: ({})   // Map "fromId->toId": true for preserved custom transitions
    property string anchorId: ""
    property bool loading: false
    property string hoveredId: ""

    // Short sets spread over a wide card; long ones scroll.
    readonly property int slotW: root.trackCount > 0 ? Math.max(86, Math.min(140, Math.floor(flick.width / root.trackCount))) : 86
    readonly property int tileW: 72
    readonly property int trackCount: Array.isArray(tracks) ? tracks.length : 0
    readonly property int contentW: Math.max(0, trackCount * slotW)
    readonly property bool needsScroll: contentW > flick.width

    // Lookup: videoId -> new position index
    readonly property var posById: {
        const m = {};
        const ids = Array.from(root.orderedIds || []);
        for (let i = 0; i < ids.length; i++) {
            m[String(ids[i])] = i;
        }
        return m;
    }

    // Lookup: videoId -> track metadata (bpm, camelot, title, coverUrl)
    readonly property var metaList: {
        const out = [];
        const list = Array.from(root.tracks || []);
        for (let i = 0; i < list.length; i++) {
            const t = list[i] || {};
            const vid = String(t.videoId || "");
            const a = MusicMix.analysis.analysisOf(vid) || {};
            out.push({
                index: i,
                videoId: vid,
                title: String(t.title || vid),
                coverUrl: String(t.coverUrl || t.thumbnail || ""),
                bpm: Number(a.bpm || t.bpm || 0),
                camelot: String(a.camelot || t.camelot || "")
            });
        }
        return out;
    }

    readonly property var metaById: {
        const m = {};
        const list = root.metaList;
        for (let i = 0; i < list.length; i++) {
            m[list[i].videoId] = list[i];
        }
        return m;
    }

    readonly property real minBpm: {
        let lo = 999;
        for (const m of root.metaList) {
            if (m.bpm > 0 && m.bpm < lo) lo = m.bpm;
        }
        return lo < 999 ? lo : 90;
    }

    readonly property real maxBpm: {
        let hi = 0;
        for (const m of root.metaList) {
            if (m.bpm > hi) hi = m.bpm;
        }
        return hi > root.minBpm ? hi : (root.minBpm + 30);
    }

    function bpmY(bpm, h) {
        const span = Math.max(1, root.maxBpm - root.minBpm);
        const norm = (bpm - root.minBpm) / span;
        return (h - 10) - norm * (h - 22);
    }

    function beforeLinePoints(h) {
        const pts = [];
        const list = root.metaList;
        for (let i = 0; i < list.length; i++) {
            const x = i * root.slotW + 42;
            const y = bpmY(list[i].bpm || root.minBpm, h);
            pts.push(Qt.point(x, y));
        }
        return pts;
    }

    // The line bends from the old order to the new one while the covers travel.
    readonly property var afterBpms: Array.from(root.orderedIds || []).map(id => Number(root.metaById[String(id)]?.bpm) || root.minBpm)
    property var _fromBpms: []
    property var _toBpms: []
    property real lineMorph: 1
    function _shownBpm(i: int): real {
        const to = root._toBpms[i] ?? root.minBpm;
        const from = root._fromBpms[i] ?? to;
        return from + (to - from) * root.lineMorph;
    }
    function _bendLine(): void {
        const next = root.afterBpms;
        if (JSON.stringify(next) === JSON.stringify(root._toBpms)) return;
        const shown = next.map((_, i) => root._toBpms.length === next.length ? root._shownBpm(i) : (root.metaList[i]?.bpm || next[i]));
        lineAnim.stop();
        root._fromBpms = shown;
        root.lineMorph = MusicStyle.animate ? 0 : 1;
        root._toBpms = next;
        if (MusicStyle.animate) lineAnim.start();
    }
    onAfterBpmsChanged: root._bendLine()
    NumberAnimation {
        id: lineAnim
        target: root
        property: "lineMorph"
        from: 0; to: 1
        duration: 450
        easing.type: Easing.OutCubic
    }

    // The marks between covers step aside while the covers cross.
    property var badgeIds: []
    property bool badgesShown: false
    function _moveBadges(): void {
        const next = Array.from(root.orderedIds || []);
        if (JSON.stringify(next) === JSON.stringify(root.badgeIds) && root.badgesShown) return;
        if (!MusicStyle.animate || root.badgeIds.length === 0) {
            root.badgeIds = next;
            root.badgesShown = true;
            return;
        }
        root.badgesShown = false;
        badgeTimer.restart();
    }
    onOrderedIdsChanged: root._moveBadges()
    Component.onCompleted: { root._bendLine(); root._moveBadges(); }
    Timer {
        id: badgeTimer
        interval: 380
        onTriggered: {
            root.badgeIds = Array.from(root.orderedIds || []);
            root.badgesShown = true;
        }
    }

    function afterLinePoints(h) {
        const pts = [];
        const n = root._toBpms.length;
        for (let i = 0; i < n; i++) {
            const x = i * root.slotW + 42;
            const y = bpmY(root._shownBpm(i), h);
            pts.push(Qt.point(x, y));
        }
        return pts;
    }

    function visibleIndices(scrollX, viewW) {
        const n = root.trackCount;
        if (n === 0) return [];
        const lo = Math.max(0, Math.floor(scrollX / root.slotW) - 1);
        const hi = Math.min(n - 1, Math.ceil((scrollX + viewW) / root.slotW) + 1);
        const arr = [];
        for (let i = lo; i <= hi; i++) arr.push(i);
        return arr;
    }

    function threadColor(origIdx, newIdx) {
        const vid = root.metaList[origIdx]?.videoId || "";
        if (origIdx === 0 || (root.anchorId && vid === root.anchorId))
            return MusicStyle.colPrimary;
        if (origIdx === newIdx)
            return MusicStyle.colOutline;
        return (origIdx % 2 === 1) ? MusicStyle.mixThreadA : MusicStyle.colTertiary;
    }

    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1
    opacity: root.loading ? 0.90 : 1.0
    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation { duration: MusicStyle.motionFast.duration }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 16
        anchors.bottomMargin: 14
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        spacing: 0

        // Top header row
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 24

            MusicText {
                text: Translation.tr("As it is")
                font.pixelSize: 16
                font.weight: 700
                color: MusicStyle.colOnSurface
            }

            Item { Layout.fillWidth: true }

            MusicText {
                visible: root.width > 460
                text: Translation.tr("BPM and key below each cover")
                font.pixelSize: 13
                font.weight: 450
                color: MusicStyle.colSubtext
            }
        }

        Item { Layout.preferredHeight: 8 }

        // Synchronized horizontal viewport (rows + threads + badges + BPM chart)
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            // Covers overshoot when they land: only a scrolling set needs the cut.
            clip: root.needsScroll
            contentWidth: Math.max(width, root.contentW)
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds
            interactive: root.needsScroll

            WheelHandler {
                enabled: root.needsScroll
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                        ? event.angleDelta.x
                        : event.angleDelta.y;
                    const maxX = Math.max(0, flick.contentWidth - flick.width);
                    flick.contentX = Math.max(0, Math.min(maxX, flick.contentX - delta * 0.8));
                    event.accepted = true;
                }
            }

            Item {
                id: canvas
                width: Math.max(flick.width, root.contentW)
                height: flick.height

                // Vertical layout allocation inside canvas
                readonly property real rowH: 112
                readonly property real topRowY: 0
                readonly property real threadsY: rowH + 6
                // Without the height for a readable line, the threads take its place.
                readonly property bool showChart: height >= 118 + 60 + rowH + 36 + 40
                readonly property real botRowY: height >= 520 ? 274
                    : Math.max(threadsY + 60, height - rowH - (showChart ? Math.max(76, Math.min(138, height - 118 - 100 - rowH)) : 36))
                readonly property real threadsH: Math.max(40, botRowY - threadsY - 2)
                readonly property real legendY: botRowY + rowH + 6
                readonly property real chartY: legendY + 30
                readonly property real chartH: Math.max(48, height - chartY)

                // Top row: "As it is" (virtualized)
                Item {
                    x: 0
                    y: canvas.topRowY
                    width: canvas.width
                    height: canvas.rowH

                    Repeater {
                        model: root.trackCount
                        delegate: Item {
                            id: topTile
                            required property int index
                            readonly property var m: root.metaList[index] || ({})
                            readonly property bool dimmed: root.hoveredId.length > 0 && root.hoveredId !== m.videoId
                            readonly property bool inView: (x + width) >= flick.contentX - root.slotW && x <= flick.contentX + flick.width + root.slotW

                            x: index * root.slotW
                            y: 0
                            width: 84
                            height: canvas.rowH
                            opacity: dimmed ? 0.3 : 1.0
                            Behavior on opacity {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }

                            Loader {
                                anchors.fill: parent
                                active: topTile.inView
                                sourceComponent: Item {
                                    Column {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        spacing: 4

                                        MusicCover {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            size: root.tileW
                                            radius: 20
                                            url: topTile.m.coverUrl || ""
                                        }

                                        MusicText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: topTile.m.bpm > 0 ? String(Math.round(topTile.m.bpm)) : "—"
                                            font.pixelSize: 14
                                            font.weight: 700
                                            font.features: ({ "tnum": 1 })
                                            lineHeightMode: Text.FixedHeight
                                            lineHeight: 18
                                            color: MusicStyle.colOnSurface
                                        }

                                        MusicText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: topTile.m.camelot || ""
                                            font.pixelSize: 12
                                            font.weight: 600
                                            lineHeightMode: Text.FixedHeight
                                            lineHeight: 14
                                            color: MusicStyle.colSubtext
                                        }
                                    }

                                    HoverHandler {
                                        id: topHover
                                        onHoveredChanged: {
                                            if (hovered) root.hoveredId = topTile.m.videoId || "";
                                            else if (root.hoveredId === topTile.m.videoId) root.hoveredId = "";
                                        }
                                    }

                                    MusicToolTip {
                                        visible: topHover.hovered && Boolean(topTile.m.title)
                                        text: topTile.m.title || ""
                                    }
                                }
                            }
                        }
                    }
                }

                // Connecting bezier threads between top and bottom positions
                Item {
                    x: 0
                    y: canvas.threadsY
                    width: canvas.width
                    height: canvas.threadsH

                    Repeater {
                        model: root.trackCount
                        delegate: Shape {
                            id: linkShape
                            required property int index
                            readonly property var m: root.metaList[index] || ({})
                            readonly property string vid: m.videoId || ""
                            readonly property int newIdx: root.posById[vid] !== undefined ? root.posById[vid] : index
                            readonly property real x0: index * root.slotW + 42
                            readonly property real targetX1: newIdx * root.slotW + 42
                            property real x1: targetX1
                            readonly property bool isAnchor: index === 0 || (root.anchorId.length > 0 && vid === root.anchorId)
                            readonly property bool isHovered: root.hoveredId.length > 0 && root.hoveredId === vid
                            readonly property bool dimmed: root.hoveredId.length > 0 && root.hoveredId !== vid
                            readonly property real pad: 14
                            readonly property real minX: Math.min(x0, x1) - pad
                            readonly property real maxX: Math.max(x0, x1) + pad
                            readonly property bool inView: maxX >= flick.contentX - 40 && minX <= flick.contentX + flick.width + 40

                            visible: inView
                            x: minX
                            width: Math.max(pad * 2, maxX - minX)
                            height: canvas.threadsH
                            preferredRendererType: Shape.CurveRenderer
                            opacity: dimmed ? 0.14 : 1.0
                            z: isHovered ? 3 : (isAnchor ? 2 : 1)

                            Behavior on x1 {
                                enabled: MusicStyle.animate
                                NumberAnimation {
                                    duration: 450
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [0.3, 1.3, 0.5, 1.0, 1.0, 1.0]
                                }
                            }
                            Behavior on opacity {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }

                            ShapePath {
                                id: threadPath
                                fillColor: "transparent"
                                strokeColor: root.threadColor(linkShape.index, linkShape.newIdx)
                                strokeWidth: linkShape.isHovered ? (linkShape.isAnchor ? 12 : 7) : (linkShape.isAnchor ? 10 : 5)
                                capStyle: ShapePath.RoundCap
                                readonly property real capPad: linkShape.isAnchor ? 6 : 4
                                startX: linkShape.x0 - linkShape.x
                                startY: capPad

                                PathCubic {
                                    x: linkShape.x1 - linkShape.x
                                    y: Math.max(threadPath.capPad, linkShape.height - threadPath.capPad)
                                    control1X: linkShape.x0 - linkShape.x
                                    control1Y: linkShape.height * 0.5
                                    control2X: linkShape.x1 - linkShape.x
                                    control2Y: linkShape.height * 0.5
                                }
                            }
                        }
                    }
                }

                // Bottom row: "How it ends up" (tiles glide horizontally to new positions)
                Item {
                    x: 0
                    y: canvas.botRowY
                    width: canvas.width
                    height: canvas.rowH

                    // Keyed by original track index so each cover glides to its new position.
                    Repeater {
                        model: root.trackCount
                        delegate: Item {
                            id: botTile
                            required property int index
                            readonly property var m: root.metaList[index] || ({})
                            readonly property string vid: m.videoId || ""
                            readonly property int newIdx: root.posById[vid] !== undefined ? root.posById[vid] : index
                            readonly property bool dimmed: root.hoveredId.length > 0 && root.hoveredId !== vid
                            readonly property real targetX: newIdx * root.slotW

                            x: targetX
                            y: 0
                            width: 84
                            height: canvas.rowH
                            readonly property bool inView: (x + width) >= flick.contentX - root.slotW && x <= flick.contentX + flick.width + root.slotW
                            opacity: dimmed ? 0.3 : 1.0

                            Behavior on x {
                                enabled: MusicStyle.animate
                                NumberAnimation {
                                    duration: 450
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [0.3, 1.3, 0.5, 1.0, 1.0, 1.0]
                                }
                            }
                            Behavior on opacity {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }

                            Loader {
                                anchors.fill: parent
                                active: botTile.inView
                                sourceComponent: Item {
                                    Column {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        spacing: 4

                                        MusicCover {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            size: root.tileW
                                            radius: 20
                                            url: botTile.m.coverUrl || ""
                                        }

                                        MusicText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: botTile.m.bpm > 0 ? String(Math.round(botTile.m.bpm)) : "—"
                                            font.pixelSize: 14
                                            font.weight: 700
                                            font.features: ({ "tnum": 1 })
                                            lineHeightMode: Text.FixedHeight
                                            lineHeight: 18
                                            color: MusicStyle.colOnSurface
                                        }

                                        MusicText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: botTile.m.camelot || ""
                                            font.pixelSize: 12
                                            font.weight: 600
                                            lineHeightMode: Text.FixedHeight
                                            lineHeight: 14
                                            color: MusicStyle.colSubtext
                                        }
                                    }

                                    HoverHandler {
                                        id: botHover
                                        onHoveredChanged: {
                                            if (hovered) root.hoveredId = botTile.vid;
                                            else if (root.hoveredId === botTile.vid) root.hoveredId = "";
                                        }
                                    }

                                    MusicToolTip {
                                        visible: botHover.hovered && Boolean(botTile.m.title)
                                        text: botTile.m.title || ""
                                    }
                                }
                            }
                        }
                    }

                    // Junction badges between adjacent covers in the new order
                    Repeater {
                        model: {
                            const n = Math.max(0, root.trackCount - 1);
                            const lo = Math.max(0, Math.floor(flick.contentX / root.slotW) - 1);
                            const hi = Math.min(n - 1, Math.ceil((flick.contentX + flick.width) / root.slotW) + 1);
                            const arr = [];
                            for (let i = lo; i <= hi; i++) arr.push(i);
                            return arr;
                        }
                        delegate: Rectangle {
                            id: badge
                            required property var modelData
                            readonly property var ids: root.badgeIds
                            readonly property string fromId: modelData < ids.length ? String(ids[modelData]) : ""
                            readonly property string toId: (modelData + 1) < ids.length ? String(ids[modelData + 1]) : ""
                            readonly property var ma: root.metaById[fromId] || ({})
                            readonly property var mb: root.metaById[toId] || ({})
                            readonly property bool pinned: Boolean(root.customPairs[fromId + "->" + toId])
                            readonly property int dist: MixLogic.camelotDistance(ma.camelot, mb.camelot)

                            x: (modelData + 1) * root.slotW - 12
                            y: 24
                            width: 24
                            height: 24
                            radius: 12
                            border.width: 3
                            border.color: MusicStyle.colLayer1
                            opacity: root.badgesShown ? 1 : 0
                            scale: root.badgesShown ? 1 : 0.6
                            Behavior on opacity {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: root.badgesShown ? MusicStyle.motionFast.duration : 80 }
                            }
                            Behavior on scale {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutBack }
                            }
                            color: pinned
                                ? MusicStyle.colPrimary
                                : (dist <= 1 ? MusicStyle.colSecondaryContainer
                                    : (dist === 2 ? MusicStyle.colTertiaryContainer : MusicStyle.colErrorContainer))

                            MusicIcon {
                                anchors.centerIn: parent
                                symbol: badge.pinned
                                    ? "push_pin"
                                    : (badge.dist <= 1 ? "check" : (badge.dist === 2 ? "swap_vert" : "close"))
                                size: 16
                                filled: MusicStyle.mixIconFilled
                                color: badge.pinned
                                    ? MusicStyle.colOnPrimary
                                    : (badge.dist <= 1 ? MusicStyle.colOnSecondaryContainer
                                        : (badge.dist === 2 ? MusicStyle.colOnTertiaryContainer : MusicStyle.colOnSurface))
                            }
                        }
                    }
                }

                // Bottom header + legend
                RowLayout {
                    x: 0
                    y: canvas.legendY
                    width: flick.width
                    height: 24

                    MusicText {
                        text: Translation.tr("How it ends up")
                        font.pixelSize: 16
                        font.weight: 700
                        color: MusicStyle.colOnSurface
                    }

                    Item { Layout.fillWidth: true }

                    Row {
                        visible: flick.width > 420
                        spacing: 14

                        Row {
                            spacing: 5
                            MusicIcon { anchors.verticalCenter: parent.verticalCenter; symbol: "check"; size: 16; filled: MusicStyle.mixIconFilled; color: MusicStyle.colSubtext }
                            MusicText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("harmonic"); font.pixelSize: 13; color: MusicStyle.colSubtext }
                        }
                        Row {
                            spacing: 5
                            MusicIcon { anchors.verticalCenter: parent.verticalCenter; symbol: "swap_vert"; size: 16; filled: MusicStyle.mixIconFilled; color: MusicStyle.colSubtext }
                            MusicText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("energy shift"); font.pixelSize: 13; color: MusicStyle.colSubtext }
                        }
                        Row {
                            spacing: 5
                            MusicIcon { anchors.verticalCenter: parent.verticalCenter; symbol: "close"; size: 16; filled: MusicStyle.mixIconFilled; color: MusicStyle.colSubtext }
                            MusicText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("clash"); font.pixelSize: 13; color: MusicStyle.colSubtext }
                        }
                    }
                }

                // BPM line chart (dotted before, solid after)
                Shape {
                    visible: canvas.showChart
                    x: 0
                    y: canvas.chartY
                    width: canvas.width
                    height: canvas.chartH
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: MusicStyle.colSubtext
                        strokeWidth: 3
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [0.4, 2.8]
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathPolyline { path: root.beforeLinePoints(canvas.chartH) }
                    }

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: MusicStyle.colPrimary
                        strokeWidth: 6
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathPolyline { path: root.afterLinePoints(canvas.chartH) }
                    }
                }
            }
        }
    }
}
