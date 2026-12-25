import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root
    property bool vertical: false
    property bool isMaterial: true // Forced expressive
    // Read by BarComponent, which cannot measure this while it keeps it hidden.
    readonly property bool barHasContent: tray.hasItems
    visible: tray.hasItems

    BarWidgetPalette {
        id: palette
        colorMode: Config.options.bar.systray.colorMode
    }

    readonly property real pillPadding: 4
    readonly property real contentW: tray.implicitWidth + pillPadding * 2
    readonly property real contentH: tray.implicitHeight + pillPadding * 2
    readonly property real pillW: vertical ? Appearance.sizes.verticalBarWidth - 8 : Math.max(Appearance.sizes.baseBarHeight - 8, contentW)
    readonly property real pillH: vertical ? Math.max(Appearance.sizes.verticalBarWidth - 8, contentH) : Appearance.sizes.baseBarHeight - 8

    implicitWidth: tray.hasItems ? (vertical ? Appearance.sizes.verticalBarWidth : pillW) : 0
    implicitHeight: tray.hasItems ? (vertical ? pillH : Appearance.sizes.baseBarHeight) : 0

    Rectangle {
        id: pill
        anchors.centerIn: parent
        color: palette.colBackground
        radius: Appearance.rounding.large
        width: root.pillW
        height: root.pillH
        visible: tray.hasItems

        SysTray {
            id: tray
            anchors.centerIn: parent
            vertical: root.vertical
            circleItems: true
        }
    }
}
