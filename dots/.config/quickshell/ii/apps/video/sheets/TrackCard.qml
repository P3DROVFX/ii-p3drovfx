pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets

AbstractButton {
    id: root

    property string langCode: ""
    property string titleText: ""
    property string subtitleText: ""
    property var badges: []
    property string fallbackIcon: "audiotrack"
    property bool isOff: false
    property bool selected: false
    property bool isFirst: false
    property bool isLast: false
    property bool playEntrance: false
    property int enterDelay: 0

    property bool _ready: false
    property real _enterOpacity: (playEntrance && !VideoStyle.reducedMotion) ? 0.0 : 1.0
    property real _enterY: (playEntrance && !VideoStyle.reducedMotion) ? 10 : 0
    property real _shapeScale: 1.0

    opacity: root._enterOpacity
    transform: Translate {
        y: root._enterY
    }

    Component.onCompleted: {
        Qt.callLater(() => { root._ready = true; });
        if (root.playEntrance && !VideoStyle.reducedMotion)
            enterAnim.start();
    }

    onSelectedChanged: {
        if (!root._ready || VideoStyle.reducedMotion)
            return;
        shapePopAnim.restart();
    }

    SequentialAnimation {
        id: enterAnim
        PauseAnimation { duration: Math.max(0, root.enterDelay) }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_enterOpacity"
                to: 1.0
                duration: VideoStyle.durationEnter
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveEnter
            }
            NumberAnimation {
                target: root
                property: "_enterY"
                to: 0
                duration: VideoStyle.durationEnter
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveEnter
            }
        }
    }

    SequentialAnimation {
        id: shapePopAnim
        NumberAnimation {
            target: root
            property: "_shapeScale"
            from: 0.86
            to: 1.0
            duration: VideoStyle.durationSmall
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveSmall
        }
    }

    readonly property real outerR: VideoStyle.roundingScale === 0 ? 0 : Math.min(VideoStyle.radiusLarge, 20)
    readonly property real innerR: VideoStyle.roundingScale === 0 ? 0 : 6
    readonly property real selectedR: VideoStyle.roundingScale === 0 ? 0 : Math.min(VideoStyle.radiusVeryLarge, 24)
    readonly property real targetTopR: root.selected ? root.selectedR : (root.isFirst ? root.outerR : root.innerR)
    readonly property real targetBottomR: root.selected ? root.selectedR : (root.isLast ? root.outerR : root.innerR)

    readonly property color fgColor: root.selected ? VideoStyle.colOnPrimary : VideoStyle.colText
    readonly property color subColor: root.selected ? VideoStyle.alpha(VideoStyle.colOnPrimary, 0.86) : VideoStyle.colSubtext

    implicitHeight: Math.max(root.isOff ? 52 : 68, contentRow.implicitHeight + (root.isOff ? 14 : 20))
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    padding: 0

    Accessible.role: Accessible.RadioButton
    Accessible.name: root.titleText + (root.subtitleText ? (", " + root.subtitleText) : "")
    Accessible.checked: root.selected

    HoverHandler {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    background: Rectangle {
        id: bgRect
        color: root.selected ? VideoStyle.colPrimary : VideoStyle.colField
        topLeftRadius: root.targetTopR
        topRightRadius: root.targetTopR
        bottomLeftRadius: root.targetBottomR
        bottomRightRadius: root.targetBottomR

        Behavior on color {
            enabled: !VideoStyle.reducedMotion
            ColorAnimation {
                duration: VideoStyle.durationFast
                easing.type: VideoStyle.motionFast.type
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on topLeftRadius {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: VideoStyle.motionFast.type
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on topRightRadius {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: VideoStyle.motionFast.type
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on bottomLeftRadius {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: VideoStyle.motionFast.type
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on bottomRightRadius {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: VideoStyle.motionFast.type
                easing.bezierCurve: VideoStyle.curveFast
            }
        }

        // State layer for hover, press, and keyboard focus (no border, no ring)
        Rectangle {
            anchors.fill: parent
            topLeftRadius: bgRect.topLeftRadius
            topRightRadius: bgRect.topRightRadius
            bottomLeftRadius: bgRect.bottomLeftRadius
            bottomRightRadius: bgRect.bottomRightRadius
            color: root.fgColor
            opacity: root.down ? 0.14 : (root.activeFocus ? 0.12 : (root.hovered ? 0.08 : 0))

            Behavior on opacity {
                enabled: !VideoStyle.reducedMotion
                NumberAnimation { duration: VideoStyle.durationFast }
            }
        }
    }

    contentItem: RowLayout {
        id: contentRow
        anchors.fill: parent
        anchors.leftMargin: root.isOff ? 12 : 12
        anchors.rightMargin: 14
        spacing: 12

        MaterialShape {
            Layout.alignment: Qt.AlignVCenter
            implicitSize: root.isOff ? 36 : 46
            scale: root._shapeScale
            shape: root.selected
                ? (root.isOff ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.Sunny)
                : (root.isOff ? MaterialShape.Shape.Circle : MaterialShape.Shape.Cookie7Sided)
            color: root.selected ? VideoStyle.colOnPrimary : VideoStyle.colPrimaryContainer

            Behavior on color {
                enabled: root._ready && !VideoStyle.reducedMotion
                ColorAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }

            StyledText {
                visible: !root.isOff && root.langCode.length > 0
                anchors.centerIn: parent
                text: root.langCode
                font.family: Appearance.font.family.title
                font.pixelSize: 15
                font.variableAxes: VideoStyle.axesTitle
                color: root.selected ? VideoStyle.colPrimary : VideoStyle.colOnPrimaryContainer
            }

            MaterialSymbol {
                visible: root.isOff || root.langCode.length === 0
                anchors.centerIn: parent
                text: root.fallbackIcon
                iconSize: root.isOff ? 18 : 22
                fill: root.selected ? 1 : 0
                color: root.selected ? VideoStyle.colPrimary : VideoStyle.colOnPrimaryContainer
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignVCenter
            spacing: 3

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.titleText
                font.family: VideoStyle.family
                font.pixelSize: root.isOff ? 14 : 16
                font.variableAxes: VideoStyle.axesStrong
                color: root.fgColor
            }

            StyledText {
                visible: root.subtitleText.length > 0
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.subtitleText
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesText
                color: root.subColor
            }

            Flow {
                visible: root.badges && root.badges.length > 0
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: root.badges || []

                    Rectangle {
                        id: badgePill
                        required property string modelData
                        height: 18
                        width: badgeText.implicitWidth + 10
                        radius: VideoStyle.pill(height)
                        color: root.selected
                            ? VideoStyle.alpha(VideoStyle.colOnPrimary, 0.2)
                            : VideoStyle.colSecondaryContainer

                        StyledText {
                            id: badgeText
                            anchors.centerIn: parent
                            text: badgePill.modelData
                            font.family: VideoStyle.family
                            font.pixelSize: 10
                            font.variableAxes: VideoStyle.axesStrong
                            color: root.selected ? VideoStyle.colOnPrimary : VideoStyle.colOnSecondaryContainer
                        }
                    }
                }
            }
        }

        MaterialSymbol {
            visible: opacity > 0.01
            opacity: root.selected ? 1.0 : 0.0
            scale: VideoStyle.reducedMotion ? 1.0 : (root.selected ? 1.0 : 0.5)
            Layout.alignment: Qt.AlignVCenter
            text: "check"
            iconSize: 22
            fill: 1
            color: VideoStyle.colOnPrimary

            Behavior on opacity {
                enabled: root._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.selected ? VideoStyle.curveEnter : VideoStyle.curveExit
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
        }
    }
}
