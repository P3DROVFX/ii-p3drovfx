pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Item {
    id: root

    property var session: null
    property bool dropActive: false
    property bool dropEnqueueSide: false
    property bool dropIsSubtitle: false
    property real topClearance: 150
    property real bottomClearance: 164

    readonly property bool subsActive: Boolean(root.session && root.session.engine && root.session.engine.subtitlesVisible && Number(root.session.engine.subtitleTrack || 0) > 0)
    readonly property real upNextClearance: {
        if (root.subsActive && root.width < 1000 && root.session && typeof root.session.effectiveSubtitlePosition === "function") {
            const subPos = Number(root.session.effectiveSubtitlePosition());
            const subBottomPx = root.height * (100 - subPos) / 100;
            return Math.max(root.bottomClearance, Math.round(subBottomPx + 56));
        }
        return root.bottomClearance;
    }

    signal backRequested()

    readonly property bool isError: Boolean(root.session && root.session.isError)
    readonly property bool showLoading: Boolean(root.session && root.session.loadingDelayed && !root.isError)
    readonly property bool showResume: Boolean(root.session && root.session.showResumeAsk && !root.isError)
    readonly property bool showUpNext: Boolean(root.session && root.session.showUpNext && !root.isError)
    readonly property string rawErrorText: (root.session && root.session.engine && root.session.engine.errorString)
        ? String(root.session.engine.errorString).trim()
        : ""
    readonly property string errorText: {
        const low = root.rawErrorText.toLowerCase();
        if (!low)
            return Translation.tr("Could not play this video.");
        if (low.indexOf("no such file") >= 0 || low.indexOf("not found") >= 0 || low.indexOf("missing") >= 0 || low.indexOf("cannot open") >= 0 || low.indexOf("loading failed") >= 0 || low.indexOf("does not exist") >= 0)
            return Translation.tr("File not found");
        if (low.indexOf("permission") >= 0 || low.indexOf("denied") >= 0 || low.indexOf("eacces") >= 0)
            return Translation.tr("No permission to read this file");
        if (low.indexOf("format") >= 0 || low.indexOf("codec") >= 0 || low.indexOf("unsupported") >= 0 || low.indexOf("unrecognized") >= 0 || low.indexOf("invalid data") >= 0)
            return Translation.tr("Unsupported format");
        if (low.indexOf("network") >= 0 || low.indexOf("http") >= 0 || low.indexOf("connection") >= 0 || low.indexOf("timeout") >= 0 || low.indexOf("resolve") >= 0 || low.indexOf("host") >= 0)
            return Translation.tr("Network error");
        return Translation.tr("Could not play this video.");
    }

    // Delayed loading indicator (loaded only after 300 ms of loading/buffering)
    property real _loadingProgress: root.showLoading ? 1.0 : 0.0
    Behavior on _loadingProgress {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: root.showLoading ? VideoStyle.durationEnter : VideoStyle.durationExit
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.showLoading ? VideoStyle.curveEnter : VideoStyle.curveExit
        }
    }

    Loader {
        active: root.showLoading || root._loadingProgress > 0.01
        anchors.centerIn: parent
        opacity: root._loadingProgress
        scale: VideoStyle.reducedMotion ? 1.0 : (0.9 + 0.1 * root._loadingProgress)
        sourceComponent: Rectangle {
            width: 72
            height: 72
            radius: VideoStyle.pill(72)
            color: VideoStyle.colPill

            MaterialLoadingIndicator {
                anchors.centerIn: parent
                implicitSize: 48
                loading: true
            }
        }
    }

    // Error state
    Rectangle {
        visible: opacity > 0.01
        opacity: root.isError ? 1.0 : 0.0
        scale: VideoStyle.reducedMotion ? 1.0 : (root.isError ? 1.0 : 0.94)
        anchors.centerIn: parent
        width: Math.min(420, root.width - 32)
        height: errorCol.implicitHeight + 48
        radius: VideoStyle.radiusVeryLarge
        color: VideoStyle.colPill

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: root.isError ? VideoStyle.durationEnter : VideoStyle.durationExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.isError ? VideoStyle.curveEnter : VideoStyle.curveExit
            }
        }
        Behavior on scale {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: root.isError ? VideoStyle.durationEnter : VideoStyle.durationExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.isError ? VideoStyle.curveEnter : VideoStyle.curveExit
            }
        }

        ColumnLayout {
            id: errorCol
            anchors.centerIn: parent
            width: parent.width - 48
            spacing: 14

            MaterialShape {
                Layout.alignment: Qt.AlignHCenter
                implicitSize: 64
                shape: MaterialShape.Shape.SoftBurst
                color: VideoStyle.colErrorContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "error"
                    iconSize: 30
                    fill: 1
                    color: VideoStyle.colOnErrorContainer
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("Unable to play")
                font.family: VideoStyle.family
                font.pixelSize: 20
                font.variableAxes: VideoStyle.axesTitle
                color: VideoStyle.colText
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: root.errorText
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
            }

            StyledText {
                visible: root.rawErrorText.length > 0 && root.rawErrorText !== root.errorText
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideMiddle
                text: root.rawErrorText
                font.family: VideoStyle.family
                font.pixelSize: 11
                font.variableAxes: VideoStyle.axesText
                color: VideoStyle.colSubtext
                opacity: 0.78
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 6
                spacing: 8

                AbstractButton {
                    hoverEnabled: true
                    implicitHeight: 40
                    implicitWidth: retryText.implicitWidth + 28
                    onClicked: if (root.session) root.session.retry()
                    HoverHandler {
                        cursorShape: parent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: parent.down
                            ? VideoStyle.colPrimaryActive
                            : (parent.hovered ? VideoStyle.colPrimaryHover : VideoStyle.colPrimary)
                    }
                    contentItem: StyledText {
                        id: retryText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Try again")
                        font.family: VideoStyle.family
                        font.pixelSize: 13
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colOnPrimary
                    }
                }

                AbstractButton {
                    visible: VideoQueue.canNext
                    hoverEnabled: true
                    implicitHeight: 40
                    implicitWidth: nextText.implicitWidth + 24
                    onClicked: if (root.session) root.session.playNext()
                    HoverHandler {
                        cursorShape: parent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: parent.down
                            ? VideoStyle.colSecondaryContainerActive
                            : (parent.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer)
                    }
                    contentItem: StyledText {
                        id: nextText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Next")
                        font.family: VideoStyle.family
                        font.pixelSize: 13
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colOnSecondaryContainer
                    }
                }

                AbstractButton {
                    hoverEnabled: true
                    implicitHeight: 40
                    implicitWidth: backText.implicitWidth + 24
                    onClicked: root.backRequested()
                    HoverHandler {
                        cursorShape: parent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                    background: Rectangle {
                        radius: VideoStyle.pill(height)
                        color: parent.down
                            ? VideoStyle.colFieldHover
                            : (parent.hovered ? VideoStyle.colFieldHover : VideoStyle.colField)
                    }
                    contentItem: StyledText {
                        id: backText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Back to library")
                        font.family: VideoStyle.family
                        font.pixelSize: 13
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colText
                    }
                }
            }
        }
    }

    // Resume prompt pill (when resume === "ask"), placed below the OSD so it never overlaps dock or subtitles
    property real _resumeProgress: root.showResume ? 1.0 : 0.0
    Behavior on _resumeProgress {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: root.showResume ? VideoStyle.durationEnter : VideoStyle.durationExit
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.showResume ? VideoStyle.curveEnter : VideoStyle.curveExit
        }
    }

    Rectangle {
        visible: root._resumeProgress > 0.01
        opacity: root._resumeProgress
        transform: Translate {
            x: Math.round((1 - root._resumeProgress) * -28)
        }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: root.topClearance
        height: 48
        width: Math.min(root.width - 32, resumeRow.implicitWidth + 24)
        radius: VideoStyle.pill(height)
        color: VideoStyle.colPill

        RowLayout {
            id: resumeRow
            anchors.centerIn: parent
            spacing: 10

            MaterialSymbol {
                text: "history"
                iconSize: 20
                color: VideoStyle.colPrimary
            }

            StyledText {
                text: Translation.tr("Resume from %1?").arg(
                    VideoStyle.formatTime(root.session ? root.session.resumeAskPos : 0, root.session && root.session.duration >= 3600)
                )
                font.family: VideoStyle.family
                font.pixelSize: 13
                font.variableAxes: VideoStyle.axesText
                color: VideoStyle.colText
            }

            AbstractButton {
                hoverEnabled: true
                implicitHeight: 32
                implicitWidth: resBtnTxt.implicitWidth + 20
                onClicked: if (root.session) root.session.acceptResume()
                HoverHandler {
                    cursorShape: parent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
                background: Rectangle {
                    radius: VideoStyle.pill(height)
                    color: parent.hovered ? VideoStyle.colPrimaryHover : VideoStyle.colPrimary
                }
                contentItem: StyledText {
                    id: resBtnTxt
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Resume")
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colOnPrimary
                }
            }

            AbstractButton {
                hoverEnabled: true
                implicitHeight: 32
                implicitWidth: overBtnTxt.implicitWidth + 20
                onClicked: if (root.session) root.session.dismissResume()
                HoverHandler {
                    cursorShape: parent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
                background: Rectangle {
                    radius: VideoStyle.pill(height)
                    color: parent.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer
                }
                contentItem: StyledText {
                    id: overBtnTxt
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Start over")
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colOnSecondaryContainer
                }
            }
        }
    }

    // Up next countdown pill (5 s)
    property real _upNextProgress: root.showUpNext ? 1.0 : 0.0
    Behavior on _upNextProgress {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: root.showUpNext ? VideoStyle.durationEnter : VideoStyle.durationExit
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.showUpNext ? VideoStyle.curveEnter : VideoStyle.curveExit
        }
    }

    Rectangle {
        visible: root._upNextProgress > 0.01
        opacity: root._upNextProgress
        transform: Translate {
            x: Math.round((1 - root._upNextProgress) * 32)
        }
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.upNextClearance
        height: 60
        width: Math.min(380, root.width - 32)
        radius: VideoStyle.radiusLarge
        color: VideoStyle.colPill

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 10
            spacing: 10

            MaterialSymbol {
                text: "skip_next"
                iconSize: 22
                color: VideoStyle.colPrimary
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Up next in %1 s").arg(root.session ? root.session.upNextSeconds : 5)
                    font.family: VideoStyle.family
                    font.pixelSize: 11
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: (root.session && root.session.upNextItem) ? String(root.session.upNextItem.title || "") : ""
                    font.family: VideoStyle.family
                    font.pixelSize: 13
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colText
                }
            }

            AbstractButton {
                hoverEnabled: true
                implicitHeight: 34
                implicitWidth: playNowTxt.implicitWidth + 18
                onClicked: if (root.session) root.session.playNext()
                HoverHandler {
                    cursorShape: parent.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
                background: Rectangle {
                    radius: VideoStyle.pill(height)
                    color: parent.hovered ? VideoStyle.colPrimaryHover : VideoStyle.colPrimary
                }
                contentItem: StyledText {
                    id: playNowTxt
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Play")
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colOnPrimary
                }
            }

            VideoIconButton {
                size: 34
                iconName: "close"
                tooltipText: Translation.tr("Cancel")
                onClicked: if (root.session) root.session.cancelUpNext()
            }
        }
    }

    // Drag-and-drop indicator pills (no full-screen scrim over video)
    Rectangle {
        readonly property bool shown: root.dropActive && !root.dropIsSubtitle
        visible: opacity > 0.01
        opacity: shown ? 1.0 : 0.0
        scale: VideoStyle.reducedMotion ? 1.0 : (shown ? 1.0 : 0.92)
        anchors.centerIn: parent
        height: 52
        width: dropRow.implicitWidth + 32
        radius: VideoStyle.pill(height)
        color: VideoStyle.colPill

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on scale {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationSmall
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }

        Row {
            id: dropRow
            anchors.centerIn: parent
            spacing: 10

            MaterialSymbol {
                text: root.dropEnqueueSide ? "playlist_add" : "play_arrow"
                iconSize: 22
                color: VideoStyle.colPrimary
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.dropEnqueueSide ? Translation.tr("Add to queue") : Translation.tr("Play now")
                font.family: VideoStyle.family
                font.pixelSize: 15
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
            }
        }
    }

    Rectangle {
        readonly property bool shown: root.dropActive && root.dropIsSubtitle
        visible: opacity > 0.01
        opacity: shown ? 1.0 : 0.0
        scale: VideoStyle.reducedMotion ? 1.0 : (shown ? 1.0 : 0.92)
        anchors.centerIn: parent
        height: 52
        width: subDropRow.implicitWidth + 32
        radius: VideoStyle.pill(height)
        color: VideoStyle.colPill

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on scale {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationSmall
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }

        Row {
            id: subDropRow
            anchors.centerIn: parent
            spacing: 10

            MaterialSymbol {
                text: "subtitles"
                iconSize: 22
                color: VideoStyle.colPrimary
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("Load subtitle")
                font.family: VideoStyle.family
                font.pixelSize: 15
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
            }
        }
    }
}
