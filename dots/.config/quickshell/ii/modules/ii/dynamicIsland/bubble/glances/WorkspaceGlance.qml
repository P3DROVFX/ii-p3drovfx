pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../../../common/functions/WorkspaceNumerals.js" as Numerals

Item {
    required property var host
    readonly property real preferredWidth: host.diameter
    readonly property int workspaceId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
    readonly property var numberMap: Config.options.bar.workspaces.numberMap ?? []

    Rectangle {
        anchors.centerIn: parent
        width: host.diameter - 8
        height: width
        radius: width / 2
        color: Appearance.colors.colPrimary

        StyledText {
            anchors.centerIn: parent
            text: Numerals.label(parent.parent.workspaceId, parent.parent.numberMap)
            font.pixelSize: Math.max(10, Math.round(parent.height * 0.5))
            font.weight: Font.Bold
            font.family: Appearance.font.family.numbers
            color: Appearance.colors.colOnPrimary
        }
    }
}
