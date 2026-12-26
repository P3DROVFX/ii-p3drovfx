pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root

    property string iconName: ""
    property var iconShape: MaterialShape.Shape.Cookie6Sided
    property string label: ""
    property real from: 0
    property real to: 100
    property real stepSize: 1
    property real value: 0
    property real defaultValue: 0
    property string valueText: String(Math.round(value))
    property bool bipolar: root.from < 0 && root.to > 0

    signal valueEdited(real val)
    signal resetRequested()

    readonly property bool isModified: Math.abs(root.value - root.defaultValue) > 0.001

    implicitHeight: 92
    radius: VideoStyle.radiusSmall
    color: VideoStyle.colField

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onDoubleClicked: root.resetRequested()
        onPressed: mouse => mouse.accepted = false
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 10
        anchors.bottomMargin: 8
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MaterialShape {
                visible: root.iconName.length > 0
                implicitSize: 28
                shape: root.iconShape
                color: VideoStyle.colPrimaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.iconName
                    iconSize: 16
                    color: VideoStyle.colOnPrimaryContainer
                }
            }

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.label
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
            }

            StyledText {
                text: root.valueText
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesDigits
                color: VideoStyle.colSubtext
            }

            VideoIconButton {
                visible: opacity > 0.01
                opacity: root.isModified ? 1.0 : 0.0
                scale: VideoStyle.reducedMotion ? 1.0 : (root.isModified ? 1.0 : 0.7)
                Layout.preferredWidth: root.isModified ? 26 : 0
                size: 26
                iconSize: 16
                iconName: "restart_alt"
                tooltipText: Translation.tr("Reset")
                onClicked: root.resetRequested()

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
                Behavior on Layout.preferredWidth {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
            }
        }

        StyledSlider {
            id: slider
            Layout.fillWidth: true
            implicitHeight: 34
            configuration: StyledSlider.Configuration.S
            from: root.from
            to: root.to
            stepSize: root.stepSize
            snapMode: Slider.NoSnap
            stopIndicatorValues: root.bipolar ? [0] : []
            usePercentTooltip: false
            tooltipContent: root.valueText

            Accessible.role: Accessible.Slider
            Accessible.name: root.label

            Binding {
                target: slider
                property: "value"
                value: root.value
                when: !slider.pressed
            }

            onMoved: root.valueEdited(slider.value)
        }
    }
}
