pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video
import "HomeShapes.js" as Shapes

Rectangle {
    id: root

    property string videoPath: ""
    property string title: ""
    property string folder: ""
    property real duration: 0
    property int videoWidth: 0
    property int videoHeight: 0
    property real progressValue: 0
    property bool watched: false
    property bool favorite: false
    property bool missing: false
    property string _requestedPath: ""
    property real innerPadding: 8
    property bool tooltipAllowed: true
    property bool forceHovered: false

    property bool _ready: false
    property bool _hadThumbAtStart: false
    property bool _thumbAnimateIn: false
    property bool _overlayAlive: false
    property bool _overlayShown: false

    signal activated()
    signal menuRequested(real gx, real gy)
    signal forgetRequested()

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property bool isHovered: hover.hovered || root.forceHovered
    readonly property bool isEngaged: root.isHovered || root.activeFocus
    readonly property string thumbPath: {
        const _ = VideoLibrary.metaRev;
        return root.videoPath ? VideoLibrary.thumb(root.videoPath) : "";
    }
    readonly property string fullTipText: Shapes.fileBaseName(root.videoPath) || root.title
    readonly property bool unreadable: VideoLibrary.unreadable(root.videoPath)
    readonly property string durText: Shapes.formatDuration(root.duration)
    readonly property string subText: {
        if (root.missing)
            return Translation.tr("File not found");
        if (root.unreadable)
            return Translation.tr("Damaged or incomplete file");
        if (root.progressValue > 0 && root.progressValue < 1 && root.duration > 0) {
            const left = Shapes.formatRemainingMinutes(root.duration * (1 - root.progressValue));
            if (left > 0)
                return Translation.tr("%1 min left").arg(left);
        }
        const parts = [];
        const fn = Shapes.folderBaseName(root.folder);
        if (fn)
            parts.push(fn);
        const res = Shapes.resolutionLabel(root.videoWidth, root.videoHeight);
        if (res)
            parts.push(res);
        return parts.join(" · ");
    }

    function _syncThumbRequest(): void {
        const p = root.videoPath;
        if (root._requestedPath && root._requestedPath !== p) {
            VideoLibrary.cancelThumb(root._requestedPath);
            root._requestedPath = "";
        }
        if (p && !root.missing && !VideoStore.isUrl(p) && !VideoLibrary.thumb(p)) {
            root._requestedPath = p;
            VideoLibrary.requestThumb(p);
        }
    }

    function _syncOverlay(): void {
        if (root.isEngaged) {
            overlayExitTimer.stop();
            if (!root._overlayAlive) {
                root._overlayAlive = true;
                if (VideoStyle.reducedMotion) {
                    root._overlayShown = true;
                } else {
                    root._overlayShown = false;
                    Qt.callLater(function () {
                        if (root.isEngaged)
                            root._overlayShown = true;
                    });
                }
            } else {
                root._overlayShown = true;
            }
        } else {
            root._overlayShown = false;
            if (VideoStyle.reducedMotion) {
                overlayExitTimer.stop();
                root._overlayAlive = false;
            } else if (root._overlayAlive) {
                overlayExitTimer.restart();
            }
        }
    }

    onIsEngagedChanged: root._syncOverlay()
    onVideoPathChanged: {
        root._hadThumbAtStart = Boolean(root.videoPath && VideoLibrary.thumb(root.videoPath));
        root._thumbAnimateIn = !root._hadThumbAtStart;
        root._syncThumbRequest();
    }
    Component.onCompleted: {
        root._hadThumbAtStart = Boolean(root.videoPath && VideoLibrary.thumb(root.videoPath));
        root._thumbAnimateIn = !root._hadThumbAtStart;
        root._syncThumbRequest();
        if (root.isEngaged) {
            root._overlayAlive = true;
            root._overlayShown = true;
        }
        Qt.callLater(function () { root._ready = true; });
    }
    Component.onDestruction: {
        overlayExitTimer.stop();
        if (root._requestedPath)
            VideoLibrary.cancelThumb(root._requestedPath);
    }

    Timer {
        id: overlayExitTimer
        interval: Math.max(1, VideoStyle.durationDefault)
        repeat: false
        onTriggered: {
            if (!root.isEngaged)
                root._overlayAlive = false;
        }
    }

    activeFocusOnTab: true
    radius: VideoStyle.radiusLarge
    color: root.activeFocus ? VideoStyle.colFocusFill
        : root.isHovered ? Appearance.colors.colLayer1Hover
        : "transparent"
    opacity: root.missing ? 0.62 : 1.0
    scale: leftTap.pressed && !root.missing ? 0.98 : 1.0

    Behavior on color {
        enabled: root._ready && !VideoStyle.reducedMotion
        ColorAnimation {
            duration: VideoStyle.durationFast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveFast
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

    Keys.onReturnPressed: event => {
        if (!root.missing)
            root.activated();
        event.accepted = true;
    }
    Keys.onEnterPressed: event => {
        if (!root.missing)
            root.activated();
        event.accepted = true;
    }
    Keys.onMenuPressed: event => {
        const pt = root.mapToItem(null, root.width - 24, 24);
        root.menuRequested(pt.x, pt.y);
        event.accepted = true;
    }

    Column {
        anchors.fill: parent
        anchors.margins: root.innerPadding
        spacing: 8

        ClippingRectangle {
            id: thumbFrame
            width: parent.width
            height: Math.round(width * 9 / 16)
            radius: root.isHovered ? VideoStyle.radiusSmall : VideoStyle.radiusLarge
            color: VideoStyle.colField

            Behavior on radius {
                enabled: root._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationDefault
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveDefault
                }
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: thumbImg.status !== Image.Ready || thumbImg.opacity < 0.99
                text: root.missing || root.unreadable ? "broken_image" : "movie"
                iconSize: 32
                color: VideoStyle.colSubtext
            }

            Image {
                id: thumbImg
                anchors.fill: parent
                source: (!root.missing && root.thumbPath) ? ("file://" + root.thumbPath) : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                retainWhileLoading: true
                sourceSize: Qt.size(
                    Shapes.decodeSize(thumbFrame.width * root.dpr),
                    Shapes.decodeSize(thumbFrame.height * root.dpr)
                )
                scale: (root.isHovered && !root.missing) ? 1.05 : 1.0
                opacity: status === Image.Ready ? 1.0 : 0.0
                onStatusChanged: {
                    if (status === Image.Ready && root._hadThumbAtStart)
                        root._thumbAnimateIn = false;
                }

                Behavior on scale {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
                Behavior on opacity {
                    enabled: root._ready && root._thumbAnimateIn && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
            }

            // Lazy hover-only scrim, play shape and more button; kept alive until exit finishes.
            Loader {
                anchors.fill: parent
                active: root._overlayAlive
                sourceComponent: Item {
                    readonly property bool shown: root._overlayShown

                    Rectangle {
                        anchors.fill: parent
                        visible: !root.missing
                        color: VideoStyle.alpha(VideoStyle.colLetterbox, 0.32)
                        opacity: (shown && root.isHovered) ? 1.0 : 0.0

                        Behavior on opacity {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveFast
                            }
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 48
                            height: 48
                            radius: VideoStyle.activeSquare(height)
                            color: VideoStyle.colPrimary
                            scale: (shown && root.isHovered) ? 1.0 : 0.6
                            opacity: (shown && root.isHovered) ? 1.0 : 0.0

                            Behavior on scale {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationSmall
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveSmall
                                }
                            }
                            Behavior on opacity {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationFast
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveFast
                                }
                            }

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "play_arrow"
                                iconSize: 28
                                fill: 1
                                color: VideoStyle.colOnPrimary
                            }
                        }
                    }

                    VideoIconButton {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 6
                        size: 32
                        iconName: "more_vert"
                        iconSize: 18
                        kind: "tonal"
                        tooltipText: Translation.tr("More")
                        opacity: shown ? 1.0 : 0.0
                        transform: Translate {
                            x: shown ? 0 : 10
                            y: shown ? 0 : -10

                            Behavior on x {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationSmall
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveSmall
                                }
                            }
                            Behavior on y {
                                enabled: !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationSmall
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveSmall
                                }
                            }
                        }
                        Behavior on opacity {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveFast
                            }
                        }
                        onClicked: {
                            const pt = mapToItem(null, 0, height);
                            root.menuRequested(pt.x, pt.y);
                        }
                    }
                }
            }

            // Lazy favourite or watched indicator (top-left)
            Loader {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 8
                active: root.favorite || root.watched
                sourceComponent: Rectangle {
                    height: 24
                    width: 24
                    radius: VideoStyle.pill(height)
                    color: VideoStyle.colPill

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.favorite ? "favorite" : "check"
                        iconSize: 15
                        fill: root.favorite ? 1 : 0
                        color: root.favorite ? VideoStyle.colPrimary : VideoStyle.colText
                    }
                }
            }

            // Opaque duration chip (bottom-right), fixed position regardless of progress bar.
            Loader {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: 8
                anchors.bottomMargin: 10
                active: !root.missing && root.durText.length > 0
                sourceComponent: Rectangle {
                    height: 22
                    width: durLabel.implicitWidth + 12
                    radius: VideoStyle.pill(height)
                    color: VideoStyle.colPill

                    StyledText {
                        id: durLabel
                        anchors.centerIn: parent
                        text: root.durText
                        font.family: VideoStyle.family
                        font.pixelSize: 11
                        font.variableAxes: VideoStyle.axesDigits
                        color: VideoStyle.colText
                    }
                }
            }

            // Progress line at the bottom inside the image
            Rectangle {
                visible: root.progressValue > 0 && root.progressValue < 1
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 4
                color: VideoStyle.alpha(VideoStyle.colLetterbox, 0.55)

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(4, Math.round(parent.width * Math.min(1, root.progressValue)))
                    color: VideoStyle.colPrimary
                }
            }
        }

        Column {
            width: parent.width
            spacing: 2

            StyledText {
                id: titleTxt
                width: parent.width
                text: root.title || root.videoPath
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
                maximumLineCount: 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                verticalAlignment: Text.AlignTop
            }

            RowLayout {
                width: parent.width
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    text: root.subText
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesText
                    color: root.missing ? VideoStyle.colError : VideoStyle.colSubtext
                    elide: Text.ElideRight
                }

                Loader {
                    active: root.missing
                    sourceComponent: Rectangle {
                        implicitHeight: 22
                        implicitWidth: forgetLbl.implicitWidth + 14
                        radius: VideoStyle.pill(height)
                        color: VideoStyle.colErrorContainer

                        StyledText {
                            id: forgetLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Forget")
                            font.family: VideoStyle.family
                            font.pixelSize: 11
                            font.variableAxes: VideoStyle.axesStrong
                            color: VideoStyle.colOnErrorContainer
                        }

                        TapHandler {
                            onTapped: root.forgetRequested()
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
            }
        }
    }

    Loader {
        active: root.isHovered && root.tooltipAllowed && VideoStore.view !== "player" && root.fullTipText.length > 0
        sourceComponent: VideoToolTip {
            target: titleTxt
            active: root.isHovered && root.tooltipAllowed && VideoStore.view !== "player" && root.fullTipText.length > 0
            text: root.fullTipText
            side: "below"
            delay: 500
            maxTextWidth: 420
        }
    }

    HoverHandler {
        id: hover
        cursorShape: root.missing ? Qt.ArrowCursor : Qt.PointingHandCursor
    }

    TapHandler {
        id: leftTap
        acceptedButtons: Qt.LeftButton
        onTapped: {
            if (!root.missing)
                root.activated();
        }
    }

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => {
            const pt = root.mapToItem(null, eventPoint.position.x, eventPoint.position.y);
            root.menuRequested(pt.x, pt.y);
        }
    }
}
