pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets

Rectangle {
    id: root

    property string title: ""
    property string description: ""
    property bool first: false
    property bool last: false
    default property alias control: controlSlot.data

    readonly property real outerR: VideoStyle.roundingScale === 0 ? 0 : VideoStyle.radiusLarge
    readonly property real innerR: VideoStyle.roundingScale === 0 ? 0 : 6
    readonly property bool compactStack: root.width > 0 && root.width < 430 && controlSlot.implicitWidth > 140

    width: parent ? parent.width : 300
    height: Math.max(54, contentItem.implicitHeight + 20)
    implicitHeight: height
    topLeftRadius: root.first ? root.outerR : root.innerR
    topRightRadius: root.first ? root.outerR : root.innerR
    bottomLeftRadius: root.last ? root.outerR : root.innerR
    bottomRightRadius: root.last ? root.outerR : root.innerR
    color: Appearance.colors.colLayer2

    GridLayout {
        id: contentItem
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 16
        anchors.rightMargin: 14
        columns: root.compactStack ? 1 : 2
        columnSpacing: 12
        rowSpacing: 8

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.title
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
                wrapMode: Text.WordWrap
            }

            StyledText {
                visible: root.description.length > 0
                Layout.fillWidth: true
                text: root.description
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesText
                color: VideoStyle.colSubtext
                wrapMode: Text.WordWrap
            }
        }

        RowLayout {
            id: controlSlot
            Layout.fillWidth: false
            Layout.alignment: root.compactStack ? Qt.AlignLeft : (Qt.AlignRight | Qt.AlignVCenter)
            spacing: 6
        }
    }
}
