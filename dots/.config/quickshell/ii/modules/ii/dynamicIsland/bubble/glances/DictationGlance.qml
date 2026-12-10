pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    readonly property real preferredWidth: host.diameter
    readonly property bool transcribing: DictationService.transcribing
    readonly property var heroItems: [dictationDisc]

    Rectangle {
        id: dictationDisc
        anchors.centerIn: parent
        width: host.diameter - 8
        height: width
        radius: width / 2
        color: parent.transcribing ? Appearance.colors.colSecondaryContainer : Appearance.colors.colPrimaryContainer

        MaterialSymbol {
            anchors.centerIn: parent
            text: parent.parent.transcribing ? "graphic_eq" : "mic"
            iconSize: Math.round(host.diameter * 0.45)
            fill: 1
            color: parent.parent.transcribing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnPrimaryContainer

            // The microphone is open: the same breathing the bar's indicator has,
            // and only while it is.
            SequentialAnimation on opacity {
                running: DictationService.recording
                loops: Animation.Infinite
                NumberAnimation { from: 1.0; to: 0.45; duration: 700; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.45; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
            }
            onTextChanged: if (!DictationService.recording) opacity = 1.0
        }
    }
}
