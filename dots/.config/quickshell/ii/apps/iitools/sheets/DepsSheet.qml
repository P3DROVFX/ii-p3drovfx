import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// What is missing on this PC and the command that installs it. It is only copied, never run.
Sheet {
    id: root
    title: Translation.tr("Install what is missing")
    line: Translation.tr("Copy the command for your distribution")
    readonly property var distros: ({ arch: "Arch", fedora: "Fedora", debian: Translation.tr("Debian and Ubuntu"), opensuse: "openSUSE" })
    readonly property string detected: String(PhoneLink.device.distro ?? "")
    property string distro: root.distros[root.detected] ? root.detected : "arch"
    readonly property var list: {
        const from = ToolsStore.depsFor === "" ? ["mirror", "camera", "mic"] : [ToolsStore.depsFor];
        const seen = {};
        return from.reduce((all, k) => all.concat(PhoneLink[k].missing ?? []), []).filter(d => {
            const fresh = d.present !== true && !seen[d.key];
            seen[d.key] = true;
            return fresh;
        });
    }
    Flow {
        width: root.scroller.width
        spacing: 8
        Repeater {
            model: Object.keys(root.distros)
            DynCard {
                id: chip
                required property string modelData
                readonly property bool on: chip.modelData === root.distro
                width: name.implicitWidth + 32
                height: 40
                radii: chip.on ? 14 : 20
                clickable: true
                base: chip.on ? MonitorStyle.sc : "transparent"
                label: root.distros[chip.modelData]
                onClicked: root.distro = chip.modelData
                DashedBorder { visible: !chip.on; anchors.fill: parent; color: MonitorStyle.m3.m3outlineVariant; borderWidth: 1.5; dashLength: 4; gapLength: 3; radius: 20 }
                MText { id: name; anchors.centerIn: parent; text: chip.label; size: 14; axes: MonitorStyle.axesStrong; color: chip.on ? MonitorStyle.onsc : MonitorStyle.tx }
            }
        }
    }
    component Note: MText { x: 4; width: root.scroller.width - 8; size: 13; leading: 18; wrapMode: Text.Wrap; color: MonitorStyle.sub }
    Note { visible: root.distros[root.detected] !== undefined; text: Translation.tr("Detected: %1").arg(root.distros[root.detected] ?? "") }
    Repeater {
        model: root.list
        Rectangle {
            id: dep
            required property var modelData
            readonly property string command: dep.modelData.installCommands?.[root.distro] ?? ""
            width: root.scroller.width
            height: body.height + 32
            radius: 23
            color: MonitorStyle.hst
            Column {
                id: body
                x: 16
                y: 16
                width: parent.width - 32
                spacing: 10
                Item {
                    width: parent.width
                    height: words.height
                    MaterialSymbol { text: "error"; iconSize: 22; fill: 1; color: MonitorStyle.er }
                    Column {
                        id: words
                        x: 32
                        width: parent.width - 32
                        MText { width: parent.width; text: dep.modelData.name; leading: 22; tabular: false; axes: MonitorStyle.axesStrong }
                        MText { width: parent.width; text: dep.modelData.description ?? ""; size: 13; leading: 18; wrapMode: Text.Wrap; tabular: false; color: MonitorStyle.sub }
                    }
                }
                Rectangle {
                    visible: dep.command !== ""
                    width: parent.width
                    height: code.implicitHeight + 20
                    radius: 17
                    color: MonitorStyle.alpha(MonitorStyle.tx, 0.08)
                    StyledText { id: code; x: 14; width: parent.width - 60; anchors.verticalCenter: parent.verticalCenter; text: dep.command; wrapMode: Text.WrapAnywhere; font.family: "monospace"; font.pixelSize: 13; color: MonitorStyle.tx }
                    RoundButton { anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter } size: 36; quiet: true; icon: "content_copy"; text: Translation.tr("Copy command"); onClicked: ToolsStore.copy(dep.command, Translation.tr("Command copied")) }
                }
            }
        }
    }
    Note { text: root.list.length ? Translation.tr("After installing, check again.") : Translation.tr("Nothing is missing on this PC.") }
    footer: TextButton {
        width: root.width - 32
        height: 48
        tone: "primary"
        icon: "refresh"
        text: Translation.tr("Check again")
        onClicked: PhoneLink.ask("device.checkTools")
    }
}
