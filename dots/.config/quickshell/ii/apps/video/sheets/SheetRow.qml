pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets

AbstractButton {
    id: root

    property string iconName: ""
    property var iconShape: MaterialShape.Shape.Cookie7Sided
    property string caption: ""
    property string valueText: ""
    property string subText: ""
    property bool selected: false
    property bool showIcon: iconName.length > 0
    property bool clickable: false
    property bool wrapValue: false
    property int elideMode: Text.ElideRight

    implicitHeight: Math.max(subText.length > 0 ? 60 : 52, textCol.implicitHeight + 20)
    hoverEnabled: root.clickable
    focusPolicy: root.clickable ? Qt.TabFocus : Qt.NoFocus

    HoverHandler {
        enabled: root.clickable
        cursorShape: (root.clickable && root.enabled) ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    readonly property color bgColor: root.selected
        ? (root.down ? VideoStyle.colSecondaryContainerActive : (root.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer))
        : (root.clickable && root.hovered ? VideoStyle.colFieldHover : VideoStyle.colField)
    readonly property color fgColor: root.selected ? VideoStyle.colOnSecondaryContainer : VideoStyle.colText
    readonly property color subColor: root.selected ? VideoStyle.colOnSecondaryContainer : VideoStyle.colSubtext

    background: Rectangle {
        radius: VideoStyle.radiusSmall
        color: root.bgColor
    }

    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 10

        MaterialShape {
            visible: root.showIcon
            implicitSize: 34
            shape: root.iconShape
            color: root.selected ? VideoStyle.colPrimary : VideoStyle.colPrimaryContainer

            MaterialSymbol {
                anchors.centerIn: parent
                text: root.iconName
                iconSize: 18
                fill: root.selected ? 1 : 0
                color: root.selected ? VideoStyle.colOnPrimary : VideoStyle.colOnPrimaryContainer
            }
        }

        ColumnLayout {
            id: textCol
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 1

            StyledText {
                visible: root.caption.length > 0
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.caption
                font.family: VideoStyle.family
                font.pixelSize: 11
                font.variableAxes: VideoStyle.axesStrong
                color: root.subColor
            }

            StyledText {
                visible: root.valueText.length > 0
                Layout.fillWidth: true
                wrapMode: root.wrapValue ? Text.WordWrap : Text.NoWrap
                maximumLineCount: root.wrapValue ? 2 : 1
                elide: root.elideMode
                text: root.valueText
                font.family: VideoStyle.family
                font.pixelSize: 13
                font.variableAxes: VideoStyle.axesStrong
                color: root.fgColor
            }

            StyledText {
                visible: root.subText.length > 0
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.subText
                font.family: VideoStyle.family
                font.pixelSize: 11
                font.variableAxes: VideoStyle.axesText
                color: root.subColor
                opacity: 0.85
            }
        }
    }
}
