pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// The "queue pattern" row (§7.5): fixed 64 height, group radii 23/6, no Loader per row.
AbstractButton {
    id: root
    property var item: ({})
    property int itemIndex: 0
    property int count: 1
    property bool numbered: false
    property bool showCover: !numbered
    property bool showAlbum: false
    property bool showLike: MusicStore.caps.like
    property bool current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    property string menuContext: "track"
    property var menuExtra: null          // merged into the menu spec (playlistId, setVideoId…)
    property string badge: ""
    property string leadText: ""          // service rank; empty lead when numbered without it
    property bool useIndexNumber: true
    property string trend: ""             // up | down | new | same, only when the service says
    property bool showHandle: false
    signal activated()

    readonly property bool first: itemIndex === 0
    readonly property bool last: itemIndex === count - 1
    readonly property real outer: MusicStyle.trackGroupRadius
    readonly property real inner: MusicStyle.trackInnerRadius
    readonly property string albumName: typeof item?.album === "string" ? item.album : item?.album?.name ?? item?.albumName ?? ""
    readonly property real durationMs: Number(item?.durationMs || Number(item?.duration || 0) * 1000) || 0
    readonly property bool unavailable: item?.available === false

    implicitHeight: MusicStyle.trackRowHeight
    leftPadding: MusicStyle.trackRowPadLeft
    rightPadding: MusicStyle.trackRowPadRight
    hoverEnabled: true
    opacity: unavailable ? MusicStyle.disabledOpacity : 1
    Accessible.name: item?.title || ""
    onClicked: {
        if (unavailable) MusicStore.toast(Translation.tr("This song is not available"), "block", "info", "", null);
        else if (current) MusicPlayer.togglePlay();
        else root.activated();
    }
    Keys.onMenuPressed: MusicStore.openMenu(menuContext, Object.assign({}, item, menuExtra || {}), more, 0, 0, itemIndex)

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            const p = root.mapToItem(null, point.position.x, point.position.y);
            MusicStore.openMenu(root.menuContext, Object.assign({}, root.item, root.menuExtra || {}), null, p.x, p.y, root.itemIndex);
        }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        topLeftRadius: root.first ? root.outer : root.inner
        topRightRadius: root.first ? root.outer : root.inner
        bottomLeftRadius: root.last ? root.outer : root.inner
        bottomRightRadius: root.last ? root.outer : root.inner
        color: root.current ? MusicStyle.colSecondaryContainer
            : root.down ? MusicStyle.colLayer2Active
            : root.hovered || root.visualFocus ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer2
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: parent.radius
        }
    }

    contentItem: RowLayout {
        spacing: MusicStyle.gap
        Item {
            visible: root.numbered
            Layout.preferredWidth: MusicStyle.trackLeadWidth
            Layout.fillHeight: true
            MusicText {
                anchors.fill: parent
                visible: !root.current && !root.hovered
                text: root.leadText || (root.useIndexNumber ? root.itemIndex + 1 : "")
                horizontalAlignment: Text.AlignRight
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
                font.features: MusicStyle.tabular
            }
            MusicIcon {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.current || root.hovered
                symbol: root.current ? "graphic_eq" : "play_arrow"
                size: MusicStyle.iconNormal
                color: MusicStyle.colPrimary
            }
        }
        MusicCover {
            visible: root.showCover
            size: MusicStyle.trackCover
            radius: MusicStyle.radiusSmall
            url: root.item?.thumbnail || root.item?.coverUrl || ""
            shape: root.current ? "Cookie12Sided" : ""
            // Reorderable rows: the drag handle shows over the cover on hover.
            Rectangle {
                anchors.fill: parent
                visible: root.showHandle && (root.hovered || root.visualFocus)
                radius: MusicStyle.radiusSmall
                color: MusicStyle.colCoverScrim
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "drag_indicator"
                    size: MusicStyle.trackHandle
                    color: MusicStyle.colOnCoverScrim
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0     // columns split by stretch only, so they line up
            Layout.horizontalStretchFactor: 14
            spacing: 0
            MusicText {
                Layout.fillWidth: true
                text: root.item?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.current ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textLabelLineHeight
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapTiny
                MusicBadge {
                    visible: root.item?.explicit === true
                    variant: "explicit"
                    text: "E"
                }
                MusicText {
                    Layout.fillWidth: true
                    text: MusicStore.subtitle(root.item) || Translation.tr("Unknown artist")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: MusicStyle.textSmallWeight
                }
            }
        }
        MusicText {
            visible: root.showAlbum && root.width >= MusicStyle.trackAlbumMinWidth
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.horizontalStretchFactor: 10
            text: root.albumName
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textBodySize
            font.weight: MusicStyle.textBodyWeight
        }
        MusicBadge {
            visible: root.unavailable
            text: Translation.tr("Unavailable")
        }
        MusicBadge {
            visible: root.badge.length > 0
            text: root.badge
        }
        MusicLikeButton {
            visible: root.showLike && MusicStore.caps.like && root.width >= MusicStyle.trackAlbumMinWidth && !!root.item?.videoId
            item: root.item
        }
        MusicIcon {
            visible: root.trend.length > 0
            Layout.preferredWidth: MusicStyle.chartTrendWidth
            symbol: root.trend === "up" ? "arrow_upward" : root.trend === "down" ? "arrow_downward" : root.trend === "new" ? "fiber_new" : "remove"
            size: MusicStyle.iconSmall
            color: root.trend === "up" ? MusicStyle.colPrimary : root.trend === "down" ? MusicStyle.colError : root.trend === "new" ? MusicStyle.colTertiary : MusicStyle.colSubtext
        }
        MusicText {
            visible: root.durationMs > 0
            Layout.preferredWidth: MusicStyle.trackDurationWidth
            text: MusicStyle.formatTime(root.durationMs)
            horizontalAlignment: Text.AlignRight
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: MusicStyle.textLabelWeight
            font.features: MusicStyle.tabular
        }
        MusicIconButton {
            id: more
            symbol: "more_vert"
            label: Translation.tr("More options")
            size: MusicStyle.iconButtonSmall
            iconPx: MusicStyle.iconNormal
            onClicked: MusicStore.openMenu(root.menuContext, Object.assign({}, root.item, root.menuExtra || {}), more, 0, 0, root.itemIndex)
        }
    }
}
