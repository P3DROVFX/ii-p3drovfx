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
        const prefix = rounded > 0 ? "+" : "";
        return prefix + rounded.toFixed(1) + root.suffix;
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
            text: root.formattedValue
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
            visible: Math.abs(root.value - root.defaultValue) > 0.001
            size: 30
            iconSize: 16
            iconName: "restart_alt"
            tooltipText: Translation.tr("Reset")
            onClicked: root.resetRequested()
        }
    }
}
