pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.services
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// GPU and NPU function rings (memory, encode/decode or combined video, or NPU frequency).
Item {
    id: root
    property var part: null

    implicitWidth: MonitorStyle.aside
    implicitHeight: 292

    readonly property var rings: {
        MonitorData.beat;
        const d = root.part;
        if (!d)
            return [];
        const r = MonitorDevices.now(d);
        const F = MonitorFormat;

        if (d.kind === "npu") {
            const mem = r?.memory ?? null;
            const mhz = r?.mhz ?? null;
            const maxMhz = d.maxMhz ?? null;
            const ramTotal = MonitorData.machine?.mem?.total ?? null;
            const idle = !r || (r.usage ?? 0) < 1;

            let memFrac = null;
            let memSub = Translation.tr("Nothing loaded");
            if (mem !== null && mem !== undefined && ramTotal) {
                memFrac = mem > 0 ? Math.max(0, Math.min(1, mem / ramTotal)) : 0;
                memSub = idle || mem <= 0 ? Translation.tr("Nothing loaded") : Translation.tr("%1 of RAM").arg(F.text("mem", mem));
            } else if (mem === null || mem === undefined) {
                memFrac = null;
                memSub = F.dash;
            }

            let freqFrac = null;
            let freqSub = Translation.tr("Resting");
            if (mhz !== null && mhz !== undefined && maxMhz) {
                freqFrac = idle || mhz <= 0 ? 0 : Math.max(0, Math.min(1, mhz / maxMhz));
                freqSub = idle || mhz <= 0 ? Translation.tr("Resting") : Translation.tr("%1 of %2").arg(F.f1(mhz / 1000)).arg(F.hertz(maxMhz));
            } else if (mhz === null || mhz === undefined) {
                freqFrac = null;
                freqSub = F.dash;
            }

            return [
                { label: Translation.tr("Memory"), sub: memSub, frac: memFrac, color: MonitorStyle.p },
                { label: Translation.tr("Frequency"), sub: freqSub, frac: freqFrac, color: MonitorStyle.t }
            ];
        }

        // GPU
        const vramUsed = r?.vramUsed ?? null;
        const vramTotal = d.integrated ? (MonitorData.machine?.mem?.total ?? null) : (r?.vramTotal ?? null);
        let memFrac = null;
        let memSub = F.dash;
        if (vramUsed !== null && vramUsed !== undefined && vramTotal && vramTotal > 0) {
            memFrac = Math.max(0, Math.min(1, vramUsed / vramTotal));
            const usedGb = F.f1(vramUsed / 1073741824);
            if (d.integrated)
                memSub = Translation.tr("%1 of RAM").arg(usedGb + " GB");
            else
                memSub = Translation.tr("%1 of %2").arg(usedGb).arg(F.gib(vramTotal));
        }

        const out = [
            { label: Translation.tr("Memory"), sub: memSub, frac: memFrac, color: MonitorStyle.p }
        ];

        const hasEnc = r && r.enc !== null && r.enc !== undefined;
        const hasDec = r && r.dec !== null && r.dec !== undefined;
        const hasVideo = r && r.video !== null && r.video !== undefined;

        if (!hasEnc && !hasDec && hasVideo) {
            const vf = Math.max(0, Math.min(1, r.video / 100));
            out.push({
                label: Translation.tr("Video"),
                sub: r.video > 0 ? Translation.tr("In use") : Translation.tr("Stopped"),
                frac: vf,
                color: MonitorStyle.t
            });
        } else {
            const ef = hasEnc ? Math.max(0, Math.min(1, r.enc / 100)) : null;
            out.push({
                label: Translation.tr("Encode"),
                sub: !hasEnc ? F.dash : (r.enc > 0 ? Translation.tr("In use") : Translation.tr("Stopped")),
                frac: ef,
                color: MonitorStyle.t
            });
            const df = hasDec ? Math.max(0, Math.min(1, r.dec / 100)) : null;
            out.push({
                label: Translation.tr("Decode"),
                sub: !hasDec ? F.dash : (r.dec > 0 ? Translation.tr("In use") : Translation.tr("Stopped")),
                frac: df,
                color: MonitorStyle.p
            });
        }
        return out;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 3

        Repeater {
            model: root.rings.length

            DynCard {
                id: card
                required property int index
                readonly property var item: root.rings[index] ?? ({ label: "", sub: "", frac: null, color: MonitorStyle.p })
                readonly property bool known: item.frac !== null && item.frac !== undefined
                readonly property var geom: card.known ? Shapes.ring(card.item.frac) : null
                readonly property string pctNum: card.known ? MonitorFormat.f0(card.item.frac * 100) : MonitorFormat.dash

                Layout.fillWidth: true
                Layout.fillHeight: true
                base: MonitorStyle.l1
                radii: Shapes.columnRadii(index, root.rings.length, -1, 94, 28)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 18
                    spacing: 16

                    Item {
                        Layout.preferredWidth: 76
                        Layout.preferredHeight: 76
                        Layout.fillWidth: false
                        Layout.fillHeight: false

                        Shape {
                            x: 38
                            y: 38
                            scale: 76 / 100
                            transformOrigin: Item.TopLeft
                            preferredRendererType: Shape.CurveRenderer

                            ShapePath {
                                fillColor: "transparent"
                                strokeColor: MonitorStyle.hst
                                strokeWidth: 7
                                capStyle: ShapePath.RoundCap
                                PathSvg {
                                    path: card.geom ? card.geom.track : "M0,-41A41,41 0 1 1 -0.01,-41"
                                }
                            }

                            ShapePath {
                                fillColor: "transparent"
                                strokeColor: card.item.color
                                strokeWidth: card.known ? 7 : 0
                                capStyle: ShapePath.RoundCap
                                joinStyle: ShapePath.RoundJoin
                                PathSvg {
                                    path: card.geom ? card.geom.on : ""
                                }
                            }
                        }

                        MLine {
                            anchors.centerIn: parent
                            text: card.pctNum
                            unit: card.known ? "%" : ""
                            size: 30
                            unitSize: 16
                            unitGap: 1
                            tightness: 1
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        spacing: 3

                        MText {
                            Layout.fillWidth: true
                            text: card.item.label
                            size: 18
                            leading: 22
                            axes: MonitorStyle.axesValue
                        }

                        MText {
                            Layout.fillWidth: true
                            text: card.item.sub
                            size: 14
                            leading: 19
                            color: MonitorStyle.sub
                        }
                    }
                }
            }
        }
    }
}
