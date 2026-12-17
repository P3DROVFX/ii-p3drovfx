pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.sculpt
import qs.services
import QtQuick

/**
 * Default Bluetooth devices widget: the Sculpt ring, at default size.
 *
 * No plate. The battery is a wavy outline around the device's glyph, with the
 * percentage beside it. The device's name is opt-in (`bar.bluetooth.showName`)
 * and takes the percentage's place. Low charge turns the ring and the number to the
 * error colour. On a vertical bar the items stack.
 */
MouseArea {
    id: root

    property bool vertical: false

    readonly property var activeDevices: BluetoothStatus.connectedDevices
    property int deviceIndex: 0
    readonly property int deviceCount: root.activeDevices.length
    readonly property bool hasDevices: root.deviceCount > 0
    readonly property var device: root.hasDevices ? root.activeDevices[root.deviceIndex % root.deviceCount] : null

    // Earbuds report the charge of the bud in use; BlueZ the device's.
    readonly property var budsPercent: root.device ? EarbudsControlService.primaryBatteryPercent(root.device) : null
    readonly property bool hasBattery: root.budsPercent !== null || (root.device?.batteryAvailable ?? false)
    readonly property real battery: Math.max(0, Math.min(1, root.budsPercent !== null ? root.budsPercent / 100 : (root.device?.battery ?? 0)))
    readonly property bool low: root.hasBattery && root.battery <= 0.15
    readonly property bool showName: Config.options.bar.bluetooth.showName ?? false

    readonly property bool barHighlighted: typeof rootItem !== "undefined" && (rootItem.highlighted ?? false)
    readonly property color colInk: root.barHighlighted ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
    readonly property color colRing: root.low ? Appearance.colors.colError
        : root.barHighlighted ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
    readonly property real ringSize: 24

    function syncVisible(): void {
        if (typeof rootItem !== "undefined" && typeof rootItem.toggleVisible === "function")
            rootItem.toggleVisible(BluetoothStatus.connectedDevices.length > 0);
    }
    onHasDevicesChanged: root.syncVisible()
    Component.onCompleted: root.syncVisible()

    onActiveDevicesChanged: {
        if (root.deviceIndex >= root.deviceCount)
            root.deviceIndex = 0;
    }

    visible: root.hasDevices
    implicitWidth: !root.hasDevices ? 0 : root.vertical ? Appearance.sizes.baseVerticalBarWidth : layout.implicitWidth
    implicitHeight: !root.hasDevices ? 0 : root.vertical ? layout.implicitHeight + 8 : Appearance.sizes.baseBarHeight

    hoverEnabled: !BarInteraction.clickToShow
    cursorShape: Qt.PointingHandCursor

    // Click-to-show gives the left click to the popup; cycling moves to the right button.
    readonly property bool rightClickCycles: BarInteraction.cycleOnRightClick
    acceptedButtons: root.rightClickCycles ? (Qt.LeftButton | Qt.RightButton) : Qt.LeftButton
    onClicked: mouse => {
        if (mouse.button !== (root.rightClickCycles ? Qt.RightButton : Qt.LeftButton))
            return;
        if (root.deviceCount > 1)
            root.deviceIndex = (root.deviceIndex + 1) % root.deviceCount;
    }

    Grid {
        id: layout
        anchors.centerIn: parent
        columns: root.vertical ? 1 : 3
        columnSpacing: 5
        rowSpacing: 2
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter

        Item {
            implicitWidth: root.ringSize
            implicitHeight: root.ringSize

            SculptWavyRing {
                anchors.fill: parent
                // No battery: a closed track, the outline without a charge.
                value: root.hasBattery ? root.battery : 0
                thickness: 2
                waves: 8
                maxAmplitude: 1
                gapDegrees: 16
                colIndicator: root.colRing
                colTrack: ColorUtils.transparentize(root.colInk, 0.75)

                Behavior on colIndicator {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
            }

            MaterialSymbol {
                anchors.centerIn: parent
                text: Icons.getBluetoothDeviceMaterialSymbol(root.device?.icon ?? "")
                fill: 1
                iconSize: Appearance.font.pixelSize.smaller
                color: root.colInk
            }

            // Several devices: their count, tucked on the ring.
            Rectangle {
                visible: root.deviceCount > 1
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: -2
                width: 11
                height: 11
                radius: 5.5
                color: root.colRing

                StyledText {
                    anchors.centerIn: parent
                    text: root.deviceCount
                    color: root.barHighlighted ? Appearance.colors.colPrimary : Appearance.colors.colOnPrimary
                    font.pixelSize: 8
                    font.weight: Font.Bold
                }
            }
        }

        // The name takes the percentage's place; the ring still shows the charge.
        StyledText {
            visible: root.hasBattery && !root.showName
            text: root.vertical ? Math.round(root.battery * 100) : `${Math.round(root.battery * 100)}%`
            color: root.low ? Appearance.colors.colError : root.colInk
            font.pixelSize: root.vertical ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
        }

        // Vertical: the bar is too narrow for a name, so its first letters.
        StyledText {
            visible: root.showName
            width: Math.min(implicitWidth, root.vertical ? Appearance.sizes.baseVerticalBarWidth - 8 : 90)
            text: root.vertical ? (root.device?.name ?? "").slice(0, 2).toUpperCase() : (root.device?.name ?? "")
            elide: Text.ElideRight
            color: root.colInk
            font.pixelSize: root.vertical ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small
            font.weight: root.vertical ? Font.DemiBold : Font.Normal
        }
    }

    PopupLoader {
        // Lazy: popup controller is only built on approach (same as ExpressiveSports).
        active: BarInteraction.enablePopups
            && (BarInteraction.clickToShow || root.containsMouse || held)
        source: Config.options.bar.bluetoothDevicesLayout === "expressive"
            ? "../../popups/bluetooth/ExpressiveBluetoothDevicesPopup.qml"
            : "../../popups/bluetooth/BluetoothDevicesPopup.qml"
        onLoaded: item.hoverTarget = root
    }
}
