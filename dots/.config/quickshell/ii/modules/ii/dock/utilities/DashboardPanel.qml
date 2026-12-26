import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.tray
import qs.modules.ii.clock.components

/**
 * The system tray, opened by the dashboard widget's arrow: every tray app as
 * a cell. Left click activates the app, right click opens its own menu.
 */
Item {
    id: panel

    property var host: null
    readonly property var items: panel.host?.tile?.trayItems ?? []
    readonly property int columns: 5
    readonly property real cellGap: 6
    readonly property real cellSize: Math.floor((panel.width - panel.cellGap * (panel.columns - 1)) / panel.columns)

    // An open app menu is a window of its own: the card's focus grab has to
    // hold it too, and it cannot outlive the card it is anchored to.
    property var activeMenu: null
    readonly property var menuWindows: panel.activeMenu ? [panel.activeMenu].concat(panel.activeMenu.cascadeWindows ?? []) : []
    onMenuWindowsChanged: {
        if (panel.host)
            panel.host.panelWindows = panel.menuWindows;
    }
    readonly property bool open: panel.host?.panelOpen ?? false
    onOpenChanged: {
        if (!panel.open)
            panel.activeMenu?.close();
    }
    Component.onDestruction: {
        if (panel.host)
            panel.host.panelWindows = [];
    }

    implicitHeight: panel.items.length > 0 ? grid.implicitHeight : empty.implicitHeight + 24

    Grid {
        id: grid
        columns: panel.columns
        spacing: panel.cellGap

        Repeater {
            model: ScriptModel {
                values: panel.items
            }
            delegate: Rectangle {
                id: cell
                required property SystemTrayItem modelData
                width: panel.cellSize
                height: panel.cellSize
                radius: ClockStyle.radiusNormal
                color: trayItem.pressed ? ClockStyle.colSurfaceHighest : trayItem.containsMouse ? ClockStyle.colFieldHover : ClockStyle.colField
                Behavior on color {
                    animation: ClockStyle.motionFast.colorAnimation.createObject(this)
                }

                SysTrayItem {
                    id: trayItem
                    anchors.fill: parent
                    item: cell.modelData
                    hoverBackground: false
                    hostEdge: panel.host?.dockContent?.dockPos ?? "bottom"
                    onMenuOpened: window => {
                        if (panel.activeMenu && panel.activeMenu !== window)
                            panel.activeMenu.close();
                        panel.activeMenu = window;
                    }
                    onMenuClosed: panel.activeMenu = null
                    onClicked: event => {
                        if (event.button === Qt.LeftButton)
                            panel.host?.closePanel();
                    }
                }
            }
        }
    }

    StyledText {
        id: empty
        anchors.centerIn: parent
        visible: panel.items.length === 0
        text: Translation.tr("No apps in the system tray")
        color: ClockStyle.colSubtext
    }
}
