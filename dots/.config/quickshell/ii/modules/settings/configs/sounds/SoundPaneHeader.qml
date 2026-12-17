import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Header of a secondary pane on Sound & Alerts: an icon in a circle, the title in the
 * title face, a one-line subtitle that states the live value, and actions on the right
 * (`default` content).
 */
RowLayout {
    id: root

    property string symbol: ""
    property string title: ""
    property string subtitle: ""
    default property alias actions: actionRow.data

    Layout.fillWidth: true
    spacing: 14

    Rectangle {
        implicitWidth: 40
        implicitHeight: 40
        radius: width / 2
        color: Appearance.colors.colSecondaryContainer

        MaterialSymbol {
            anchors.centerIn: parent
            text: root.symbol
            iconSize: 22
            color: Appearance.colors.colOnSecondaryContainer
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0

        StyledText {
            Layout.fillWidth: true
            text: root.title
            elide: Text.ElideRight
            font.family: Appearance.font.family.title
            font.variableAxes: Appearance.font.variableAxes.titleRounded
            font.pixelSize: Appearance.font.pixelSize.larger
            color: Appearance.colors.colOnLayer1
        }

        StyledText {
            Layout.fillWidth: true
            text: root.subtitle
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
    }

    RowLayout {
        id: actionRow
        Layout.alignment: Qt.AlignVCenter
        spacing: 8
    }
}
