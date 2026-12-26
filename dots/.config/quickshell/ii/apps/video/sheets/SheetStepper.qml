pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root

    property string iconName: ""
    property var iconShape: MaterialShape.Shape.Cookie4Sided
    property string label: ""
    property real value: 0
    property real step: 0.1
    property real defaultValue: 0
    property string suffix: " s"

    signal valueEdited(real val)
    signal resetRequested()

    implicitHeight: 54
    radius: VideoStyle.radiusSmall
    color: VideoStyle.colField

    readonly property string formattedValue: {
        const rounded = Math.round(root.value * 100) / 100;
        const prefix = rounded > 0 && root.defaultValue === 0 ? "+" : "";
        return prefix + rounded.toFixed(1) + root.suffix;
    }

    property bool _ready: false
    property real _prevValue: value
    property string _shownValue: formattedValue
    property real _valOpacity: 1.0
    property real _valShiftY: 0.0
    property real _rollDir: 1.0

    Component.onCompleted: Qt.callLater(() => { root._ready = true; })
    onValueChanged: {
        const dir = root.value >= root._prevValue ? 1.0 : -1.0;
        root._prevValue = root.value;
        if (!root._ready || VideoStyle.reducedMotion) {
            rollAnim.stop();
            root._shownValue = root.formattedValue;
            root._valOpacity = 1.0;
            root._valShiftY = 0.0;
            return;
        }
        root._rollDir = dir;
        rollAnim.restart();
    }

    SequentialAnimation {
        id: rollAnim
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_valOpacity"
                to: 0.0
                duration: Math.max(0, Math.round(VideoStyle.durationFast * 0.4))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
            NumberAnimation {
                target: root
                property: "_valShiftY"
                to: -root._rollDir * 6
                duration: Math.max(0, Math.round(VideoStyle.durationFast * 0.4))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveExit
            }
        }
        ScriptAction {
            script: {
                root._shownValue = root.formattedValue;
                root._valShiftY = root._rollDir * 6;
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "_valOpacity"
                to: 1.0
                duration: Math.max(0, Math.round(VideoStyle.durationSmall * 0.65))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveEnter
            }
            NumberAnimation {
                target: root
                property: "_valShiftY"
                to: 0.0
                duration: Math.max(0, Math.round(VideoStyle.durationSmall * 0.65))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 8
        spacing: 8

        MaterialShape {
            visible: root.iconName.length > 0
            implicitSize: 32
            shape: root.iconShape
            color: VideoStyle.colPrimaryContainer

            MaterialSymbol {
                anchors.centerIn: parent
                text: root.iconName
                iconSize: 17
                color: VideoStyle.colOnPrimaryContainer
            }
        }

        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: root.label
            font.family: VideoStyle.family
            font.pixelSize: 13
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colText
        }

        VideoIconButton {
            size: 32
            iconSize: 18
            iconName: "remove"
            kind: "tonal"
            tooltipText: Translation.tr("Decrease")
            onClicked: root.valueEdited(Math.round((root.value - root.step) * 100) / 100)
        }

        StyledText {
            Layout.minimumWidth: 48
            horizontalAlignment: Text.AlignHCenter
            text: root._shownValue
            opacity: root._valOpacity
            transform: Translate { y: root._valShiftY }
            font.family: VideoStyle.family
            font.pixelSize: 14
            font.variableAxes: VideoStyle.axesDigits
            color: VideoStyle.colText
        }

        VideoIconButton {
            size: 32
            iconSize: 18
            iconName: "add"
            kind: "tonal"
            tooltipText: Translation.tr("Increase")
            onClicked: root.valueEdited(Math.round((root.value + root.step) * 100) / 100)
        }

        VideoIconButton {
            readonly property bool modified: Math.abs(root.value - root.defaultValue) > 0.001
            visible: opacity > 0.01
            opacity: modified ? 1.0 : 0.0
            scale: VideoStyle.reducedMotion ? 1.0 : (modified ? 1.0 : 0.7)
            Layout.preferredWidth: modified ? 30 : 0
            size: 30
            iconSize: 16
            iconName: "restart_alt"
            tooltipText: Translation.tr("Reset")
            onClicked: root.resetRequested()

            Behavior on opacity {
                enabled: root._ready && !VideoStyle.reducedMotion
                NumberAnimation {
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
            Behavior on Layout.preferredWidth {
                enabled: root._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }
        }
    }
}
