pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// Memory treemap filling the whole aside column: top 5 processes plus "Everything else".
Item {
    id: root
    property var part: null

    implicitWidth: MonitorStyle.aside
    implicitHeight: 676

    readonly property var rawItems: {
        MonitorData.beat;
        if (!root.part)
            return [];
        const top = MonitorProcesses.steady(root._memory, "mem", MonitorDevices.top(root.part, 8), 5, reading.hovered);
        const used = MonitorData.tick?.mem?.used ?? 0;
        let sum = 0;
        const out = [];
        for (let i = 0; i < top.length; i++) {
            const x = top[i];
            sum += x.value;
            out.push({
                pid: x.pid,
                name: MonitorNames.of(x.pid).name,
                v: Math.max(0, x.value),
                text: x.text
            });
        }
        const rest = Math.max(0, used - sum);
        if (rest > 0 || out.length === 0) {
            out.push({
                pid: 0,
                name: Translation.tr("Everything else"),
                v: Math.min(rest, sum * 0.7), // it would squeeze the programs out; its number is the real one
                text: MonitorFormat.text("mem", rest)
            });
        }
        return out;
    }

    property var _memory: ({})
    HoverHandler {
        id: reading
    }

    readonly property var layoutTiles: {
        const w = treemap.width;
        const h = treemap.height;
        if (w <= 0 || h <= 0 || root.rawItems.length === 0)
            return [];
        return Shapes.mosaic(root.rawItems, 0, 0, w + 4, h + 4);
    }

    function tileColors(i: int, pid: int): var {
        if (i === 0) return [MonitorStyle.p, MonitorStyle.onp];
        if (i === 1) return [MonitorStyle.sc, MonitorStyle.onsc];
        if (i === 2) return [MonitorStyle.tc, MonitorStyle.ontc];
        if (i === 3) return [MonitorStyle.pc, MonitorStyle.onpc];
        return [pid ? MonitorStyle.l2 : MonitorStyle.hst, MonitorStyle.tx];
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 3

    // Header: margin 6px 0 13px 8px, font-size 22px, line-height 28px
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 47 // 6 + 28 + 13
        MLine {
            x: 8
            y: 6
            height: 28
            width: parent.width - 8
            text: Translation.tr("Who occupies the most")
            size: 22
            axes: MonitorStyle.axesWide
            tightness: 0.94
            spacing: -0.03
        }
    }

    Item {
        id: treemap
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 160

        // Persistent 6 tiles with animated geometry.
        Repeater {
            model: 6

            DynCard {
                id: tile
                required property int index
                readonly property var tileData: root.layoutTiles[index] ?? null
                readonly property bool hasData: tileData !== null
                readonly property bool isTop: index < 4
                readonly property var colors: root.tileColors(index, tileData ? tileData.pid : 0)
                readonly property real tw: tileData ? Math.max(0, tileData.w - 4) : 0
                readonly property real th: tileData ? Math.max(0, tileData.h - 4) : 0
                readonly property bool edgeL: tileData ? tileData.x < 1 : false
                readonly property bool edgeT: tileData ? tileData.y < 1 : false
                readonly property bool edgeR: tileData ? (tileData.x + tileData.w > treemap.width + 2) : false
                readonly property bool edgeB: tileData ? (tileData.y + tileData.h > treemap.height + 2) : false
                readonly property bool fits: tw > 78 && th > 44
                readonly property string tName: tileData ? tileData.name : ""
                readonly property bool twoLine: th > 120 && tName.indexOf(" ") >= 0
                readonly property real nameLen: {
                    if (!twoLine) return Math.max(1, tName.length);
                    const words = tName.split(" ");
                    let mx = 6;
                    for (let i = 0; i < words.length; i++)
                        if (words[i].length > mx) mx = words[i].length;
                    return mx;
                }
                readonly property real nameSize: Math.max(13, Math.min(34, (tw - 34) / (nameLen * (twoLine ? 0.8 : (isTop ? 0.62 : 0.54))), th / 3))

                visible: hasData
                x: tileData ? tileData.x : 0
                y: tileData ? tileData.y : 0
                width: tw
                height: th
                base: colors[0]
                radii: [
                    edgeL && edgeT ? 32 : 6,
                    edgeR && edgeT ? 32 : 6,
                    edgeR && edgeB ? 32 : 6,
                    edgeL && edgeB ? 32 : 6
                ]
                clickable: tileData !== null && tileData.pid > 0
                activationPid: tileData?.pid ?? 0
                label: tileData ? (tileData.name + ", " + tileData.text) : ""
                onClicked: {
                    if (tile.tileData && tile.tileData.pid > 0)
                        MonitorStore.openProcess(tile.tileData.pid, "mem");
                }
                clip: true

                Behavior on x { enabled: !MonitorStyle.still && MonitorData.live; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic } }
                Behavior on y { enabled: !MonitorStyle.still && MonitorData.live; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic } }
                Behavior on width { enabled: !MonitorStyle.still && MonitorData.live; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic } }
                Behavior on height { enabled: !MonitorStyle.still && MonitorData.live; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    visible: tile.fits
                    anchors.fill: parent
                    anchors.topMargin: tile.th > 80 ? 16 : 8
                    anchors.bottomMargin: tile.th > 80 ? 16 : 8
                    anchors.leftMargin: tile.th > 80 ? 18 : 12
                    anchors.rightMargin: tile.th > 80 ? 18 : 12
                    spacing: 0

                    MText {
                        Layout.fillWidth: true
                        text: tile.tName
                        size: tile.nameSize
                        leading: tile.nameSize * 1.1
                        color: tile.colors[1]
                        wrapMode: tile.twoLine ? Text.WordWrap : Text.NoWrap
                        axes: tile.isTop ? MonitorStyle.axesWide : MonitorStyle.axesStrong
                        font.letterSpacing: tile.nameSize * -0.02
                    }

                    Item {
                        visible: tile.th > 80
                        Layout.fillHeight: true
                    }

                    MText {
                        Layout.fillWidth: true
                        text: tile.tileData ? tile.tileData.text : ""
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: tile.colors[1]
                    }
                }
            }
        }
    }
    }
}
