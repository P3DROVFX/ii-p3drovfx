import QtQuick
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor

/// Which phone the app is about.
Sheet {
    id: root
    title: Translation.tr("Devices")
    line: Translation.tr("Choose which phone the app controls")
    readonly property var all: PhoneLink.device.others
    readonly property var recent: PhoneLink.device.recent.map(id => root.all.find(d => d.id === id)).filter(d => d?.reachable).slice(0, 2)
    component Group: Column {
        id: group
        property string title: ""
        property var list: []
        visible: list.length > 0
        width: root.scroller.width
        spacing: 8
        Section { text: group.title }
        Column {
            width: parent.width
            spacing: 3
            Repeater {
                model: group.list
                ListItem {
                    required property var modelData
                    required property int index
                    width: parent.width
                    first: index === 0
                    last: index === group.list.length - 1
                    on: modelData.id === ToolsStore.phone?.id
                    dim: !modelData.reachable
                    icon: modelData.type === "tablet" ? "tablet_android" : "smartphone"
                    shape: on ? MonitorStyle.shapes.cookie12 : modelData.reachable ? MonitorStyle.shapes.cookie9 : MonitorStyle.shapes.circle
                    title: modelData.name
                    line: !modelData.reachable ? Translation.tr("Disconnected · paired") : on ? Translation.tr("In use now") : Translation.tr("Tap to use")
                    mark: on ? "check_circle" : modelData.reachable ? "radio_button_unchecked" : "do_not_disturb_on"
                    onClicked: PhoneLink.ask("device.select", modelData.id)
                }
            }
        }
    }
    Group { title: Translation.tr("Recent"); list: root.all.length > 2 ? root.recent : [] }
    Group { title: Translation.tr("All paired"); list: root.all }
    TextButton {
        width: root.scroller.width
        icon: "refresh"
        text: Translation.tr("Refresh devices")
        onClicked: {
            PhoneLink.ask("device.refresh");
            ToolsStore.say(Translation.tr("Looking for devices…"), true);
        }
    }
    TextButton { width: root.scroller.width; tone: "dashed"; icon: "qr_code_2"; text: root.all.length ? Translation.tr("Pair another phone") : Translation.tr("Pair phone"); onClicked: ToolsStore.openPairing() }
}
