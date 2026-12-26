pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root

    property bool open: false
    property bool contentActive: open
    property string sheetName: ""
    property var session: null
    readonly property bool bodyLoaded: bodyLoader.item !== null

    signal closeRequested()
    signal tabSelected(string name)

    readonly property var tabs: [
        { id: "queue", icon: "queue_music", label: Translation.tr("Queue") },
        { id: "subtitles", icon: "subtitles", label: Translation.tr("Subtitles") },
        { id: "audio", icon: "audiotrack", label: Translation.tr("Audio") },
        { id: "picture", icon: "tune", label: Translation.tr("Picture") },
        { id: "playback", icon: "speed", label: Translation.tr("Playback") },
        { id: "info", icon: "info", label: Translation.tr("Info") }
    ]

    function _titleFor(name: string): string {
        if (name === "shortcuts")
            return Translation.tr("Keyboard shortcuts");
        for (let i = 0; i < root.tabs.length; i++) {
            if (root.tabs[i].id === name)
                return root.tabs[i].label;
        }
        return Translation.tr("Controls");
    }

    readonly property string titleText: root._titleFor(root.sheetName)

    function _tabIndex(name: string): int {
        for (let i = 0; i < root.tabs.length; i++) {
            if (root.tabs[i].id === name)
                return i;
        }
        return -1;
    }

    property bool _ready: false
    property string _displaySheet: ""
    property string _displayTitle: ""
    property string _pendingSheet: ""
    property real _dir: 1
    property real _bodyOpacity: 1.0
    property real _bodyShiftX: 0.0
    property real _titleOpacity: 1.0
    property string _cachedUrl: ""

    function _urlFor(name: string): string {
        const map = {
            queue: "QueueSheet.qml",
            subtitles: "SubtitlesSheet.qml",
            audio: "AudioSheet.qml",
            picture: "PictureSheet.qml",
            playback: "PlaybackSheet.qml",
            info: "InfoSheet.qml",
            shortcuts: "ShortcutsSheet.qml"
        };
        return map[name] ? Qt.resolvedUrl(map[name]) : "";
    }

    readonly property string bodyUrl: {
        if (!root._displaySheet)
            return root.contentActive ? root._cachedUrl : "";
        return root._urlFor(root._displaySheet);
    }

    Component.onCompleted: {
        if (root.sheetName) {
            root._displaySheet = root.sheetName;
            root._displayTitle = root._titleFor(root.sheetName);
            root._cachedUrl = root._urlFor(root.sheetName);
        }
        Qt.callLater(() => { root._ready = true; });
    }

    onBodyUrlChanged: {
        if (root._displaySheet && root.bodyUrl)
            root._cachedUrl = root.bodyUrl;
    }

    onSheetNameChanged: {
        if (!root.sheetName) {
            tabExitAnim.stop();
            tabEnterAnim.stop();
            titleFadeAnim.stop();
            root._pendingSheet = "";
            return;
        }
        if (!root._ready || !root.contentActive || VideoStyle.reducedMotion) {
            tabExitAnim.stop();
            tabEnterAnim.stop();
            titleFadeAnim.stop();
            root._pendingSheet = "";
            root._displaySheet = root.sheetName;
            root._displayTitle = root._titleFor(root.sheetName);
            root._bodyOpacity = 1.0;
            root._bodyShiftX = 0.0;
            root._titleOpacity = 1.0;
            return;
        }
        if (!root._displaySheet) {
            root._displaySheet = root.sheetName;
            root._displayTitle = root._titleFor(root.sheetName);
            root._bodyOpacity = 0.0;
            root._bodyShiftX = VideoStyle.pageShift;
            root._titleOpacity = 1.0;
            tabEnterAnim.restart();
            return;
        }
        if (root.sheetName === root._displaySheet) {
            root._pendingSheet = "";
            tabExitAnim.stop();
            if (root._bodyOpacity < 0.999 || Math.abs(root._bodyShiftX) > 0.1)
                tabEnterAnim.restart();
            return;
        }
        const fromIdx = root._tabIndex(root._displaySheet);
        const toIdx = root._tabIndex(root.sheetName);
        root._dir = (fromIdx >= 0 && toIdx >= 0 && toIdx < fromIdx) ? -1 : 1;
        root._pendingSheet = root.sheetName;
        tabEnterAnim.stop();
        tabExitAnim.restart();
        titleFadeAnim.restart();
    }

    onContentActiveChanged: {
        if (!root.contentActive) {
            tabExitAnim.stop();
            tabEnterAnim.stop();
            titleFadeAnim.stop();
            root._pendingSheet = "";
            root._cachedUrl = "";
            root._displaySheet = "";
            root._displayTitle = "";
        } else if (root.sheetName && !root._displaySheet) {
            root._displaySheet = root.sheetName;
            root._displayTitle = root._titleFor(root.sheetName);
            if (!VideoStyle.reducedMotion && root._ready) {
                root._bodyOpacity = 0.0;
                root._bodyShiftX = VideoStyle.pageShift;
                tabEnterAnim.restart();
            } else {
                root._bodyOpacity = 1.0;
                root._bodyShiftX = 0.0;
            }
        }
    }

    ParallelAnimation {
        id: tabExitAnim
        NumberAnimation {
            target: root
            property: "_bodyOpacity"
            to: 0.0
            duration: Math.max(0, Math.round(VideoStyle.durationExit / 2))
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveExit
        }
        NumberAnimation {
            target: root
            property: "_bodyShiftX"
            to: -root._dir * VideoStyle.pageShift
            duration: Math.max(0, Math.round(VideoStyle.durationExit / 2))
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveExit
        }
        onFinished: {
            const target = root._pendingSheet || root.sheetName;
            root._pendingSheet = "";
            if (!target)
                return;
            root._displaySheet = target;
            root._displayTitle = root._titleFor(target);
            root._bodyShiftX = root._dir * VideoStyle.pageShift;
            root._bodyOpacity = 0.0;
            if (VideoStyle.reducedMotion) {
                root._bodyShiftX = 0.0;
                root._bodyOpacity = 1.0;
                return;
            }
            tabEnterAnim.restart();
        }
    }

    ParallelAnimation {
        id: tabEnterAnim
        NumberAnimation {
            target: root
            property: "_bodyOpacity"
            to: 1.0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        NumberAnimation {
            target: root
            property: "_bodyShiftX"
            to: 0.0
            duration: VideoStyle.durationEnter
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
        onFinished: {
            if (root.sheetName && root.sheetName !== root._displaySheet) {
                const fromIdx = root._tabIndex(root._displaySheet);
                const toIdx = root._tabIndex(root.sheetName);
                root._dir = (fromIdx >= 0 && toIdx >= 0 && toIdx < fromIdx) ? -1 : 1;
                root._pendingSheet = root.sheetName;
                tabExitAnim.restart();
                titleFadeAnim.restart();
            }
        }
    }

    SequentialAnimation {
        id: titleFadeAnim
        NumberAnimation {
            target: root
            property: "_titleOpacity"
            to: 0.0
            duration: Math.max(0, Math.round(VideoStyle.durationExit / 2))
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveExit
        }
        ScriptAction {
            script: root._displayTitle = root.titleText
        }
        NumberAnimation {
            target: root
            property: "_titleOpacity"
            to: 1.0
            duration: VideoStyle.durationFast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
    }

    radius: VideoStyle.radiusVeryLarge
    color: VideoStyle.colPill
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.topMargin: 16
        anchors.bottomMargin: 0
        spacing: 12

        // Header: title + close
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root._displayTitle
                opacity: root._titleOpacity
                font.family: VideoStyle.family
                font.pixelSize: 20
                font.variableAxes: VideoStyle.axesTitle
                color: VideoStyle.colText
            }

            VideoIconButton {
                size: 36
                iconSize: 20
                iconName: "close"
                tooltipText: Translation.tr("Close (Esc)")
                onClicked: root.closeRequested()
            }
        }

        // Connected tab icon group (hidden on ShortcutsSheet)
        RowLayout {
            visible: root.sheetName !== "shortcuts"
            Layout.fillWidth: true
            spacing: 3

            Repeater {
                model: root.tabs

                AbstractButton {
                    id: tabBtn
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: root.sheetName === modelData.id
                    Layout.fillWidth: true
                    Layout.minimumWidth: isCurrent ? Math.min(130, tabRow.implicitWidth + 16) : 28
                    Layout.preferredWidth: isCurrent ? (tabRow.implicitWidth + 20) : 34
                    implicitHeight: 36
                    hoverEnabled: true
                    clip: true
                    padding: 0
                    onClicked: root.tabSelected(modelData.id)

                    Behavior on Layout.preferredWidth {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }

                    HoverHandler {
                        cursorShape: tabBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }

                    background: Rectangle {
                        readonly property bool isFirst: tabBtn.index === 0
                        readonly property bool isLast: tabBtn.index === root.tabs.length - 1
                        readonly property real outerR: VideoStyle.pill(height)
                        readonly property real innerR: VideoStyle.roundingScale === 0 ? 0 : 6
                        topLeftRadius: tabBtn.isCurrent || isFirst ? outerR : innerR
                        bottomLeftRadius: tabBtn.isCurrent || isFirst ? outerR : innerR
                        topRightRadius: tabBtn.isCurrent || isLast ? outerR : innerR
                        bottomRightRadius: tabBtn.isCurrent || isLast ? outerR : innerR
                        color: tabBtn.isCurrent
                            ? VideoStyle.colPrimary
                            : (tabBtn.down ? VideoStyle.colFieldHover : (tabBtn.hovered ? VideoStyle.colFieldHover : VideoStyle.colField))
                        scale: VideoStyle.reducedMotion ? 1.0 : (tabBtn.down ? 0.96 : 1.0)

                        Behavior on color {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            ColorAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                        Behavior on topLeftRadius {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                        Behavior on bottomLeftRadius {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                        Behavior on topRightRadius {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                        Behavior on bottomRightRadius {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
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
                    }

                    contentItem: Item {
                        anchors.fill: parent

                        Row {
                            id: tabRow
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, Math.max(0, parent.width - 12))
                            spacing: 6

                            MaterialSymbol {
                                id: tabIcon
                                anchors.verticalCenter: parent.verticalCenter
                                text: tabBtn.modelData.icon
                                iconSize: 18
                                fill: tabBtn.isCurrent ? 1 : 0
                                color: tabBtn.isCurrent ? VideoStyle.colOnPrimary : VideoStyle.colText

                                Behavior on fill {
                                    enabled: root._ready && !VideoStyle.reducedMotion
                                    NumberAnimation {
                                        duration: VideoStyle.durationDefault
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: VideoStyle.curveDefault
                                    }
                                }
                                Behavior on color {
                                    enabled: root._ready && !VideoStyle.reducedMotion
                                    ColorAnimation {
                                        duration: VideoStyle.durationDefault
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: VideoStyle.curveDefault
                                    }
                                }
                            }

                            StyledText {
                                visible: tabBtn.isCurrent
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, Math.max(0, tabRow.width - tabIcon.width - tabRow.spacing))
                                elide: Text.ElideRight
                                text: tabBtn.modelData.label
                                font.family: VideoStyle.family
                                font.pixelSize: 12
                                font.variableAxes: VideoStyle.axesStrong
                                color: VideoStyle.colOnPrimary
                            }
                        }
                    }
                }
            }
        }

        // Scrollable sheet body inside an inset rounded viewport mask; loaded lazily and destroyed on close
        ClippingRectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.bottomMargin: 16
            visible: bodyLoader.active
            color: "transparent"
            radius: VideoStyle.roundingScale === 0 ? 0 : Math.min(VideoStyle.radiusSmall, 12)

            Loader {
                id: bodyLoader
                anchors.fill: parent
                active: root.contentActive && root.bodyUrl.length > 0
                source: active ? root.bodyUrl : ""
                opacity: root._bodyOpacity
                transform: Translate {
                    x: root._bodyShiftX
                }
                onLoaded: {
                    if (item && "session" in item)
                        item.session = root.session;
                }
                Connections {
                    target: root
                    function onSessionChanged() {
                        if (bodyLoader.item && "session" in bodyLoader.item)
                            bodyLoader.item.session = root.session;
                    }
                }
            }
        }
    }
}
