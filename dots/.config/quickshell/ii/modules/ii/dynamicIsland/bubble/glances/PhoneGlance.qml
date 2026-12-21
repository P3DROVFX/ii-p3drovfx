pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

BatteryRing {
    required property var host
    readonly property var device: BluetoothStatus.phoneDevice
    diameter: host.diameter
    glyphColor: host.colText
    percent: (device && device.batteryAvailable) ? Math.round(device.battery * 100) : -1
    glyph: "smartphone"
}
