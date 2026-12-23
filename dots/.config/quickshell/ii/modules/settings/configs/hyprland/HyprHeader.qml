import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/// The top of every page in the hub: back, an app icon when the page is about one, the title and
/// a line under it. Children go on the right, for the page's own action.
RowLayout {
    id: root

    property string title: ""
    property string subtitle: ""
    /// Name of an app icon, as the icon theme knows it.
    property string appIcon: ""
    /// The line under the title reports a problem.
    property bool alert: false
    default property alias actions: actionRow.data

    signal back

    Layout.fillWidth: true
    spacing: 14

    RippleButton {
        Accessible.name: Translation.tr("Back")
        implicitWidth: implicitHeight
        implicitHeight: 40
        buttonRadius: Appearance.rounding.full
        colBackground: Appearance.colors.colSecondaryContainer
        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
        colRipple: Appearance.colors.colSecondaryContainerActive
        onClicked: root.back()

        MaterialSymbol {
            anchors.centerIn: parent
            text: "arrow_back"
            iconSize: Appearance.font.pixelSize.large
            color: Appearance.colors.colOnSecondaryContainer
        }
    }

    IconImage {
        visible: root.appIcon !== ""
        implicitSize: 36
        source: root.appIcon === "" ? "" : Quickshell.iconPath(root.appIcon, "application-x-executable")
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0

        StyledText {
            Layout.fillWidth: true
            text: root.title
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.huge
            font.family: Appearance.font.family.title
            font.variableAxes: Appearance.font.variableAxes.titleRounded
            color: Appearance.colors.colOnLayer0
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.subtitle.length > 0
            text: root.subtitle
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.alert ? Appearance.colors.colError : Appearance.colors.colSubtext
            elide: Text.ElideRight
        }
    }

    RowLayout {
        id: actionRow
        spacing: 8
    }
}
