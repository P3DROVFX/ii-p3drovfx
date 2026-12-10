pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: phoneMirror
    readonly property real preferredWidth: host.diameter

    readonly property string deviceImageSource: BluetoothDeviceImages.sourceForPhone(KdeConnectService.activeDeviceDisplayName)
    readonly property var heroItems: [phoneMirrorAvatar]

    Rectangle {
        id: phoneMirrorAvatar
        anchors.centerIn: parent
        width: Math.round(host.diameter * 0.82)
        height: width
        radius: width / 2
        color: Appearance.colors.colPrimaryContainer
        clip: true

        Image {
            id: glanceDeviceImg
            anchors.fill: parent
            anchors.margins: 2
            source: phoneMirror.deviceImageSource
            fillMode: Image.PreserveAspectFit
            visible: phoneMirror.deviceImageSource !== "" && status === Image.Ready
            smooth: true
            mipmap: true
        }

        MaterialSymbol {
            anchors.centerIn: parent
            visible: !glanceDeviceImg.visible || phoneMirror.deviceImageSource === ""
            text: "smartphone"
            fill: 1
            iconSize: Math.round(parent.width * 0.6)
            color: Appearance.colors.colOnPrimaryContainer
        }
    }

    // The phone screen is being recorded to a file.
    Rectangle {
        visible: PhoneScrcpyService.recordingRunning
        anchors.right: phoneMirrorAvatar.right
        anchors.top: phoneMirrorAvatar.top
        width: Math.max(8, Math.round(host.diameter * 0.26))
        height: width
        radius: width / 2
        color: Appearance.colors.colError
    }
}
