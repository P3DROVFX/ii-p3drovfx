pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import ".."

RowLayout {
    id: root

    property string title: ""
    property string trailing: ""

    Layout.fillWidth: true
    Layout.topMargin: 20
    Layout.bottomMargin: 8
    Layout.leftMargin: 4
    Layout.rightMargin: 4
    spacing: 8

    StyledText {
        Layout.fillWidth: true
        text: root.title
        elide: Text.ElideRight
        font.pixelSize: 14
        font.weight: Font.Bold
        font.variableAxes: FileManagerStyle.axesRound
        color: FileManagerStyle.colOnSurface
    }

    StyledText {
        visible: root.trailing.length > 0
        text: root.trailing
        font.pixelSize: 12
        font.variableAxes: FileManagerStyle.axesCondensed
        color: FileManagerStyle.colSubtext
    }
}
