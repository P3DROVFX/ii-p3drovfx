import QtQuick
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Lens, shape and quality of the picture, and its switches.
Rectangle {
    id: root
    readonly property var camera: PhoneLink.camera
    readonly property bool droidcam: root.camera.backend !== "ii"
    readonly property int across: root.width >= 900 ? 3 : root.width > 520 ? 2 : 1
    readonly property var lenses: ({ front: Translation.tr("Front"), main: Translation.tr("Main"), wide: Translation.tr("Ultrawide"), tele: Translation.tr("Tele") })
    implicitHeight: body.height + 32
    radius: MonitorStyle.radiusCard
    color: MonitorStyle.l1

    function set(key: string, value: var): void {
        PhoneLink.ask("camera.set", { [key]: value });
    }
    readonly property var choices: root.droidcam ? [
        { name: Translation.tr("Camera"), now: PhoneLink.option("phone.webcam.cameraFacing", "front"), list: [["front", Translation.tr("Front")], ["back", Translation.tr("Back")]], pick: v => PhoneLink.option("phone.webcam.cameraFacing", "front") !== v && PhoneLink.ask("camera.flip") },
        { name: Translation.tr("Connection"), now: PhoneLink.option("phone.webcam.connection", "wifi"), list: [["wifi", "Wi-Fi"], ["usb", "USB"]], pick: v => PhoneLink.setOption("phone.webcam.connection", v) },
        { name: Translation.tr("Resolution"), now: PhoneLink.option("phone.webcam.resolution", ""), list: [["640x480", "480p"], ["1280x720", "720p"], ["1920x1080", "1080p"]], pick: v => PhoneLink.setOption("phone.webcam.resolution", v) }
    ] : [
        { name: Translation.tr("Lens"), now: root.camera.lens || "front", list: (root.camera.lenses.length ? root.camera.lenses : ["front", "main"]).map(l => [l, root.lenses[l] ?? l]), pick: v => root.set("lens", v) },
        { name: Translation.tr("Aspect ratio"), now: root.camera.aspect || "16:9", list: [["16:9", "16:9"], ["4:3", "4:3"]], pick: v => root.set("aspect", v) },
        { name: Translation.tr("Quality"), now: root.camera.quality || "720p", list: [["720p", "720p"], ["1080p", "1080p"]], pick: v => root.set("quality", v) }
    ]
    readonly property bool front: root.droidcam ? PhoneLink.option("phone.webcam.cameraFacing", "front") === "front" : (root.camera.lens || "front") === "front"

    Column {
        id: body
        x: 16
        y: 16
        width: parent.width - 32
        spacing: 12
        Flow {
            id: groups
            width: parent.width
            spacing: 12
            Repeater {
                model: root.choices
                Column {
                    id: group
                    required property var modelData
                    required property int index
                    // The lens has four names to fit: it gets the wider place.
                    width: root.across === 1 ? groups.width : root.across === 2 ? (groups.width - 12) / 2 : (groups.width - 24) * (group.index === 0 ? 1.5 : 1) / 3.5
                    spacing: 8
                    Section { text: group.modelData.name }
                    Segments {
                        width: parent.width
                        fill: true
                        model: group.modelData.list.map(o => ({ id: o[0], label: o[1] }))
                        current: group.modelData.now
                        onPicked: id => group.modelData.pick(id)
                    }
                }
            }
        }
        Grid {
            id: switches
            readonly property int count: root.droidcam ? 2 : 4
            columns: Math.min(count, Math.max(2, Math.floor((width + 8) / 146)))
            width: parent.width
            spacing: 8
            component Tile: ToggleTile { width: (switches.width - 8 * (switches.columns - 1)) / switches.columns; implicitHeight: 48 }
            Tile { icon: "cameraswitch"; text: Translation.tr("Flip camera"); tip: Translation.tr("Switches between the front and the back camera"); onClicked: root.droidcam ? PhoneLink.ask("camera.flip") : root.set("lens", root.front ? "main" : "front") }
            Tile { icon: "flip"; text: Translation.tr("Mirror image"); tip: Translation.tr("Mirrors the picture from left to right"); checked: root.camera.mirrored; onClicked: PhoneLink.ask("camera.mirror") }
            Tile { visible: !root.droidcam; icon: "video_stable"; text: Translation.tr("Stabilize"); tip: Translation.tr("Video stabilization"); checked: root.camera.stabilize; onClicked: root.set("stabilize", !root.camera.stabilize) }
            Tile { visible: !root.droidcam; enabled: root.camera.hasTorch; icon: "flashlight_on"; text: Translation.tr("Torch"); tip: root.camera.hasTorch ? Translation.tr("Turns the phone's light on") : Translation.tr("This lens has no torch"); checked: root.camera.torch; onClicked: root.set("torch", !root.camera.torch) }
        }
    }
}
