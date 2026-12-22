pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// One queue row. Grouped "smart radius" (SidebarNavButton): the playing row is a pill and
// the rows facing it (or a pressed row) round their facing corners, so the selection presses
// a notch into the group. The cover is the drag handle: a MouseArea that keeps the grab
// from the ListView reports the pointer in viewport coordinates to the queue.
AbstractButton {
    id: root
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null
    property var item: ({})
    property int itemIndex: 0
    property int count: 1
    property bool current: false
    property bool played: false
    property bool recommendation: false
    property bool first: itemIndex === 0
    property bool last: itemIndex === count - 1
    property bool prevActive: false       // row above is playing or pressed
    property bool nextActive: false       // row below is playing or pressed
    property bool lifted: false           // being dragged
    property Item dragViewport: null
    signal dragStarted(real viewportY)
    signal dragMoved(real viewportY)
    signal dragEnded()

    readonly property bool active: root.current || root.down || root.lifted
    readonly property real rFull: height / 2
    readonly property real rOuter: MusicStyle.trackGroupRadius
    readonly property real rInner: MusicStyle.trackInnerRadius
    readonly property bool topPill: root.active || root.prevActive
    readonly property bool bottomPill: root.active || root.nextActive
    readonly property real durationMs: Number(item?.durationMs || Number(item?.duration || 0) * 1000) || 0
    readonly property bool unavailable: item?.available === false
    readonly property bool engaged: rowHover.hovered || root.visualFocus

    implicitHeight: MusicStyle.trackRowHeight
    leftPadding: (MusicStyle.trackRowHeight - MusicStyle.trackCover) / 2
    rightPadding: MusicStyle.trackRowPadRight
    hoverEnabled: true
    Accessible.role: Accessible.ListItem
    Accessible.selected: root.current
    Accessible.name: {
        const parts = [];
        if (root.item?.title) parts.push(root.item.title);
        const artist = MusicStore.subtitle(root.item) || "";
        if (artist) parts.push(artist);
        if (root.unavailable) parts.push(Translation.tr("Unavailable"));
        else if (root.current) parts.push(MusicPlayer.isPlaying ? Translation.tr("Now playing") : MusicPlayer.isLoading ? Translation.tr("Loading") : Translation.tr("Paused"));
        else if (root.played) parts.push(Translation.tr("Played"));
        else if (root.recommendation) parts.push(Translation.tr("Suggestion"));
        return parts.join(", ");
    }
    onClicked: {
        if (unavailable) MusicStore.toast(Translation.tr("This song is not available"), "block", "info", "", null);
        else if (current) MusicPlayer.togglePlay();
        else MusicPlayer.selectTrack(root.itemIndex);
    }
    Keys.onMenuPressed: MusicStore.openMenu("queue", root.item, more, 0, 0, itemIndex)

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            const p = root.mapToItem(null, point.position.x, point.position.y);
            MusicStore.openMenu("queue", root.item, null, p.x, p.y, root.itemIndex);
        }
    }
    HoverHandler {
        id: rowHover
        cursorShape: Qt.PointingHandCursor
    }

    background: Rectangle {
        topLeftRadius: root.topPill ? root.rFull : root.first ? root.rOuter : root.rInner
        topRightRadius: topLeftRadius
        bottomLeftRadius: root.bottomPill ? root.rFull : root.last ? root.rOuter : root.rInner
        bottomRightRadius: bottomLeftRadius
        color: root.current ? (root.down ? MusicStyle.sc(root.scheme, "colPrimaryActive") : rowHover.hovered ? MusicStyle.sc(root.scheme, "colPrimaryHover") : MusicStyle.sc(root.scheme, "colPrimary"))
            : root.lifted ? MusicStyle.sc(root.scheme, "colSurfaceHighest")
            : root.down ? MusicStyle.sc(root.scheme, "colLayer2Active")
            : rowHover.hovered || root.visualFocus ? MusicStyle.sc(root.scheme, "colLayer2Hover") : MusicStyle.sc(root.scheme, "colLayer2")
        Behavior on topLeftRadius {
            enabled: MusicStyle.animate
            NumberAnimation {
                duration: MusicStyle.motionFast.duration
                easing.type: MusicStyle.motionFast.type
                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
            }
        }
        Behavior on bottomLeftRadius {
            enabled: MusicStyle.animate
            NumberAnimation {
                duration: MusicStyle.motionFast.duration
                easing.type: MusicStyle.motionFast.type
                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
            }
        }
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: parent.topLeftRadius
        }
    }

    contentItem: RowLayout {
        spacing: MusicStyle.gap
        MusicCover {
            id: cover
            size: MusicStyle.trackCover
            radius: root.current ? MusicStyle.trackCover / 2 : MusicStyle.radiusSmall
            url: root.item?.thumbnail || root.item?.coverUrl || ""
            shape: root.current ? "Cookie12Sided" : ""
            Behavior on radius {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration }
            }
            Rectangle {
                anchors.fill: parent
                radius: cover.radius
                opacity: handle.containsMouse || handle.pressed || root.lifted || root.visualFocus ? 1 : 0
                color: MusicStyle.colCoverScrim
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "drag_indicator"
                    size: MusicStyle.trackHandle
                    color: MusicStyle.colOnCoverScrim
                }
            }
            MouseArea {
                id: handle
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                function viewportY(mouse) {
                    return root.dragViewport ? handle.mapToItem(root.dragViewport, mouse.x, mouse.y).y : 0;
                }
                onPressed: mouse => root.dragStarted(viewportY(mouse))
                onPositionChanged: mouse => { if (pressed) root.dragMoved(viewportY(mouse)); }
                onReleased: root.dragEnded()
                onCanceled: root.dragEnded()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            MusicText {
                Layout.fillWidth: true
                text: root.item?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                axes: root.current ? MusicStyle.axesRowCurrent : MusicStyle.axesRowTitle
                color: root.current ? MusicStyle.sc(root.scheme, "colOnPrimary")
                    : root.unavailable ? MusicStyle.sc(root.scheme, "colSubtext")
                    : MusicStyle.sc(root.scheme, "colOnSurface")
                font.pixelSize: root.current ? MusicStyle.textTitleRowSize : MusicStyle.textLabelSize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textLabelLineHeight + (root.current ? 2 : 0)
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapTiny
                MusicBadge {
                    visible: root.item?.explicit === true
                    variant: "explicit"
                    text: "E"
                }
                MusicArtistLinks {
                    Layout.fillWidth: true
                    artists: MusicNav.artistsOf(root.item)
                    fallbackText: MusicStore.subtitle(root.item) || Translation.tr("Unknown artist")
                    color: root.current ? MusicStyle.sc(root.scheme, "colOnPrimary") : MusicStyle.sc(root.scheme, "colSubtext")
                    hoverColor: root.current ? MusicStyle.sc(root.scheme, "colOnPrimary") : MusicStyle.sc(root.scheme, "colPrimary")
                    pixelSize: MusicStyle.textSmallSize
                    weight: MusicStyle.textSmallWeight
                }
            }
        }
        MusicIcon {
            visible: root.unavailable
            symbol: "block"
            size: MusicStyle.iconSmall
            color: root.current ? MusicStyle.sc(root.scheme, "colOnPrimary") : MusicStyle.sc(root.scheme, "colSubtext")
        }
        MusicIcon {
            visible: !root.current && !root.unavailable && root.recommendation
            symbol: "auto_awesome"
            size: MusicStyle.iconSmall
            color: MusicStyle.sc(root.scheme, "colPrimary")
        }
        MusicIcon {
            visible: root.current && !root.unavailable
            symbol: MusicPlayer.isPlaying ? "graphic_eq" : MusicPlayer.isLoading ? "hourglass_top" : "play_arrow"
            size: MusicStyle.iconNormal
            color: MusicStyle.sc(root.scheme, "colOnPrimary")
        }
        MusicText {
            visible: root.durationMs > 0
            Layout.preferredWidth: MusicStyle.trackDurationWidth
            text: MusicStyle.formatTime(root.durationMs)
            horizontalAlignment: Text.AlignRight
            color: root.current ? MusicStyle.sc(root.scheme, "colOnPrimary") : MusicStyle.sc(root.scheme, "colSubtext")
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: MusicStyle.textLabelWeight
            font.features: MusicStyle.tabular
            Behavior on color {
                enabled: MusicStyle.animate
                ColorAnimation { duration: MusicStyle.motionFast.duration }
            }
        }
        MusicIconButton {
            id: more
            symbol: "more_vert"
            label: Translation.tr("More options")
            // Under a scheme the filled circle would keep the app colour: ink on the row instead.
            kind: root.current && !root.scheme ? "filled" : "text-neutral"
            customIconColor: root.current && root.scheme ? MusicStyle.sc(root.scheme, "colOnPrimary") : "transparent"
            size: MusicStyle.iconButtonSmall
            iconPx: MusicStyle.iconNormal
            onClicked: MusicStore.openMenu("queue", root.item, more, 0, 0, root.itemIndex)
        }
    }
}
