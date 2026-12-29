pragma Singleton
import QtQuick

QtObject {
    property bool available: true
    property bool enabled: true
    property var paired: [
        { address: "buds", name: "Pixel Buds Pro", icon: "audio-headphones", battery: 81, components: [
            { id: "left", available: true, level: 84 }, { id: "right", available: true, level: 78 },
            { id: "case", available: true, level: 52 }
        ] },
        { address: "mouse", name: "MX Master", icon: "input-mouse", battery: 42 },
        { address: "board", name: "Keyboard", icon: "input-keyboard" }
    ]
    readonly property var connectedDevices: available && enabled ? paired : []
    function toggle() { enabled = !enabled }
}
