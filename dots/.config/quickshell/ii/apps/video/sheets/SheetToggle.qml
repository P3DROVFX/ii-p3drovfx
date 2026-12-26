pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets

AbstractButton {
    id: root

    property string iconName: ""
    property var iconShape: MaterialShape.Shape.Cookie9Sided
    property string label: ""
    property string description: ""
    property bool active: false

    signal valueToggled(bool value)

    implicitHeight: Math.max(description.length > 0 ? 60 : 52, textCol.implicitHeight + 20)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    onClicked: root.valueToggled(!root.active)

    HoverHandler {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    background: Rectangle {
        radius: VideoStyle.radiusSmall
        color: root.active
            ? (root.down ? VideoStyle.colSecondaryContainerActive : (root.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer))
            : (root.hovered ? VideoStyle.colFieldHover : VideoStyle.colField)
        scale: VideoStyle.reducedMotion ? 1.0 : (root.down ? 0.98 : 1.0)

        Behavior on color {
            enabled: !VideoStyle.reducedMotion
            ColorAnimation {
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
    }

    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 10

        MaterialShape {
            visible: root.iconName.length > 0
            implicitSize: 34
            shape: root.active ? MaterialShape.Shape.Sunny : root.iconShape
            color: root.active ? VideoStyle.colTertiaryContainer : VideoStyle.colPrimaryContainer

            Behavior on color {
                enabled: !VideoStyle.reducedMotion
                ColorAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }

            MaterialSymbol {
                anchors.centerIn: parent
                text: root.iconName
                iconSize: 18
                fill: root.active ? 1 : 0
                color: root.active ? VideoStyle.colOnTertiaryContainer : VideoStyle.colOnPrimaryContainer

                Behavior on fill {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
            }
        }

        ColumnLayout {
            id: textCol
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 1

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.label
                font.family: VideoStyle.family
                font.pixelSize: 13
                font.variableAxes: VideoStyle.axesStrong
                color: root.active ? VideoStyle.colOnSecondaryContainer : VideoStyle.colText
            }

            StyledText {
                visible: root.description.length > 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: root.description
                font.family: VideoStyle.family
                font.pixelSize: 11
                font.variableAxes: VideoStyle.axesText
                color: root.active ? VideoStyle.colOnSecondaryContainer : VideoStyle.colSubtext
                opacity: 0.85
            }
        }

        StyledSwitch {
            id: sw
            Layout.alignment: Qt.AlignVCenter
            focusPolicy: Qt.NoFocus
            activeColor: VideoStyle.colPrimary
            inactiveColor: VideoStyle.mix(VideoStyle.colSubtext, VideoStyle.colField, 0.25)
            activeThumbColor: VideoStyle.colOnPrimary
            inactiveThumbColor: VideoStyle.colSubtext

            Binding {
                target: sw
                property: "checked"
                value: root.active
            }

            onToggled: root.valueToggled(sw.checked)
        }
    }
}
