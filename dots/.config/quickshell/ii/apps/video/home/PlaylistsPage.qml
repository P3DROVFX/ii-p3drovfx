pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video
import "HomeShapes.js" as Shapes

Item {
    id: root

    property var shell: null
    property string _renamingName: ""
    property bool _savingQueue: false
    property string _openedName: ""
    property var _openedEntries: []
    property var _metaCache: ({})
    property int _metaCacheRev: 0
    property bool _ready: false
    property real _viewShiftX: 0
    property real _viewOpacity: 1
    property bool _emptyShown: false

    Component.onCompleted: {
        VideoQueue.listPlaylists();
        Qt.callLater(function () {
            root._ready = true;
            root._emptyShown = true;
        });
    }

    function _animateSharedAxis(fromX: real): void {
        if (VideoStyle.reducedMotion) {
            plViewEnter.stop();
            root._viewShiftX = 0;
            root._viewOpacity = 1;
            return;
        }
        plViewEnter.stop();
        root._viewShiftX = fromX;
        root._viewOpacity = 0.0;
        plViewEnter.start();
    }

    ParallelAnimation {
        id: plViewEnter
        NumberAnimation {
            target: root
            property: "_viewShiftX"
            to: 0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        NumberAnimation {
            target: root
            property: "_viewOpacity"
            to: 1.0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
    }

    Connections {
        target: VideoQueue
        function onPlaylistsChanged() {
            const list = VideoQueue.playlists || [];
            for (let i = 0; i < list.length; i++)
                root._loadPlaylistMeta(list[i].name);
        }
    }

    function _loadPlaylistMeta(name: string): void {
        if (!name || typeof VideoQueue.readPlaylist !== "function")
            return;
        VideoQueue.readPlaylist(name, function (entries) {
            const arr = Array.isArray(entries) ? entries : [];
            let totalDur = 0;
            const thumbs = [];
            for (let i = 0; i < arr.length; i++) {
                const p = arr[i].path || "";
                const d = Number(arr[i].dur || 0);
                totalDur += d;
                if (thumbs.length < 3 && p) {
                    const t = VideoLibrary.thumb(p);
                    if (t)
                        thumbs.push(t);
                    else if (!VideoStore.isUrl(p))
                        VideoLibrary.requestThumb(p);
                }
            }
            const next = Object.assign({}, root._metaCache);
            next[name] = { count: arr.length, dur: totalDur, thumbs: thumbs, entries: arr };
            root._metaCache = next;
            root._metaCacheRev = root._metaCacheRev + 1;
        });
    }

    function _openPlaylistDetail(name: string): void {
        root._openedName = name;
        root._animateSharedAxis(VideoStyle.pageShift);
        const cached = root._metaCache[name];
        if (cached && cached.entries) {
            root._openedEntries = cached.entries;
        } else if (typeof VideoQueue.readPlaylist === "function") {
            VideoQueue.readPlaylist(name, function (entries) {
                root._openedEntries = Array.isArray(entries) ? entries : [];
            });
        }
    }

    function _closePlaylistDetail(): void {
        root._openedName = "";
        root._animateSharedAxis(-VideoStyle.pageShift);
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 16

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            VideoIconButton {
                visible: root._openedName.length > 0
                size: 36
                iconName: "arrow_back"
                kind: "tonal"
                tooltipText: Translation.tr("Back")
                onClicked: root._closePlaylistDetail()
            }

            StyledText {
                Layout.fillWidth: true
                text: root._openedName.length > 0 ? root._openedName : Translation.tr("Playlists")
                font.family: Appearance.font.family.title
                font.pixelSize: 22
                font.variableAxes: VideoStyle.axesTitle
                color: VideoStyle.colText
                elide: Text.ElideRight
            }

            HomePillButton {
                visible: root._openedName.length === 0
                implicitHeight: 38
                kind: "tonal"
                iconName: "upload_file"
                label: Translation.tr("Import M3U")
                onClicked: if (root.shell) root.shell.importPlaylist()
            }

            HomePillButton {
                visible: root._openedName.length === 0 && VideoQueue.items.length > 0
                implicitHeight: 38
                kind: "primary"
                iconName: "playlist_add"
                label: Translation.tr("New from queue")
                onClicked: {
                    root._savingQueue = true;
                    saveNameInput.text = "";
                    saveNameInput.forceActiveFocus();
                }
            }

            HomePillButton {
                visible: root._openedName.length > 0 && root._openedEntries.length > 0
                implicitHeight: 38
                kind: "primary"
                iconName: "play_arrow"
                iconFill: 1
                label: Translation.tr("Play all")
                onClicked: VideoQueue.loadPlaylist(root._openedName)
            }
        }

        // Inline bar to save current queue as a new playlist (grows smoothly in height)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root._savingQueue ? 52 : 0
            implicitHeight: Layout.preferredHeight
            visible: Layout.preferredHeight > 0 || root._savingQueue
            clip: true
            radius: VideoStyle.radiusLarge
            color: VideoStyle.colField

            Behavior on Layout.preferredHeight {
                enabled: root._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationDefault
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveDefault
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 10
                spacing: 10
                opacity: root._savingQueue ? 1.0 : 0.0

                Behavior on opacity {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }

                TextInput {
                    id: saveNameInput
                    Layout.fillWidth: true
                    color: VideoStyle.colText
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: VideoStyle.axesText
                    clip: true
                    onAccepted: {
                        const n = text.trim();
                        if (n) {
                            VideoQueue.savePlaylist(n, VideoQueue.items);
                            root._savingQueue = false;
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !saveNameInput.text
                        text: Translation.tr("Playlist name")
                        font.family: VideoStyle.family
                        font.pixelSize: 14
                        font.variableAxes: VideoStyle.axesText
                        color: VideoStyle.colSubtext
                    }
                }

                VideoIconButton {
                    size: 34
                    iconName: "close"
                    onClicked: root._savingQueue = false
                }
                VideoIconButton {
                    size: 34
                    kind: "filled"
                    iconName: "check"
                    enabled: saveNameInput.text.trim().length > 0
                    onClicked: {
                        const n = saveNameInput.text.trim();
                        if (n) {
                            VideoQueue.savePlaylist(n, VideoQueue.items);
                            root._savingQueue = false;
                        }
                    }
                }
            }
        }

        // Detail list of an opened playlist
        ListView {
            id: detailList
            visible: root._openedName.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 4
            model: root._openedEntries
            opacity: root._viewOpacity
            transform: Translate { x: root._viewShiftX }

            delegate: Rectangle {
                id: pRow
                required property int index
                required property var modelData
                readonly property string fullTipText: Shapes.fileBaseName(String(modelData.path || "")) || String(modelData.title || "")
                width: ListView.view.width
                height: 48
                radius: VideoStyle.radiusNormal
                color: pRowHover.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2

                Behavior on color {
                    enabled: !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12
                    transform: Translate {
                        x: pRowHover.hovered ? 4 : 0
                        Behavior on x {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveFast
                            }
                        }
                    }

                    StyledText {
                        Layout.preferredWidth: 24
                        text: String(index + 1)
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesDigits
                        color: VideoStyle.colSubtext
                    }
                    StyledText {
                        id: pRowTitle
                        Layout.fillWidth: true
                        text: modelData.title || modelData.path
                        font.family: VideoStyle.family
                        font.pixelSize: 14
                        font.variableAxes: VideoStyle.axesText
                        color: VideoStyle.colText
                        wrapMode: Text.Wrap
                        maximumLineCount: 1
                        elide: Text.ElideRight
                    }
                    StyledText {
                        text: Shapes.formatDuration(modelData.dur || 0)
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesDigits
                        color: VideoStyle.colSubtext
                    }
                }
                Loader {
                    active: pRowHover.hovered && !detailList.moving && !detailList.dragging && pRow.fullTipText.length > 0
                    sourceComponent: VideoToolTip {
                        target: pRowTitle
                        active: true
                        text: pRow.fullTipText
                        side: "below"
                        delay: 500
                        maxTextWidth: 420
                    }
                }
                HoverHandler { id: pRowHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: VideoStore.open(root._openedEntries.slice(index), { play: true })
                }
            }
        }

        // Empty state
        Flickable {
            id: emptyState
            visible: root._openedName.length === 0 && (VideoQueue.playlists || []).length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: Math.max(height, emptyCol.implicitHeight + 16)
            boundsBehavior: Flickable.StopAtBounds

            readonly property bool showShape: emptyState.height >= 200
            readonly property bool showDesc: emptyState.height >= 96

            ColumnLayout {
                id: emptyCol
                width: Math.max(0, emptyState.width - 16)
                x: 8
                y: Math.max(0, Math.floor((emptyState.height - implicitHeight) / 2))
                spacing: emptyState.showShape ? 10 : 6

                MaterialShape {
                    visible: emptyState.showShape
                    Layout.alignment: Qt.AlignHCenter
                    implicitSize: 88
                    shape: MaterialShape.Shape.Cookie6Sided
                    color: VideoStyle.colSecondaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "playlist_play"
                        iconSize: 38
                        color: VideoStyle.colOnSecondaryContainer
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: Translation.tr("No playlists yet")
                    font.family: Appearance.font.family.title
                    font.pixelSize: emptyState.showShape ? 20 : 17
                    font.variableAxes: VideoStyle.axesTitle
                    color: VideoStyle.colText
                }
                StyledText {
                    visible: emptyState.showDesc
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Import an M3U playlist or save your current queue.")
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colSubtext
                }
            }
        }

        // Tall playlist tiles grid
        GridView {
            id: plGrid
            visible: root._openedName.length === 0 && (VideoQueue.playlists || []).length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            opacity: root._viewOpacity
            transform: Translate { x: root._viewShiftX }
            readonly property int cols: Math.max(1, Math.floor((width + 12) / (230 + 12)))
            readonly property real cardW: Math.floor((width - (cols - 1) * 12) / cols)
            cellWidth: cardW + 12
            cellHeight: Math.round(cardW * 1.18) + 12
            model: VideoQueue.playlists

            delegate: Rectangle {
                id: plCard
                required property var modelData
                readonly property string plName: String(modelData.name || "")
                readonly property var meta: {
                    const _ = root._metaCacheRev;
                    return root._metaCache[plName] || null;
                }
                readonly property int plCount: meta ? meta.count : Number(modelData.count || 0)
                readonly property real plDur: meta ? meta.dur : 0
                readonly property var plThumbs: meta ? meta.thumbs : []
                readonly property bool isRenaming: root._renamingName === plName

                width: plGrid.cardW
                height: plGrid.cellHeight - 12
                radius: plHover.hovered ? VideoStyle.radiusLarge : VideoStyle.radiusVeryLarge
                color: plHover.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                scale: plTap.pressed ? 0.98 : 1.0

                Behavior on color {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on radius {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
                Behavior on scale {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationSmall
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveSmall
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // Mosaic of up to 3 thumbs
                    ClippingRectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: VideoStyle.radiusLarge
                        color: VideoStyle.colField

                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: plCard.plThumbs.length === 0
                            text: "playlist_play"
                            iconSize: 38
                            color: VideoStyle.colSubtext
                        }

                        RowLayout {
                            anchors.fill: parent
                            visible: plCard.plThumbs.length > 0
                            spacing: 2

                            Image {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                source: plCard.plThumbs.length > 0 ? ("file://" + plCard.plThumbs[0]) : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                sourceSize: Qt.size(Math.max(1, Math.round(width)), Math.max(1, Math.round(height)))
                            }

                            ColumnLayout {
                                visible: plCard.plThumbs.length > 1
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 2

                                Image {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    source: plCard.plThumbs.length > 1 ? ("file://" + plCard.plThumbs[1]) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    sourceSize: Qt.size(Math.max(1, Math.round(width)), Math.max(1, Math.round(height)))
                                }

                                Image {
                                    visible: plCard.plThumbs.length > 2
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    source: plCard.plThumbs.length > 2 ? ("file://" + plCard.plThumbs[2]) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    sourceSize: Qt.size(Math.max(1, Math.round(width)), Math.max(1, Math.round(height)))
                                }
                            }
                        }

                        // Play button overlay
                        VideoIconButton {
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 8
                            size: 38
                            kind: "filled"
                            iconName: "play_arrow"
                            iconFill: 1
                            tooltipText: Translation.tr("Play")
                            onClicked: VideoQueue.loadPlaylist(plCard.plName)
                        }
                    }

                    // Name / inline rename
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        StyledText {
                            id: plTitleTxt
                            visible: !plCard.isRenaming
                            Layout.fillWidth: true
                            text: plCard.plName
                            font.family: Appearance.font.family.title
                            font.pixelSize: 15
                            font.variableAxes: VideoStyle.axesTitle
                            color: VideoStyle.colText
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        TextInput {
                            id: renameInput
                            visible: plCard.isRenaming
                            Layout.fillWidth: true
                            text: plCard.plName
                            color: VideoStyle.colText
                            font.family: VideoStyle.family
                            font.pixelSize: 14
                            font.variableAxes: VideoStyle.axesText
                            clip: true
                            onAccepted: {
                                const next = text.trim();
                                if (next && next !== plCard.plName)
                                    VideoQueue.renamePlaylist(plCard.plName, next);
                                root._renamingName = "";
                            }
                            Keys.onEscapePressed: root._renamingName = ""
                        }

                        VideoIconButton {
                            visible: !plCard.isRenaming
                            size: 28
                            iconName: "edit"
                            iconSize: 16
                            tooltipText: Translation.tr("Rename")
                            onClicked: {
                                root._renamingName = plCard.plName;
                                renameInput.text = plCard.plName;
                                renameInput.forceActiveFocus();
                            }
                        }
                        VideoIconButton {
                            visible: !plCard.isRenaming
                            size: 28
                            iconName: "delete"
                            iconSize: 16
                            tooltipText: Translation.tr("Delete")
                            onClicked: VideoQueue.deletePlaylist(plCard.plName)
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: {
                            const parts = [Translation.tr("%1 videos").arg(plCard.plCount)];
                            const dt = Shapes.formatDuration(plCard.plDur);
                            if (dt)
                                parts.push(dt);
                            return parts.join(" · ");
                        }
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesText
                        color: VideoStyle.colSubtext
                        elide: Text.ElideRight
                    }
                }

                Loader {
                    active: plHover.hovered && !plCard.isRenaming && !plGrid.moving && !plGrid.dragging && plCard.plName.length > 0
                    sourceComponent: VideoToolTip {
                        target: plTitleTxt
                        active: true
                        text: plCard.plName
                        side: "below"
                        delay: 500
                        maxTextWidth: 420
                    }
                }
                HoverHandler { id: plHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    id: plTap
                    onTapped: if (!plCard.isRenaming) root._openPlaylistDetail(plCard.plName)
                }
            }
        }
    }
}
