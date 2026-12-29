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
    property bool mixMode: false       // when true, show prototype mix row layout (BPM chip, key, drag handle)
    property string mixBpm: ""
    property string mixCamelot: ""
    property bool showDragHandle: false
    property string leadText: ""          // service rank; empty lead when numbered without it
    property bool useIndexNumber: true
    property string trend: ""             // up | down | new | same, only when the service says
    property bool removable: false        // own playlist: its remove button, inside the card
    property bool removeEnabled: true
    signal removeRequested()
    signal activated()
    signal bpmClicked(var trackItem, Item anchorItem)
    signal moveRequested(int fromIndex, int toIndex)
    signal reorderDragged(real dy)
    signal reorderDropped()
    property bool held: false             // being moved by its handle

    // Selection: Ctrl or the menu starts it, then plain clicks add and remove; Shift takes a range.
    property bool selectable: true
    readonly property bool picked: selectable && MusicSelection.active && MusicSelection.has(item)
    readonly property bool lit: current || picked       // both sit on the secondary container
    property int pressModifiers: 0
    readonly property var pickItem: Object.assign({}, item, menuExtra || {})
    function pick(range: bool): void {
        if (range) MusicSelection.extendTo(root.pickItem, root.ListView.view?.model, root.menuExtra);
        else MusicSelection.toggle(root.pickItem);
    }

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
    readonly property bool mixShowKey: root.mixMode && root.width >= 620
    readonly property bool mixShowBpm: root.mixMode && root.width >= 430
    readonly property bool mixShowLike: root.mixMode && root.canLike && root.width >= 520
    readonly property bool mixShowMore: root.mixMode && root.width >= 400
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

    implicitHeight: root.mixMode ? 64 : MusicStyle.listRowHeight
    leftPadding: root.mixMode ? 14 : (root.numbered ? 0 : (MusicStyle.listRowHeight - MusicStyle.listRowCover) / 2)
    rightPadding: root.mixMode ? (root.mixShowMore ? 4 : 14) : MusicStyle.listRowPadRight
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
        const mods = root.pressModifiers;
        root.pressModifiers = 0;
        if (root.selectable && (MusicSelection.active || (mods & (Qt.ControlModifier | Qt.ShiftModifier))))
            return root.pick(!!(mods & Qt.ShiftModifier));
        if (root.remoteOffline) MusicStore.toast(Translation.tr("Unavailable while offline"), "cloud_off", "info", "", null);
        else if (unavailable) MusicStore.toast(Translation.tr("This song is not available"), "block", "info", "", null);
        else if (current) MusicPlayer.togglePlay();
        else root.activated();
    }
    Keys.onMenuPressed: MusicStore.openMenu(menuContext, Object.assign({}, item, menuExtra || {}), more, 0, 0, itemIndex)

    TapHandler {
        enabled: !MusicMix.editorOpen && !MusicMix.playback.djDeckOpen && !MusicMix.reorderPreviewOpen
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            const p = root.mapToItem(null, point.position.x, point.position.y);
            MusicStore.openMenu(root.menuContext, Object.assign({}, root.item, root.menuExtra || {}), null, p.x, p.y, root.itemIndex);
        }
    }
    PointHandler {
        enabled: !MusicMix.editorOpen && !MusicMix.playback.djDeckOpen && !MusicMix.reorderPreviewOpen
        acceptedButtons: Qt.LeftButton
        onActiveChanged: if (active) root.pressModifiers = point.modifiers
    }
    // Sideways starts a drag; up and down keeps scrolling the list.
    DragHandler {
        enabled: root.selectable && !root.unavailable && !!root.item?.videoId
            && !MusicMix.editorOpen && !MusicMix.playback.djDeckOpen && !MusicMix.reorderPreviewOpen
        target: null
        yAxis.enabled: false
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onActiveChanged: active ? MusicSelection.startDrag(root.pickItem, centroid.scenePosition) : MusicSelection.endDrag(true)
        onCentroidChanged: if (active) MusicSelection.moveDrag(centroid.scenePosition)
        onCanceled: MusicSelection.endDrag(false)
    }
    Accessible.selectable: root.selectable
    Accessible.selected: root.picked
    HoverHandler {
        id: rowHover
        cursorShape: root.unavailable ? Qt.ArrowCursor : Qt.PointingHandCursor
    }

    background: Rectangle {
        readonly property real topRad: root.mixMode
            ? (root.itemIndex === 0 ? MusicStyle.radiusLarge : MusicStyle.mixInnerRadius)
            : (root.picked ? MusicStyle.listRowRadiusPicked : MusicStyle.listRowRadius)
        readonly property real botRad: root.mixMode
            ? (root.itemIndex === root.count - 1 ? MusicStyle.radiusLarge : MusicStyle.mixInnerRadius)
            : (root.picked ? MusicStyle.listRowRadiusPicked : MusicStyle.listRowRadius)
        topLeftRadius: topRad
        topRightRadius: topRad
        bottomLeftRadius: botRad
        bottomRightRadius: botRad
        Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
        Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
        Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
        Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
        color: root.held ? MusicStyle.sc(root.scheme, "colSurfaceHighest")
            : root.lit ? (root.down ? MusicStyle.sc(root.scheme, "colSecondaryContainerActive") : rowHover.hovered ? MusicStyle.sc(root.scheme, "colSecondaryContainerHover") : MusicStyle.sc(root.scheme, "colSecondaryContainer"))
            : root.down ? MusicStyle.sc(root.scheme, "colLayer2Active")
            : rowHover.hovered || root.visualFocus ? MusicStyle.sc(root.scheme, "colLayer2Hover") : MusicStyle.sc(root.scheme, "colLayer2")
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: Math.max(parent.topRad, parent.botRad)
        }
    }

    contentItem: RowLayout {
        spacing: root.mixMode ? 12 : MusicStyle.gap
        // Drag handle for reordering Mix set order
        Item {
            id: dragHandle
            visible: root.mixMode && root.showDragHandle
            Layout.preferredWidth: 20
            Layout.fillHeight: true
            property real startY: 0
            property bool dragging: false
            MusicIcon {
                anchors.centerIn: parent
                symbol: "drag_indicator"
                size: 20
                color: MusicStyle.sc(root.scheme, "colSubtext")
                opacity: dragHandle.dragging ? 1.0 : 0.72
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: dragHandle.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                preventStealing: true
                onPressed: mouse => {
                    dragHandle.startY = mapToItem(null, 0, mouse.y).y;
                    dragHandle.dragging = true;
                }
                // The row moves under the pointer: measure on the window.
                onPositionChanged: mouse => {
                    if (dragHandle.dragging) root.reorderDragged(mapToItem(null, 0, mouse.y).y - dragHandle.startY);
                }
                onReleased: mouse => {
                    if (!dragHandle.dragging) return;
                    dragHandle.dragging = false;
                    const dy = mapToItem(null, 0, mouse.y).y - dragHandle.startY;
                    root.reorderDropped();
                    const delta = Math.round(dy / MusicStyle.mixRowPitch);
                    if (delta !== 0) {
                        const targetIdx = Math.max(0, Math.min(root.count - 1, root.itemIndex + delta));
                        if (targetIdx !== root.itemIndex) root.moveRequested(root.itemIndex, targetIdx);
                    }
                }
                onCanceled: {
                    dragHandle.dragging = false;
                    root.reorderDropped();
                }
            }
        }
        MusicShapeIcon {
            visible: root.selectable && MusicSelection.active
            Layout.leftMargin: root.numbered ? MusicStyle.gap : 0
            size: MusicStyle.listPickMark
            iconSize: MusicStyle.iconSmall
            shape: root.picked ? "Cookie9Sided" : "Circle"
            symbol: root.picked ? "check" : ""
            backgroundColor: root.picked ? MusicStyle.sc(root.scheme, "colPrimary") : MusicStyle.sc(root.scheme, "colSurfaceHighest")
            iconColor: MusicStyle.sc(root.scheme, "colOnPrimary")
        }
        // Lead: the number, which gives way to play on hover and to the equalizer when playing.
        Item {
            visible: root.numbered
            Layout.preferredWidth: root.mixMode ? 28 : MusicStyle.listLeadWidth
            Layout.fillHeight: true
            readonly property bool iconShown: root.current || root.engaged
            MusicText {
                anchors.centerIn: parent
                opacity: parent.iconShown ? 0 : 1
                text: root.leadText || (root.useIndexNumber ? root.itemIndex + 1 : "")
                axes: root.mixMode ? MusicStyle.axesMixText : MusicStyle.axesNumber
                color: root.mixMode ? MusicStyle.sc(root.scheme, "colSubtext") : MusicStyle.sc(root.scheme, "colPrimary")
                font.pixelSize: root.mixMode ? 15 : MusicStyle.listNumberSize
                font.weight: root.mixMode ? 600 : Font.Bold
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
                filled: root.mixMode ? (root.current && !MusicPlayer.isPlaying || root.engaged) : true
                size: root.mixMode ? 22 : MusicStyle.iconMedium
                color: root.mixMode && root.current ? MusicStyle.sc(root.scheme, "colPrimary")
                    : (root.lit ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : root.unavailable ? MusicStyle.sc(root.scheme, "colSubtext") : MusicStyle.sc(root.scheme, "colPrimary"))
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
            }
        }
        MusicCover {
            id: cover
            visible: root.showCover
            size: root.mixMode ? 44 : MusicStyle.listRowCover
            radius: root.mixMode ? MusicStyle.radiusSmall : MusicStyle.radiusSmall
            url: root.item?.thumbnail || root.item?.coverUrl || ""
            shape: (!root.mixMode && root.current) ? "Cookie12Sided" : ""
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
            Layout.leftMargin: root.mixMode || (root.numbered && !root.showCover) ? 0 : MusicStyle.gapTiny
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
                    axes: (!root.mixMode && root.current) ? MusicStyle.axesRowCurrent : MusicStyle.axesRowTitle
                    color: root.mixMode ? MusicStyle.sc(root.scheme, "colOnSurface")
                        : (root.lit ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer")
                        : root.unavailable ? MusicStyle.sc(root.scheme, "colSubtext")
                        : MusicStyle.sc(root.scheme, "colOnSurface"))
                    font.pixelSize: root.mixMode ? 15 : MusicStyle.listTitleSize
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
                    color: root.lit && !root.mixMode ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colSubtext")
                    hoverColor: MusicStyle.sc(root.scheme, "colPrimary")
                    pixelSize: MusicStyle.textSmallSize
                    weight: root.mixMode ? 450 : MusicStyle.listSubtitleWeight
                }
            }
        }
        Item {
            visible: (root.showAlbum || root.metaText.length > 0) && root.wideRow && !root.mixMode
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.horizontalStretchFactor: 10
            implicitHeight: albumText.implicitHeight
            MusicText {
                id: albumText
                readonly property bool albumClickable: root.metaText.length === 0 && root.albumName.length > 0
                readonly property bool albumActive: albumClickable && (albumMouse.containsMouse || albumMouse.pressed || activeFocus)
                width: Math.min(parent.width, implicitWidth)
                anchors.verticalCenter: parent.verticalCenter
                text: root.metaText.length > 0 ? root.metaText : root.albumName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: albumActive ? MusicStyle.sc(root.scheme, "colPrimary") : root.lit ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colSubtext")
                opacity: albumClickable && albumMouse.pressed ? 0.78 : 1.0
                font.pixelSize: root.metaText.length > 0 ? MusicStyle.textSmallSize : MusicStyle.textBodySize
                font.weight: MusicStyle.listSubtitleWeight
                activeFocusOnTab: albumClickable
                Accessible.role: albumClickable ? Accessible.Link : Accessible.StaticText
                Accessible.name: text
                Keys.onReturnPressed: event => {
                    if (!albumText.albumClickable) return;
                    event.accepted = true;
                    MusicNav.openAlbum(root.albumName, root.albumInfo.id);
                }
                Keys.onSpacePressed: event => {
                    if (!albumText.albumClickable) return;
                    event.accepted = true;
                    MusicNav.openAlbum(root.albumName, root.albumInfo.id);
                }

                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }

                MusicLinkUnderline {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    active: albumText.albumActive
                    color: MusicStyle.sc(root.scheme, "colPrimary")
                    activeOpacity: albumMouse.pressed ? 0.78 : 1.0
                }
                MusicFocusRing {
                    active: albumText.albumClickable && albumText.activeFocus && MusicStore.keyboardNav
                    radiusValue: MusicStyle.radiusTiny
                }
                MouseArea {
                    id: albumMouse
                    anchors.fill: parent
                    enabled: albumText.albumClickable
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
        // BPM chip + Camelot key text in Mix mode (matches MixPlaylist prototype)
        RowLayout {
            visible: root.mixMode && !root.unavailable
            spacing: 12

            AbstractButton {
                id: bpmChip
                visible: root.mixShowBpm
                implicitWidth: root.mixBpm.length > 0 ? Math.max(88, bpmLbl.implicitWidth + 24) : 52
                implicitHeight: 36
                padding: 0
                hoverEnabled: true
                Accessible.name: root.mixBpm.length > 0
                    ? Translation.tr("Fix BPM of %1").arg(String(root.item?.title || ""))
                    : Translation.tr("Analyzing BPM")
                onClicked: {
                    if (root.mixBpm.length > 0) root.bpmClicked(root.item, bpmChip);
                }
                HoverHandler { cursorShape: root.mixBpm.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor }
                background: Rectangle {
                    radius: MusicStyle.radiusSmall
                    color: {
                        const base = root.lit ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colPrimary");
                        const a = bpmChip.down ? 0.22 : (bpmChip.hovered ? 0.18 : 0.12);
                        return Qt.rgba(base.r, base.g, base.b, root.mixBpm.length > 0 ? a : 0.08);
                    }
                    Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }
                }
                contentItem: MusicText {
                    id: bpmLbl
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: root.mixBpm.length > 0 ? root.mixBpm : "…"
                    color: root.mixBpm.length > 0
                        ? (root.lit ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colOnSurface"))
                        : MusicStyle.sc(root.scheme, "colSubtext")
                    font.pixelSize: 14
                    font.weight: 700
                    font.features: MusicStyle.tabular
                }
            }

            MusicText {
                visible: root.mixShowKey
                Layout.preferredWidth: 44
                horizontalAlignment: Text.AlignHCenter
                text: root.mixCamelot
                color: root.lit ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colOnSurface")
                font.pixelSize: 15
                font.weight: 700
                font.features: MusicStyle.tabular
            }
        }
        MusicIcon {
            visible: root.trend.length > 0
            Layout.preferredWidth: MusicStyle.chartTrendWidth
            symbol: root.trend === "up" ? "arrow_upward" : root.trend === "down" ? "arrow_downward" : root.trend === "new" ? "fiber_new" : "remove"
            size: MusicStyle.iconSmall
            color: root.trend === "up" ? MusicStyle.sc(root.scheme, "colPrimary") : root.trend === "down" ? MusicStyle.colError : root.trend === "new" ? MusicStyle.sc(root.scheme, "colTertiary") : MusicStyle.sc(root.scheme, "colSubtext")
        }
        // Outlined heart in Mix mode (no dashed circle); existing MusicLikeButton elsewhere.
        AbstractButton {
            id: mixLikeBtn
            visible: root.mixMode && root.mixShowLike
            implicitWidth: 40
            implicitHeight: 40
            padding: 0
            hoverEnabled: true
            Accessible.name: root.liked ? Translation.tr("Unlike") : Translation.tr("Like")
            onClicked: MusicStore.toggleLike(root.item)
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: height / 2
                color: mixLikeBtn.down ? MusicStyle.sc(root.scheme, "colLayer2Active")
                    : mixLikeBtn.hovered ? MusicStyle.sc(root.scheme, "colLayer2Hover") : "transparent"
                Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }
            }
            contentItem: MusicIcon {
                anchors.centerIn: parent
                symbol: "favorite"
                filled: root.liked
                size: 20
                color: root.liked ? MusicStyle.sc(root.scheme, "colPrimary") : MusicStyle.sc(root.scheme, "colSubtext")
            }
        }
        MusicLikeButton {
            visible: !root.mixMode && (root.canLike && root.liked && root.reveal < 0.5)
            item: root.item
        }
        MusicText {
            visible: root.durationMs > 0
            Layout.preferredWidth: root.mixMode ? 40 : MusicStyle.trackDurationWidth
            Layout.rightMargin: (root.mixMode || root.reveal > 0) ? 0 : MusicStyle.gapSmall
            text: MusicStyle.formatTime(root.durationMs)
            horizontalAlignment: Text.AlignRight
            color: root.mixMode ? MusicStyle.sc(root.scheme, "colSubtext")
                : root.lit ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colOnSurfaceVariant")
            font.pixelSize: root.mixMode ? 14 : MusicStyle.textBodySize
            font.weight: root.mixMode ? 450 : MusicStyle.textLabelWeight
            font.features: MusicStyle.tabular
        }
        MusicIconButton {
            visible: root.mixShowMore
            symbol: "more_vert"
            label: Translation.tr("More options")
            size: MusicStyle.iconButtonSmall
            iconPx: 22
            onClicked: MusicStore.openMenu(root.menuContext, Object.assign({}, root.item, root.menuExtra || {}), this, 0, 0, root.itemIndex)
        }
        Item {
            Layout.preferredWidth: actions.implicitWidth * root.reveal
            Layout.fillHeight: true
            clip: true
            visible: !root.mixMode && root.reveal > 0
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
        MusicIconButton {
            objectName: "trackRowRemove"
            visible: root.removable
            symbol: "remove_circle_outline"
            label: Translation.tr("Remove from playlist")
            size: MusicStyle.iconButtonSmall
            iconPx: root.mixMode ? 22 : MusicStyle.iconNormal
            isEnabled: root.removeEnabled
            onClicked: root.removeRequested()
        }
    }
}
