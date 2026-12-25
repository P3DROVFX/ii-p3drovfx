import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.monitor
import qs.services
import "../MonitorShapes.js" as Shapes

/**
 * The stacked device switcher beside PartHero when there is more than one device of the same kind:
 * one big block with its drawing, 2-3 stacked, or 2 blocks plus "See all devices" from 5 devices on.
 */
ColumnLayout {
    id: root
    property var part: null
    property bool compact: false

    readonly property var items: {
        MonitorData.beat;
        const all = MonitorStore.parts;
        const cur = root.part ?? MonitorStore.part;
        if (!cur || all.length <= 1)
            return [];
        const others = all.filter(x => x.id !== cur.id);
        const many = all.length > 4;
        const shown = many ? others.slice(0, 2) : others;
        const out = shown.map(x => {
            const st = MonitorDevices.state(x);
            const bad = st === "fail";
            const word = MonitorDevices.stateWord(x);
            const hideVal = word.length > 0 && !bad;
            const vp = MonitorDevices.valueParts(x);
            const sub = word.length ? word
                : x.kind === "disk" && x.name !== x.label ? x.name
                : x.kind === "net" ? x.name
                : x.kind === "bat" ? (x.accessory ? x.link : x.name)
                : x.kind === "cpu" ? Translation.tr("Socket %1").arg((x.index ?? 0) + 1)
                : x.integrated ? Translation.tr("Integrated") : Translation.tr("Dedicated");
            const icon = st === "sleep" ? "bedtime" : st === "nocable" ? "cable" : bad ? "warning" : (x.icon || "memory");
            return {
                isAll: false,
                device: x,
                name: x.label,
                sub: sub,
                icon: icon,
                val: hideVal ? "" : vp.n,
                unit: hideVal ? "" : vp.u,
                bad: bad,
                label: Translation.tr("See %1").arg(x.label)
            };
        });
        if (many) {
            out.push({
                isAll: true,
                device: null,
                name: Translation.tr("See all devices"),
                sub: "",
                icon: "grid_view",
                val: String(all.length),
                unit: "",
                bad: false,
                label: Translation.tr("See all %1").arg(all.length)
            });
        }
        return out;
    }

    readonly property var cores: {
        MonitorData.beat;
        const th = MonitorData.tick?.threads;
        if (!th || !th.length)
            return [0, 0, 0, 0, 0, 0, 0, 0];
        const out = [];
        for (let i = 0; i < 8; i++) {
            const a = Math.floor(i * th.length / 8);
            const b = Math.max(a + 1, Math.floor((i + 1) * th.length / 8));
            let sum = 0, n = 0;
            for (let j = a; j < b && j < th.length; j++) {
                sum += th[j] ?? 0;
                n++;
            }
            out.push(n ? sum / n / 100 : 0);
        }
        return out;
    }

    readonly property int count: root.items.length
    /// The card at a place, and its drawing when it is big enough to have one.
    function cardAt(i: int): Item {
        return cards.itemAt(i);
    }
    function drawingAt(i: int): Item {
        return root.big ? cards.itemAt(i)?.drawing ?? null : null;
    }
    readonly property bool big: root.count === 1
    readonly property real itemHeight: root.count > 0 ? (MonitorStyle.hero - MonitorStyle.tight * (root.count - 1)) / root.count : MonitorStyle.hero

    visible: root.count > 0
    spacing: MonitorStyle.tight
    implicitWidth: root.compact ? 168 : 236
    implicitHeight: MonitorStyle.hero
    Accessible.name: Translation.tr("Other devices")

    Repeater {
        id: cards
        model: root.count
        delegate: DynCard {
            readonly property alias drawing: art
            required property int index
            readonly property var item: root.items[index] ?? ({ isAll: false, device: null, name: "", sub: "", icon: "", val: "", unit: "", bad: false, label: "" })
            readonly property real padV: root.big ? 20 : root.count === 2 ? 14 : 9
            readonly property real padH: root.big ? 20 : 18

            Layout.fillWidth: true
            Layout.fillHeight: true
            base: item.bad ? MonitorStyle.erc : item.isAll ? MonitorStyle.hst : MonitorStyle.l1
            radii: Shapes.columnRadii(index, root.count, -1, root.itemHeight, root.big ? MonitorStyle.radiusHero : MonitorStyle.radiusCard)
            clickable: true
            label: item.label
            onClicked: {
                if (item.isAll)
                    MonitorStore.showAll = true;
                else if (item.device)
                    MonitorStore.choose(item.device);
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: parent.padV
                anchors.bottomMargin: parent.padV
                anchors.leftMargin: parent.padH
                anchors.rightMargin: parent.padH
                spacing: 0

                // Big block header
                ColumnLayout {
                    visible: root.big
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: 2

                    MText {
                        Layout.fillWidth: true
                        text: item.name
                        size: 22
                        leading: 27
                        axes: MonitorStyle.axesWide
                        color: MonitorStyle.tx
                        font.letterSpacing: 22 * -0.03
                    }
                    MText {
                        Layout.fillWidth: true
                        text: item.sub
                        size: 14
                        leading: 18
                        axes: MonitorStyle.axesText
                        color: MonitorStyle.sub
                    }
                }

                // Big block drawing
                Item {
                    visible: root.big
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.topMargin: 14
                    Layout.bottomMargin: 14
                    Layout.leftMargin: 10
                    Layout.rightMargin: 10

                    PartArt {
                        id: art
                        anchors.fill: parent
                        art: item.device?.art ?? ""
                        surface: item.bad ? MonitorStyle.erc : MonitorStyle.l1
                        cores: root.cores
                        level: item.device?.kind === "bat" ? (MonitorDevices.value(item.device) ?? 0) : 100
                    }
                }

                // Icon + value row
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: 8

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: item.icon
                        iconSize: root.big ? 34 : 24
                        fill: 1
                        color: MonitorStyle.p
                    }
                    Item { Layout.fillWidth: true }
                    MLine {
                        visible: item.val.length > 0
                        Layout.alignment: Qt.AlignVCenter
                        text: item.val
                        unit: item.unit
                        size: root.big ? (root.part?.kind === "net" ? 52 : 68) : root.count === 2 ? 38 : 30
                        unitSize: (root.big ? (root.part?.kind === "net" ? 52 : 68) : root.count === 2 ? 38 : 30) * 0.5
                        unitGap: 3
                        tightness: 0.9
                        color: MonitorStyle.tx
                    }
                }

                Item {
                    visible: !root.big
                    Layout.fillHeight: true
                }

                // Small block footer
                ColumnLayout {
                    visible: !root.big
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: 1

                    MText {
                        Layout.fillWidth: true
                        text: item.name
                        size: 16
                        leading: 21
                        axes: MonitorStyle.axesValue
                        color: MonitorStyle.tx
                    }
                    MText {
                        visible: root.count < 3 && item.sub.length > 0
                        Layout.fillWidth: true
                        text: item.sub
                        size: 14
                        leading: 18
                        axes: MonitorStyle.axesText
                        color: MonitorStyle.sub
                    }
                }
            }
        }
    }
}
