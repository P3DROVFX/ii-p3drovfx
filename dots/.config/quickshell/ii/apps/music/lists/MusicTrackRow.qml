pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// The expressive song row used by every list but the Now Playing queue: each row is its
// own surface; a condensed heavy number (or the cover) leads, the title is bold, the
// duration closes the row. Like and the menu slide in on hover (ToDo reveal pattern);
// a liked song keeps its heart. The playing row turns secondary and sets its title wider.
AbstractButton {
    id: root
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null
    property var item: ({})
    property int itemIndex: 0
    property int count: 1
    property bool numbered: false
    property bool showCover: !numbered
    property bool showAlbum: false
    property bool showLike: MusicStore.caps.like
    property bool current: !unavailable && !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    property string menuContext: "track"
    property var menuExtra: null          // merged into the menu spec (playlistId, setVideoId…)
    property string badge: ""
    property string titleBadge: ""     // optional inline pill beside the title (e.g. No tags / Unsupported format)
    property string metaText: ""       // optional neutral non-clickable text shown in the album column
    property string leadText: ""          // service rank; empty lead when numbered without it
    property bool useIndexNumber: true
    property string trend: ""             // up | down | new | same, only when the service says
    signal activated()

    readonly property var artistLinks: MusicNav.artistsOf(item)
    readonly property var albumInfo: MusicNav.albumOf(item)
    readonly property string albumName: albumInfo.name
    readonly property real durationMs: Number(item?.durationMs || Number(item?.duration || 0) * 1000) || 0
    readonly property bool isLocalCopy: Boolean(item?.localCopy)
    readonly property string trackSourceKind: MusicSources.sourceKindOf(item?.videoId || item?.id || "")
    readonly property bool serverOffline: root.trackSourceKind.startsWith("jf-")
        && Boolean(MusicSources.serverById(root.trackSourceKind)?.offline)
    readonly property bool remoteOffline: !root.isLocalCopy && root.serverOffline
    readonly property bool unavailable: item?.available === false || root.remoteOffline
    readonly property bool wideRow: root.width >= MusicStyle.trackAlbumMinWidth
    readonly property bool liked: MusicStore.likeState(item) === "yes"
    readonly property bool canLike: !root.unavailable && !root.serverOffline && root.showLike && MusicStore.caps.like && !!root.item?.videoId
    // Hover/focus reveal: one progress drives the action slot's width.
    readonly property bool engaged: rowHover.hovered || root.visualFocus || more.activeFocus || like.activeFocus
    property real reveal: engaged ? 1 : 0
    Behavior on reveal {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motionFast.duration
            easing.type: MusicStyle.motionFast.type
            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
        }
    }

    implicitHeight: MusicStyle.listRowHeight
    leftPadding: root.numbered ? 0 : (MusicStyle.listRowHeight - MusicStyle.listRowCover) / 2
    rightPadding: MusicStyle.listRowPadRight
    hoverEnabled: true
    Accessible.name: {
        const parts = [];
        if (root.item?.title) parts.push(root.item.title);
        const artist = MusicStore.subtitle(root.item) || "";
        if (artist) parts.push(artist);
        if (root.remoteOffline) parts.push(Translation.tr("Offline"));
        else if (root.unavailable) parts.push(Translation.tr("Unavailable"));
        else if (root.isLocalCopy) parts.push(Translation.tr("Local copy"));
        if (!root.unavailable && root.current) parts.push(MusicPlayer.isPlaying ? Translation.tr("Playing") : MusicPlayer.isLoading ? Translation.tr("Loading") : Translation.tr("Paused"));
        return parts.join(", ");
    }
    onClicked: {
        if (root.remoteOffline) MusicStore.toast(Translation.tr("Unavailable while offline"), "cloud_off", "info", "", null);
        else if (unavailable) MusicStore.toast(Translation.tr("This song is not available"), "block", "info", "", null);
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
    HoverHandler {
        id: rowHover
        cursorShape: root.unavailable ? Qt.ArrowCursor : Qt.PointingHandCursor
    }

    background: Rectangle {
        radius: MusicStyle.listRowRadius
        color: root.current ? (root.down ? MusicStyle.sc(root.scheme, "colSecondaryContainerActive") : rowHover.hovered ? MusicStyle.sc(root.scheme, "colSecondaryContainerHover") : MusicStyle.sc(root.scheme, "colSecondaryContainer"))
            : root.down ? MusicStyle.sc(root.scheme, "colLayer2Active")
            : rowHover.hovered || root.visualFocus ? MusicStyle.sc(root.scheme, "colLayer2Hover") : MusicStyle.sc(root.scheme, "colLayer2")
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
        // Lead: the number, which gives way to play on hover and to the equalizer when playing.
        Item {
            visible: root.numbered
            Layout.preferredWidth: MusicStyle.listLeadWidth
            Layout.fillHeight: true
            readonly property bool iconShown: root.current || root.engaged
            MusicText {
                anchors.centerIn: parent
                opacity: parent.iconShown ? 0 : 1
                text: root.leadText || (root.useIndexNumber ? root.itemIndex + 1 : "")
                axes: MusicStyle.axesNumber
                color: MusicStyle.sc(root.scheme, "colPrimary")
                font.pixelSize: MusicStyle.listNumberSize
                font.features: MusicStyle.tabular
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
            MusicIcon {
                anchors.centerIn: parent
                opacity: parent.iconShown ? 1 : 0
                symbol: root.remoteOffline ? "cloud_off" : root.unavailable ? "block" : root.current ? (MusicPlayer.isPlaying ? (root.engaged ? "pause" : "graphic_eq") : "play_arrow") : "play_arrow"
                size: MusicStyle.iconMedium
                color: root.current ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : root.unavailable ? MusicStyle.sc(root.scheme, "colSubtext") : MusicStyle.sc(root.scheme, "colPrimary")
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
        }
        MusicCover {
            id: cover
            visible: root.showCover
            size: MusicStyle.listRowCover
            radius: MusicStyle.radiusSmall
            url: root.item?.thumbnail || root.item?.coverUrl || ""
            shape: root.current ? "Cookie12Sided" : ""
            // Without a number the cover carries the play affordance.
            Rectangle {
                anchors.fill: parent
                visible: !root.numbered
                radius: cover.radius
                opacity: root.engaged && !root.current && !root.unavailable ? 1 : 0
                color: MusicStyle.colCoverScrim
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "play_arrow"
                        size: MusicStyle.iconMedium
                    color: MusicStyle.colOnCoverScrim
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0     // columns split by stretch only, so they line up
            Layout.horizontalStretchFactor: 14
            Layout.leftMargin: root.numbered && !root.showCover ? 0 : MusicStyle.gapTiny
            spacing: MusicStyle.listTitleGap
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall
                MusicText {
                    Layout.fillWidth: root.titleBadge.length === 0
                    Layout.minimumWidth: 0
                    text: root.item?.title || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    axes: root.current ? MusicStyle.axesRowCurrent : MusicStyle.axesRowTitle
                    color: root.current ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer")
                        : root.unavailable ? MusicStyle.sc(root.scheme, "colSubtext")
                        : MusicStyle.sc(root.scheme, "colOnSurface")
                    font.pixelSize: MusicStyle.listTitleSize
                }
                MusicBadge {
                    visible: root.titleBadge.length > 0
                    text: root.titleBadge
                }
                Item {
                    visible: root.titleBadge.length > 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapTiny + 2
                MusicBadge {
                    visible: root.item?.explicit === true
                    variant: "explicit"
                    text: "E"
                }
                MusicArtistLinks {
                    Layout.fillWidth: true
                    artists: root.artistLinks
                    fallbackText: MusicStore.subtitle(root.item) || Translation.tr("Unknown artist")
                    color: root.current ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colSubtext")
                    hoverColor: MusicStyle.sc(root.scheme, "colPrimary")
                    pixelSize: MusicStyle.textSmallSize
                    weight: MusicStyle.listSubtitleWeight
                }
            }
        }
        Item {
            visible: (root.showAlbum || root.metaText.length > 0) && root.wideRow
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.horizontalStretchFactor: 10
            implicitHeight: albumText.implicitHeight
            MusicText {
                id: albumText
                width: Math.min(parent.width, implicitWidth)
                anchors.verticalCenter: parent.verticalCenter
                text: root.metaText.length > 0 ? root.metaText : root.albumName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: (root.metaText.length === 0 && albumMouse.containsMouse) ? MusicStyle.sc(root.scheme, "colPrimary") : root.current ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colSubtext")
                font.pixelSize: root.metaText.length > 0 ? MusicStyle.textSmallSize : MusicStyle.textBodySize
                font.weight: MusicStyle.listSubtitleWeight
                font.underline: root.metaText.length === 0 && albumMouse.containsMouse
                MouseArea {
                    id: albumMouse
                    anchors.fill: parent
                    enabled: root.metaText.length === 0 && root.albumName.length > 0
                    acceptedButtons: Qt.LeftButton
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: MusicNav.openAlbum(root.albumName, root.albumInfo.id)
                }
            }
        }
        MusicBadge {
            visible: root.unavailable
            text: root.remoteOffline ? Translation.tr("Offline") : Translation.tr("Unavailable")
        }
        MusicBadge {
            visible: root.badge.length > 0 || (root.isLocalCopy && !root.unavailable)
            text: root.badge.length > 0 ? root.badge : Translation.tr("Local")
        }
        MusicIcon {
            visible: root.trend.length > 0
            Layout.preferredWidth: MusicStyle.chartTrendWidth
            symbol: root.trend === "up" ? "arrow_upward" : root.trend === "down" ? "arrow_downward" : root.trend === "new" ? "fiber_new" : "remove"
            size: MusicStyle.iconSmall
            color: root.trend === "up" ? MusicStyle.sc(root.scheme, "colPrimary") : root.trend === "down" ? MusicStyle.colError : root.trend === "new" ? MusicStyle.sc(root.scheme, "colTertiary") : MusicStyle.sc(root.scheme, "colSubtext")
        }
        // A liked song keeps its heart out of the reveal slot.
        MusicLikeButton {
            visible: root.canLike && root.liked && root.reveal < 0.5
            item: root.item
        }
        MusicText {
            visible: root.durationMs > 0
            Layout.preferredWidth: MusicStyle.trackDurationWidth
            Layout.rightMargin: root.reveal > 0 ? 0 : MusicStyle.gapSmall
            text: MusicStyle.formatTime(root.durationMs)
            horizontalAlignment: Text.AlignRight
            color: root.current ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colOnSurfaceVariant")
            font.pixelSize: MusicStyle.textBodySize
            font.weight: MusicStyle.textLabelWeight
            font.features: MusicStyle.tabular
        }
        Item {
            Layout.preferredWidth: actions.implicitWidth * root.reveal
            Layout.fillHeight: true
            clip: true
            visible: root.reveal > 0
            RowLayout {
                id: actions
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0
                MusicLikeButton {
                    id: like
                    visible: root.canLike && root.wideRow
                    item: root.item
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
    }
}
