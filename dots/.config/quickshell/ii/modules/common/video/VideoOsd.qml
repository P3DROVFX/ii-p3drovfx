pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common.widgets

Item {
    id: root

    property string iconName: ""
    property string text: ""
    property real level: -1 // 0..1 when shown, <0 hides the level bar
    property bool showing: false

    enabled: false
    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight
    opacity: root.showing ? 1.0 : 0.0
    scale: VideoStyle.reducedMotion ? 1.0 : (root.showing ? 1.0 : 0.9)
    visible: opacity > 0.01

    Behavior on opacity {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationFast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.showing ? VideoStyle.curveEnter : VideoStyle.curveExit
        }
    }
    Behavior on scale {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationSmall
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.showing ? VideoStyle.curveSmall : VideoStyle.curveExit
        }
    }

    function show(icon: string, label: string, lvl: real): void {
        root.iconName = icon;
        root.text = label;
        root.level = (lvl !== undefined && isFinite(lvl)) ? lvl : -1;
        root.showing = true;
        hideTimer.restart();
    }

    Timer {
        id: hideTimer
        interval: 900
        repeat: false
        onTriggered: root.showing = false
    }

    Rectangle {
        id: pill
        anchors.centerIn: parent
        implicitWidth: row.implicitWidth + 28
        implicitHeight: 56
        radius: VideoStyle.pill(implicitHeight)
        color: VideoStyle.colPill

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 12

            MaterialShape {
                anchors.verticalCenter: parent.verticalCenter
                implicitSize: 34
                shape: MaterialShape.Shape.Cookie9Sided
                color: VideoStyle.colPrimaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.iconName
                    iconSize: 20
                    fill: 1
                    color: VideoStyle.colOnPrimaryContainer
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                StyledText {
                    text: root.text
                    font.family: VideoStyle.family
                    font.pixelSize: 22
                    font.variableAxes: VideoStyle.axesDigits
                    color: VideoStyle.colText
                }

                Rectangle {
                    visible: root.level >= 0
                    width: 112
                    height: 5
                    radius: 2.5
                    color: VideoStyle.colTrack

                    Rectangle {
                        width: Math.max(0, Math.min(1, root.level)) * parent.width
                        height: parent.height
                        radius: 2.5
                        color: root.level > 1.0 ? VideoStyle.colTertiary : VideoStyle.colPrimary
                    }
                }
            }
        }
    }
}
