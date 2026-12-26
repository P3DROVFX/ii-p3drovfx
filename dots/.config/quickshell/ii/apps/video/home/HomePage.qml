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

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real sidePad: root.width < 600 ? 14 : 20
    readonly property int tilePad: 8

    readonly property var continueList: {
        const _ = VideoStore.historyRev;
        return VideoStore.continueWatching(5);
    }
    readonly property var recentList: {
        const _ = VideoStore.historyRev;
        const shown = {};
        const c = root.continueList;
        for (let i = 0; i < c.length && i < 3; i++)
            shown[c[i].path] = true;
        const all = VideoStore.recent(16) || [];
        const out = [];
        for (let j = 0; j < all.length; j++) {
            if (!shown[all[j].path])
                out.push(all[j]);
        }
        return out;
    }
    readonly property var favoriteItems: {
        const _ = VideoStore.historyRev;
        const _m = VideoLibrary.metaRev;
        const favs = VideoStore.favorites() || [];
        const byPath = {};
        const lib = VideoLibrary.items || [];
        for (let i = 0; i < lib.length; i++)
            byPath[lib[i].path] = lib[i];
        const out = [];
        for (let j = 0; j < favs.length; j++) {
            const p = favs[j];
            if (byPath[p])
                out.push(byPath[p]);
            else
                out.push({ path: p, title: p.split("/").pop(), folder: "", dur: 0, w: 0, h: 0, missing: VideoStore.isMissing(p) });
        }
        return out;
    }
    readonly property var newItems: {
        const src = VideoLibrary.items || [];
        if (src.length === 0)
            return [];
        const copy = src.slice();
        copy.sort(function (a, b) { return (b.mtime || 0) - (a.mtime || 0); });
        return copy.slice(0, 16);
    }
    readonly property var folderList: VideoLibrary.folders || []

    readonly property bool hasContent: root.continueList.length > 0 || root.recentList.length > 0 || root.newItems.length > 0 || root.favoriteItems.length > 0
    readonly property var heroItem: root.continueList.length > 0 ? root.continueList[0] : null
    readonly property var sideHeroItems: root.continueList.slice(1, 3)
    readonly property bool wideHero: root.width >= 900 && root.sideHeroItems.length > 0

    function _itemProgress(path: string, pos: real, dur: real): real {
        if (typeof VideoStore.progress === "function")
            return VideoStore.progress(path);
        return (dur > 0 && pos > 0) ? Math.min(1, pos / dur) : 0;
    }

    function _openItem(item: var): void {
        if (!item || !item.path)
            return;
        VideoStore.open([item], { play: true });
    }

    property bool _ready: false
    property bool _emptyShown: false
    property bool _heroProgReady: false

    Component.onCompleted: {
        Qt.callLater(function () {
            root._ready = true;
            root._emptyShown = true;
            root._heroProgReady = true;
        });
    }

    FontMetrics {
        id: shelfTitleMetrics
        font.family: VideoStyle.family
        font.pixelSize: 14
        font.variableAxes: VideoStyle.axesStrong
    }

    FontMetrics {
        id: shelfSubMetrics
        font.family: VideoStyle.family
        font.pixelSize: 12
        font.variableAxes: VideoStyle.axesText
    }

    // Empty state + drag-and-drop target
    Item {
        anchors.fill: parent
        visible: !root.hasContent && !VideoLibrary.loading

        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 520)
            spacing: 16

            MaterialShape {
                Layout.alignment: Qt.AlignHCenter
                implicitSize: 128
                shape: dropArea.containsDrag ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Cookie9Sided
                color: dropArea.containsDrag ? VideoStyle.colPrimaryContainer : VideoStyle.colSecondaryContainer
                opacity: (root._emptyShown || VideoStyle.reducedMotion) ? 1.0 : 0.0
                scale: (root._emptyShown || VideoStyle.reducedMotion) ? 1.0 : 0.85

                Behavior on opacity {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationEnter
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveEnter
                    }
                }
                Behavior on scale {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationEnter
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveEnter
                    }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "movie"
                    iconSize: 54
                    fill: 1
                    color: dropArea.containsDrag ? VideoStyle.colOnPrimaryContainer : VideoStyle.colOnSecondaryContainer
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("What are we watching?")
                font.family: Appearance.font.family.title
                font.pixelSize: 28
                font.variableAxes: VideoStyle.axesTitle
                color: VideoStyle.colText
                wrapMode: Text.WordWrap
                opacity: (root._emptyShown || VideoStyle.reducedMotion) ? 1.0 : 0.0
                transform: Translate {
                    y: (root._emptyShown || VideoStyle.reducedMotion) ? 0 : 12
                    Behavior on y {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationEnter
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveEnter
                        }
                    }
                }
                Behavior on opacity {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationEnter
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveEnter
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("Drop a video file here, or pick one from your folders or a URL.")
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesText
                color: VideoStyle.colSubtext
                wrapMode: Text.WordWrap
                opacity: (root._emptyShown || VideoStyle.reducedMotion) ? 1.0 : 0.0
                transform: Translate {
                    y: (root._emptyShown || VideoStyle.reducedMotion) ? 0 : 16
                    Behavior on y {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationEnter
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveEnter
                        }
                    }
                }
                Behavior on opacity {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationEnter
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveEnter
                    }
                }
            }

            Flow {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 6
                spacing: 10

                HomePillButton {
                    implicitHeight: 42
                    kind: "primary"
                    iconName: "video_file"
                    iconFill: 1
                    pixelSize: 14
                    label: Translation.tr("Open file")
                    onClicked: if (root.shell) root.shell.openFile()
                }

                HomePillButton {
                    implicitHeight: 42
                    kind: "tonal"
                    iconName: "create_new_folder"
                    pixelSize: 14
                    label: Translation.tr("Add folder")
                    onClicked: if (root.shell) root.shell.addFolder()
                }

                HomePillButton {
                    implicitHeight: 42
                    kind: "tonal"
                    iconName: "link"
                    pixelSize: 14
                    label: Translation.tr("Open URL")
                    onClicked: if (root.shell) root.shell.openUrl()
                }
            }
        }
    }

    // Loading state
    Item {
        anchors.fill: parent
        visible: !root.hasContent && VideoLibrary.loading

        StyledText {
            anchors.centerIn: parent
            text: Translation.tr("Scanning your folders...")
            font.family: VideoStyle.family
            font.pixelSize: 14
            font.variableAxes: VideoStyle.axesText
            color: VideoStyle.colSubtext
        }
    }

    // Main scrolling content
    Flickable {
        id: scroller
        anchors.fill: parent
        visible: root.hasContent
        contentWidth: width
        contentHeight: mainCol.implicitHeight + 36
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AsNeeded
        }

        Column {
            id: mainCol
            x: 0
            y: root.sidePad
            width: scroller.width
            spacing: 24

            // Hero: Continue watching
            Column {
                visible: root.heroItem !== null
                x: root.sidePad
                width: Math.max(0, mainCol.width - root.sidePad * 2)
                spacing: 12

                StyledText {
                    text: Translation.tr("Continue watching")
                    font.family: Appearance.font.family.title
                    font.pixelSize: 20
                    font.variableAxes: VideoStyle.axesTitle
                    color: VideoStyle.colText
                }

                Item {
                    id: heroRow
                    width: parent.width
                    readonly property real gap: 12
                    readonly property real heroHeight: Math.round(Math.max(220, Math.min(380, width / 2.6)))
                    readonly property real sideWidth: root.wideHero ? Math.round(Math.max(240, Math.min(340, width * 0.30))) : 0
                    height: heroHeight

                    // Primary hero picture (no gradient scrim over image)
                    ClippingRectangle {
                        id: heroCard
                        readonly property var hItem: root.heroItem
                        readonly property string hPath: hItem ? String(hItem.path || "") : ""
                        readonly property real hDur: hItem ? Number(hItem.dur || 0) : 0
                        readonly property real hPos: hItem ? Number(hItem.pos || 0) : 0
                        readonly property real hProg: hItem ? root._itemProgress(hPath, hPos, hDur) : 0
                        readonly property int hLeftMin: (hDur > hPos) ? Shapes.formatRemainingMinutes(hDur - hPos) : 0
                        readonly property string hThumb: {
                            const _ = VideoLibrary.metaRev;
                            return hPath ? VideoLibrary.thumb(hPath) : "";
                        }

                        onHPathChanged: {
                            if (hPath && !VideoStore.isUrl(hPath) && !VideoLibrary.thumb(hPath))
                                VideoLibrary.requestThumb(hPath);
                        }
                        Component.onCompleted: {
                            if (hPath && !VideoStore.isUrl(hPath) && !VideoLibrary.thumb(hPath))
                                VideoLibrary.requestThumb(hPath);
                        }

                        x: 0
                        y: 0
                        width: root.wideHero ? (heroRow.width - heroRow.sideWidth - heroRow.gap) : heroRow.width
                        height: heroRow.heroHeight
                        radius: heroHover.hovered ? VideoStyle.radiusLarge : VideoStyle.radiusVeryLarge
                        color: VideoStyle.colField
                        scale: heroTap.pressed ? 0.985 : 1.0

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

                        Item {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: heroPillsCol.top
                            visible: heroImg.status !== Image.Ready || heroImg.opacity < 0.99

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "movie"
                                iconSize: Math.min(64, Math.max(32, Math.round(parent.height * 0.6)))
                                color: VideoStyle.colSubtext
                            }
                        }

                        Image {
                            id: heroImg
                            anchors.fill: parent
                            source: heroCard.hThumb ? ("file://" + heroCard.hThumb) : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            retainWhileLoading: true
                            sourceSize: Qt.size(
                                Shapes.decodeSize(heroCard.width * root.dpr),
                                Shapes.decodeSize(heroCard.height * root.dpr)
                            )
                            opacity: status === Image.Ready ? 1.0 : 0.0
                            scale: heroHover.hovered ? 1.04 : 1.0

                            Behavior on scale {
                                enabled: root._ready && !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationDefault
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveDefault
                                }
                            }
                            Behavior on opacity {
                                enabled: root._ready && !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationDefault
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveDefault
                                }
                            }
                        }

                        // Lower-left opaque pills
                        ColumnLayout {
                            id: heroPillsCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: heroWavePill.top
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            anchors.bottomMargin: 10
                            spacing: 8

                            // Title pill
                            Rectangle {
                                id: heroTitlePill
                                Layout.maximumWidth: parent.width
                                implicitHeight: 34
                                implicitWidth: Math.min(parent.width, Math.ceil(heroTitleMetrics.advanceWidth) + 28)
                                radius: VideoStyle.pill(height)
                                color: VideoStyle.colPill

                                TextMetrics {
                                    id: heroTitleMetrics
                                    font.family: Appearance.font.family.title
                                    font.pixelSize: 16
                                    font.variableAxes: VideoStyle.axesTitle
                                    text: heroCard.hItem ? (heroCard.hItem.title || heroCard.hPath) : ""
                                }

                                StyledText {
                                    id: heroTitleTxt
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    verticalAlignment: Text.AlignVCenter
                                    text: heroTitleMetrics.text
                                    font: heroTitleMetrics.font
                                    color: VideoStyle.colText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }
                            }

                            RowLayout {
                                spacing: 8

                                // Remaining minutes pill with digits axes 26px
                                Rectangle {
                                    visible: heroCard.hLeftMin > 0
                                    implicitHeight: 42
                                    implicitWidth: leftRow.implicitWidth + 28
                                    radius: VideoStyle.pill(height)
                                    color: VideoStyle.colPill

                                    RowLayout {
                                        id: leftRow
                                        anchors.centerIn: parent
                                        spacing: 6

                                        StyledText {
                                            text: String(heroCard.hLeftMin)
                                            font.family: VideoStyle.family
                                            font.pixelSize: 26
                                            font.variableAxes: VideoStyle.axesDigits
                                            color: VideoStyle.colText
                                        }
                                        StyledText {
                                            text: Translation.tr("min left")
                                            font.family: VideoStyle.family
                                            font.pixelSize: 13
                                            font.variableAxes: VideoStyle.axesStrong
                                            color: VideoStyle.colSubtext
                                        }
                                    }
                                }

                                // Primary Resume pill (shared centered icon+label button)
                                HomePillButton {
                                    implicitHeight: 42
                                    kind: "primary"
                                    iconName: "play_arrow"
                                    iconFill: 1
                                    iconSize: 22
                                    pixelSize: 14
                                    label: Translation.tr("Resume")
                                    onClicked: root._openItem(heroCard.hItem)
                                }
                            }
                        }

                        // Opaque strip/pill at the bottom so the wavy progress line reads on any image.
                        Rectangle {
                            id: heroWavePill
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            anchors.bottomMargin: 12
                            height: 20
                            radius: VideoStyle.pill(height)
                            color: VideoStyle.colPill

                            WavyProgress {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                value: (root._heroProgReady || VideoStyle.reducedMotion) ? heroCard.hProg : 0
                                strokeWidth: 3.5
                                amplitude: 2.2
                                wavelength: 22
                                indicatorColor: VideoStyle.colPrimary
                                trackColor: VideoStyle.alpha(VideoStyle.colText, 0.28)

                                Behavior on value {
                                    enabled: !VideoStyle.reducedMotion
                                    NumberAnimation {
                                        duration: VideoStyle.durationEnter
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: VideoStyle.curveEnter
                                    }
                                }
                            }
                        }

                        Loader {
                            active: heroHover.hovered && !tileMenu.opened && !scroller.moving && !scroller.dragging && heroCard.hPath.length > 0
                            sourceComponent: VideoToolTip {
                                target: heroTitleTxt
                                active: true
                                text: Shapes.fileBaseName(heroCard.hPath) || (heroCard.hItem ? String(heroCard.hItem.title || "") : "")
                                side: "below"
                                delay: 500
                                maxTextWidth: 420
                            }
                        }

                        TapHandler {
                            id: heroTap
                            onTapped: root._openItem(heroCard.hItem)
                        }
                        HoverHandler { id: heroHover; cursorShape: Qt.PointingHandCursor }
                    }

                    // Two smaller unfinished cards beside hero (>= 900px)
                    ColumnLayout {
                        visible: root.wideHero
                        x: heroCard.width + heroRow.gap
                        y: 0
                        width: heroRow.sideWidth
                        height: heroRow.heroHeight
                        spacing: heroRow.gap

                        Repeater {
                            model: root.sideHeroItems.length

                            ClippingRectangle {
                                id: sideCard
                                required property int index
                                readonly property var sItem: root.sideHeroItems[index]
                                readonly property string sPath: sItem ? String(sItem.path || "") : ""
                                readonly property real sDur: sItem ? Number(sItem.dur || 0) : 0
                                readonly property real sPos: sItem ? Number(sItem.pos || 0) : 0
                                readonly property real sProg: sItem ? root._itemProgress(sPath, sPos, sDur) : 0
                                readonly property int sLeft: (sDur > sPos) ? Shapes.formatRemainingMinutes(sDur - sPos) : 0
                                readonly property string sThumb: {
                                    const _ = VideoLibrary.metaRev;
                                    return sPath ? VideoLibrary.thumb(sPath) : "";
                                }

                                Component.onCompleted: {
                                    if (sPath && !VideoStore.isUrl(sPath) && !VideoLibrary.thumb(sPath))
                                        VideoLibrary.requestThumb(sPath);
                                }

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: sideHover.hovered ? VideoStyle.radiusSmall : VideoStyle.radiusLarge
                                color: VideoStyle.colField
                                scale: sideTap.pressed ? 0.98 : 1.0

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

                                Image {
                                    anchors.fill: parent
                                    source: sideCard.sThumb ? ("file://" + sideCard.sThumb) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    retainWhileLoading: true
                                    sourceSize: Qt.size(
                                        Shapes.decodeSize(sideCard.width * root.dpr),
                                        Shapes.decodeSize(sideCard.height * root.dpr)
                                    )
                                    opacity: status === Image.Ready ? 1.0 : 0.0
                                    scale: sideHover.hovered ? 1.05 : 1.0
                                    Behavior on scale {
                                        enabled: root._ready && !VideoStyle.reducedMotion
                                        NumberAnimation {
                                            duration: VideoStyle.durationDefault
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: VideoStyle.curveDefault
                                        }
                                    }
                                    Behavior on opacity {
                                        enabled: root._ready && !VideoStyle.reducedMotion
                                        NumberAnimation {
                                            duration: VideoStyle.durationDefault
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: VideoStyle.curveDefault
                                        }
                                    }
                                }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 10
                                    anchors.bottomMargin: 12
                                    height: 28
                                    width: Math.min(parent.width - 20, sTitle.implicitWidth + 20)
                                    radius: VideoStyle.pill(height)
                                    color: VideoStyle.colPill

                                    StyledText {
                                        id: sTitle
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, parent.width - 20)
                                        text: sideCard.sItem ? (sideCard.sItem.title || sideCard.sPath) : ""
                                        font.family: VideoStyle.family
                                        font.pixelSize: 12
                                        font.variableAxes: VideoStyle.axesStrong
                                        color: VideoStyle.colText
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 1
                                        elide: Text.ElideRight
                                    }
                                }

                                Loader {
                                    active: sideHover.hovered && !tileMenu.opened && !scroller.moving && !scroller.dragging && sideCard.sPath.length > 0
                                    sourceComponent: VideoToolTip {
                                        target: sTitle
                                        active: true
                                        text: Shapes.fileBaseName(sideCard.sPath) || (sideCard.sItem ? String(sideCard.sItem.title || "") : "")
                                        side: "below"
                                        delay: 500
                                        maxTextWidth: 420
                                    }
                                }

                                Rectangle {
                                    visible: sideCard.sLeft > 0
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 8
                                    height: 24
                                    width: sLeftLbl.implicitWidth + 14
                                    radius: VideoStyle.pill(height)
                                    color: VideoStyle.colPill

                                    StyledText {
                                        id: sLeftLbl
                                        anchors.centerIn: parent
                                        text: Translation.tr("%1 min left").arg(sideCard.sLeft)
                                        font.family: VideoStyle.family
                                        font.pixelSize: 11
                                        font.variableAxes: VideoStyle.axesDigits
                                        color: VideoStyle.colText
                                    }
                                }

                                Rectangle {
                                    visible: sideCard.sProg > 0
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 4
                                    color: VideoStyle.alpha(VideoStyle.colLetterbox, 0.5)
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: Math.max(4, Math.round(parent.width * sideCard.sProg))
                                        color: VideoStyle.colPrimary
                                    }
                                }

                                TapHandler {
                                    id: sideTap
                                    onTapped: root._openItem(sideCard.sItem)
                                }
                                HoverHandler { id: sideHover; cursorShape: Qt.PointingHandCursor }
                            }
                        }
                    }
                }
            }

            // Reusable horizontal shelf component: runs to the slab edge, tiles aligned to sidePad.
            component VideoShelf: Column {
                id: shelf
                property string heading: ""
                property var entries: []

                visible: shelf.entries && shelf.entries.length > 0
                width: mainCol.width
                spacing: 6

                StyledText {
                    x: root.sidePad
                    width: Math.max(0, shelf.width - root.sidePad * 2)
                    text: shelf.heading
                    font.family: Appearance.font.family.title
                    font.pixelSize: 18
                    font.variableAxes: VideoStyle.axesTitle
                    color: VideoStyle.colText
                    elide: Text.ElideRight
                }

                Item {
                    id: shelfWrap
                    width: shelf.width
                    height: Math.round((248 - root.tilePad * 2) * 9 / 16) + Math.ceil(shelfTitleMetrics.height * 2) + Math.ceil(shelfSubMetrics.height) + 12 + root.tilePad * 2

                    ListView {
                        id: shelfList
                        anchors.fill: parent
                        orientation: ListView.Horizontal
                        // Align thumbnail inner edge with heading/hero edge (sidePad - tilePad).
                        leftMargin: Math.max(0, root.sidePad - root.tilePad)
                        rightMargin: Math.max(0, root.sidePad - root.tilePad)
                        spacing: 4
                        clip: true
                        reuseItems: true
                        cacheBuffer: 240
                        model: shelf.entries

                        delegate: VideoTile {
                            required property var modelData
                            readonly property var m: VideoLibrary.meta(modelData.path)
                            width: 248
                            height: shelfList.height
                            innerPadding: root.tilePad
                            tooltipAllowed: !tileMenu.opened && !shelfList.moving && !shelfList.dragging && !scroller.moving && !scroller.dragging
                            videoPath: String(modelData.path || "")
                            title: String(modelData.title || "")
                            folder: String(modelData.folder || "")
                            duration: Number(modelData.dur || (m ? m.dur : 0) || 0)
                            videoWidth: Number(modelData.w || (m ? m.w : 0) || 0)
                            videoHeight: Number(modelData.h || (m ? m.h : 0) || 0)
                            progressValue: root._itemProgress(videoPath, Number(modelData.pos || 0), duration)
                            watched: {
                                const _ = VideoStore.historyRev;
                                return typeof VideoStore.isWatched === "function" ? VideoStore.isWatched(videoPath) : false;
                            }
                            favorite: {
                                const _ = VideoStore.historyRev;
                                return VideoStore.isFavorite(videoPath);
                            }
                            missing: Boolean(modelData.missing)
                            onActivated: root._openItem(modelData)
                            onMenuRequested: (gx, gy) => {
                                const local = tileMenu.parent ? tileMenu.parent.mapFromItem(null, gx, gy) : Qt.point(gx, gy);
                                tileMenu.openFor(modelData, local.x, local.y);
                            }
                            onForgetRequested: VideoStore.forget(videoPath)
                        }

                        WheelHandler {
                            onWheel: event => {
                                const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                                shelfList.contentX = Math.max(-shelfList.leftMargin, Math.min(Math.max(-shelfList.leftMargin, shelfList.contentWidth - shelfList.width + shelfList.rightMargin), shelfList.contentX - delta));
                                event.accepted = true;
                            }
                        }
                    }

                    // Edge arrows on hover
                    VideoIconButton {
                        visible: shelfHover.hovered && shelfList.contentX > -shelfList.leftMargin + 4
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -24
                        anchors.leftMargin: 8
                        size: 38
                        kind: "tonal"
                        iconName: "chevron_left"
                        onClicked: shelfList.contentX = Math.max(-shelfList.leftMargin, shelfList.contentX - 500)
                    }

                    VideoIconButton {
                        visible: shelfHover.hovered && shelfList.contentX < (shelfList.contentWidth - shelfList.width + shelfList.rightMargin - 4)
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -24
                        anchors.rightMargin: 8
                        size: 38
                        kind: "tonal"
                        iconName: "chevron_right"
                        onClicked: shelfList.contentX = Math.min(Math.max(-shelfList.leftMargin, shelfList.contentWidth - shelfList.width + shelfList.rightMargin), shelfList.contentX + 500)
                    }

                    HoverHandler { id: shelfHover }
                }
            }

            VideoShelf {
                heading: Translation.tr("Recently played")
                entries: root.recentList
            }

            VideoShelf {
                heading: Translation.tr("New in your folders")
                entries: root.newItems
            }

            VideoShelf {
                heading: Translation.tr("Favourites")
                entries: root.favoriteItems
            }

            // Folders as chips
            Column {
                visible: root.folderList.length > 0
                x: root.sidePad
                width: Math.max(0, mainCol.width - root.sidePad * 2)
                spacing: 10

                StyledText {
                    text: Translation.tr("Folders")
                    font.family: Appearance.font.family.title
                    font.pixelSize: 18
                    font.variableAxes: VideoStyle.axesTitle
                    color: VideoStyle.colText
                }

                Flow {
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: root.folderList.length

                        HomePillButton {
                            required property int index
                            readonly property string fPath: String(root.folderList[index] || "")
                            implicitHeight: 38
                            kind: "tonal"
                            iconName: "folder"
                            label: Shapes.folderBaseName(fPath) || fPath
                            onClicked: {
                                VideoLibrary.openFolder(fPath);
                                VideoStore.page = "library";
                            }
                        }
                    }
                }
            }
        }
    }

    DropArea {
        id: dropArea
        anchors.fill: parent
        onDropped: drop => {
            if (drop.hasUrls && drop.urls.length > 0) {
                VideoStore.open(drop.urls, { play: true });
                drop.acceptProposedAction();
            }
        }
    }

    VideoTileMenu {
        id: tileMenu
        parent: root
    }
}
