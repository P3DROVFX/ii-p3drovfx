import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.monitor
import qs.monitor.components
import "../MonitorShapes.js" as Shapes

/// The big chart card of a resource page. Picks the chart by `part.kind`.
Rectangle {
    id: root
    property var part: null
    // The card stays while its content changes to another device.
    property real contentOpacity: 1
    property real contentShift: 0

    radius: MonitorStyle.radiusCard
    color: MonitorStyle.l1
    clip: true

    readonly property string kind: root.part?.kind ?? ""
    readonly property string range: MonitorStore.range
    readonly property bool isSolo: ["cpu", "mem", "gpu", "npu"].includes(root.kind)
    readonly property bool isDuo: root.kind === "disk" || root.kind === "net"
    readonly property bool isBat: root.kind === "bat"
    readonly property string partState: MonitorDevices.state(root.part)
    readonly property bool loading: root.partState === "loading" && root.kind !== "mem"
    ChartMotion { id: clock; recent: !root.isBat && root.range === "1m" }

    // Hover state inside the plot area.
    property bool hovering: false
    property real hoverF: 0
    readonly property real plotWidth: Math.max(1, root.isDuo ? duoPlot.width : soloPlot.width)
    readonly property real pitch: (plotWidth + 6) / 30
    readonly property int hoverBar: !hovering ? -1 : Math.max(0, Math.min(clock.buffered ? 32 : 29,
        Math.floor((hoverF * plotWidth + 3) / pitch - clock.bars)))
    readonly property real sampleX: hovering ? (kind === "net"
        ? (hoverF * plotWidth + 32) / (plotWidth + 64) : hoverF) * 60 - clock.curve : 0

    // ── Series helpers ──────────────────────────────────────────────────

    function sampleKey(): string {
        if (!root.part) return "";
        if (root.kind === "cpu" || root.kind === "mem") return root.part.key;
        return root.part.id;
    }

    function groupSeries(raw: var): var {
        if (clock.buffered) return clock.pairs(raw);
        const out = [];
        const t = MonitorData.beat;
        const n = 60;
        if (root.range === "1m") {
            const pairBase = Math.floor(t / 2);
            for (let j = 0; j < 30; j++) {
                const a = (pairBase - (29 - j)) * 2;
                const ia = n - (t - a);
                const va = ia >= 0 && ia <= n ? (raw[ia] ?? 0) : 0;
                if (a + 1 <= t) {
                    const ib = ia + 1;
                    const vb = ib >= 0 && ib <= n ? (raw[ib] ?? 0) : 0;
                    out.push((va + vb) / 2);
                } else {
                    out.push(va);
                }
            }
        } else {
            for (let j = 0; j < 30; j++) {
                const va = raw[j * 2] ?? 0;
                const vb = raw[j * 2 + 1] ?? 0;
                out.push((va + vb) / 2);
            }
        }
        return out;
    }

    function stats(arr: var): var {
        let mx = null, su = 0, cnt = 0;
        for (let i = 0; i < arr.length; i++) {
            const v = arr[i];
            if (v !== null && v !== undefined && !isNaN(v)) {
                if (mx === null || v > mx) mx = v;
                su += v;
                cnt++;
            }
        }
        return { max: mx, avg: cnt > 0 ? su / cnt : null };
    }

    function agoText(f: real): string {
        const x = !clock.buffered ? 1 - f : (root.kind === "mem" || root.kind === "net")
            ? (68 - root.sampleX) / 60
            : ((32 - root.hoverBar) * 2 + 0.5 + (MonitorData.beat % 2 ? 0 : 1)) / 60;
        if (x < 0.015) return Translation.tr("now");
        if (root.range === "1m") return Translation.tr("%1 s ago").arg(MonitorFormat.f0(x * 60 * MonitorData.interval / 1000));
        if (root.range === "1h") return Translation.tr("%1 min ago").arg(MonitorFormat.f0(x * 60));
        return Translation.tr("%1 h ago").arg(MonitorFormat.f0(x * 24));
    }

    readonly property string axisStart: root.range === "1m"
        ? Translation.tr("%1 s ago").arg(Math.round(60 * MonitorData.interval / 1000))
        : root.range === "1h" ? Translation.tr("1 hour ago") : Translation.tr("24 hours ago")

    // ── Data bindings ───────────────────────────────────────────────────

    readonly property var rawMain: {
        MonitorData.beat;
        return root.isSolo ? MonitorData.samples(root.sampleKey(), root.range, clock.buffered) : [];
    }
    readonly property var rawCache: {
        MonitorData.beat;
        return root.kind === "mem" ? MonitorData.samples("cache", root.range, clock.buffered) : [];
    }
    readonly property var groupedMain: root.isSolo ? root.groupSeries(root.rawMain) : []
    readonly property var mainStats: root.isSolo ? root.stats(root.rawMain.slice(-61)) : ({ max: null, avg: null })

    readonly property var rawA: {
        MonitorData.beat;
        return root.kind === "disk" ? MonitorData.samples(root.part.id + ":r", root.range, clock.buffered)
            : root.kind === "net" ? MonitorData.samples(root.part.id + ":rx", root.range, clock.buffered) : [];
    }
    readonly property var rawB: {
        MonitorData.beat;
        return root.kind === "disk" ? MonitorData.samples(root.part.id + ":w", root.range, clock.buffered)
            : root.kind === "net" ? MonitorData.samples(root.part.id + ":tx", root.range, clock.buffered) : [];
    }
    readonly property var groupedA: root.kind === "disk" ? root.groupSeries(root.rawA) : []
    readonly property var groupedB: root.kind === "disk" ? root.groupSeries(root.rawB) : []
    readonly property real duoMax: {
        const low = root.kind === "disk" ? 1.45 : 1; // the lower half of the disk chart is shorter
        let mx = 1e5; // a few KB/s must not look like a busy line
        for (let i = 0; i < root.rawA.length; i++) {
            const a = root.rawA[i], b = root.rawB[i];
            if (a !== null && a !== undefined && a > mx) mx = a;
            if (b !== null && b !== undefined && b * low > mx) mx = b * low;
        }
        return mx * 1.12;
    }

    // Current values for headers
    readonly property var curReading: root.part ? MonitorDevices.now(root.part) : null
    readonly property real memTotal: root.kind === "mem" ? (root.part?.total ?? 1) : 1
    readonly property real memUsed: root.kind === "mem" ? (root.curReading?.used ?? 0) : 0
    readonly property real memPct: root.kind === "mem" ? (root.memUsed / Math.max(1, root.memTotal) * 100) : 0
    readonly property real memCache: root.kind === "mem" ? (root.curReading?.cache ?? 0) : 0
    readonly property real memSwap: root.kind === "mem" ? (root.curReading?.swapUsed ?? 0) : 0
    readonly property string totalGbText: root.memTotal > 99 * 1073741824 ? MonitorFormat.f0(root.memTotal / 1073741824) : MonitorFormat.f1(root.memTotal / 1073741824)

    readonly property var soloBig: {
        if (root.loading) return { n: MonitorFormat.dash, u: "" };
        if (root.kind === "mem") return { n: MonitorFormat.f1(root.memUsed / 1073741824), u: "GB" };
        const v = root.part ? MonitorDevices.value(root.part) : null;
        return { n: v === null || v === undefined ? MonitorFormat.dash : MonitorFormat.f0(v), u: v === null || v === undefined ? "" : "%" };
    }
    readonly property string soloWord: {
        if (root.loading) return Translation.tr("Measuring");
        if (root.kind === "mem") return root.memPct > 90 ? Translation.tr("Nearly full") : Translation.tr("%1% of %2 GB").arg(MonitorFormat.f0(root.memPct)).arg(root.totalGbText);
        const v = root.part ? MonitorDevices.value(root.part) : null;
        if (root.kind === "npu" && (v === null || v < 1)) return Translation.tr("NPU idle");
        return MonitorDevices.word(v);
    }
    readonly property string soloSub: {
        if (root.loading) return Translation.tr("The first reading takes a second");
        if (root.mainStats.max === null) return "";
        const pk = root.kind === "mem" ? MonitorFormat.text("mem", root.mainStats.max) : MonitorFormat.f0(root.mainStats.max) + "%";
        const av = root.kind === "mem" ? MonitorFormat.text("mem", root.mainStats.avg) : MonitorFormat.f0(root.mainStats.avg) + "%";
        return Translation.tr("Peak %1, mean %2").arg(pk).arg(av);
    }
    readonly property string memOver: root.kind === "mem" && root.memPct > 90
        ? Translation.tr("%1% of %2 GB, with %3 GB already on disk").arg(MonitorFormat.f0(root.memPct)).arg(root.totalGbText).arg(MonitorFormat.f1(root.memSwap / 1073741824))
        : ""

    readonly property var duoA: root.kind === "disk"
        ? MonitorFormat.parts("disk", root.rawA[root.rawA.length - 1] ?? null)
        : MonitorFormat.parts("net", root.rawA[root.rawA.length - 1] ?? null)
    readonly property var duoB: root.kind === "disk"
        ? MonitorFormat.parts("disk", root.rawB[root.rawB.length - 1] ?? null)
        : MonitorFormat.parts("net", root.rawB[root.rawB.length - 1] ?? null)

    // ── Hover readout values ────────────────────────────────────────────

    readonly property real tipFx: (root.isSolo && root.kind !== "mem") || root.kind === "disk"
        ? ((root.hoverBar + (root.hovering ? clock.bars : 0) + 0.5) * root.pitch - 3) / root.plotWidth : root.hoverF
    readonly property real tipFy: {
        if (!root.hovering) return 0;
        if (root.kind === "mem") {
            const v = Shapes.valueAt(root.rawMain, root.sampleX);
            return 1 - Math.min(1, v / Math.max(1, root.memTotal));
        }
        if (root.kind === "npu") {
            const v = root.groupedMain[root.hoverBar] ?? 0;
            return 0.5 - Math.min(1, v / 62) * 0.5;
        }
        if (root.kind === "disk") {
            const v = root.groupedA[root.hoverBar] ?? 0;
            return 0.57 - Math.min(1, v / Math.max(1, root.duoMax)) * 0.60;
        }
        if (root.kind === "net") {
            const v = Shapes.valueAt(root.rawA, root.sampleX);
            return 0.705 - Math.min(1, v / Math.max(1, root.duoMax)) * 0.69;
        }
        const v = root.groupedMain[root.hoverBar] ?? 0;
        return 1 - Math.min(1, v / 100);
    }
    readonly property string tipValue: {
        if (!root.hovering) return "";
        if (root.kind === "mem") {
            const v = Shapes.valueAt(root.rawMain, root.sampleX);
            return MonitorFormat.text("mem", v);
        }
        if (root.kind === "disk") {
            const r = MonitorFormat.text("disk", root.groupedA[root.hoverBar] ?? 0);
            const w = MonitorFormat.text("disk", root.groupedB[root.hoverBar] ?? 0);
            return Translation.tr("reading %1, writing %2").arg(r).arg(w);
        }
        if (root.kind === "net") {
            const x = root.sampleX;
            const d = MonitorFormat.text("net", Shapes.valueAt(root.rawA, x));
            const u = MonitorFormat.text("net", Shapes.valueAt(root.rawB, x));
            return Translation.tr("downloading %1, uploading %2").arg(d).arg(u);
        }
        return MonitorFormat.f0(root.groupedMain[root.hoverBar] ?? 0) + "%";
    }

    // ── Solo layout (cpu, mem, gpu, npu) ────────────────────────────────

    Item {
        visible: root.isSolo
        width: parent.width
        height: parent.height
        x: root.contentShift
        opacity: root.contentOpacity

        Item {
            id: soloPlot
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 32
            anchors.rightMargin: 32
            anchors.bottomMargin: 44
            height: 176

            ChartCapsules {
                visible: root.kind === "cpu"
                anchors.fill: parent
                values: root.groupedMain
                hoveredIndex: root.hoverBar
                motion: clock
            }
            ChartArea {
                visible: root.kind === "mem"
                anchors.fill: parent
                usedValues: root.rawMain
                cacheValues: root.rawCache
                cacheValue: root.memCache
                maxVal: root.memTotal
                motion: clock
            }
            ChartGrid {
                visible: root.kind === "gpu"
                anchors.fill: parent
                values: root.groupedMain
                hoveredIndex: root.hoverBar
                motion: clock
            }
            ChartWave {
                visible: root.kind === "npu"
                anchors.fill: parent
                values: root.groupedMain
                hoveredIndex: root.hoverBar
                motion: clock
            }
            ChartTip {
                active: root.hovering && !root.loading
                isBar: root.kind !== "mem"
                fx: root.tipFx
                fy: root.tipFy
                valueText: root.tipValue
                agoText: root.agoText(root.tipFx)
                edgePad: 70
            }
        }

        ChartHead {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 36
            anchors.rightMargin: 36
            anchors.topMargin: 32
            number: root.soloBig.n
            unit: root.soloBig.u
            word: root.soloWord
            sub: root.soloSub
            over: root.memOver
            legend: root.kind !== "mem" ? [] : [
                { label: Translation.tr("In use"), value: MonitorFormat.text("mem", root.memUsed), swatch: MonitorStyle.p },
                { label: Translation.tr("Reusable cache"), value: MonitorFormat.text("mem", root.memCache), swatch: MonitorStyle.cache },
                { label: Translation.tr("Free"), value: MonitorFormat.text("mem", root.memTotal - root.memUsed - root.memCache), swatch: MonitorStyle.hst }
            ]
        }

        MText {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: 32
            anchors.bottomMargin: 14
            text: root.axisStart
            size: 13
            axes: MonitorStyle.axesStrong
            color: MonitorStyle.sub
        }
        MText {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 32
            anchors.bottomMargin: 14
            text: Translation.tr("now")
            size: 13
            axes: MonitorStyle.axesStrong
            color: MonitorStyle.sub
        }
    }

    // ── Duo layout (disk, net) ──────────────────────────────────────────

    Item {
        visible: root.isDuo
        width: parent.width
        height: parent.height
        x: root.contentShift
        opacity: root.contentOpacity

        Row {
            id: duoHead
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.leftMargin: 36
            anchors.topMargin: 32
            spacing: 56

            Repeater {
                model: root.kind === "disk" ? [
                    { label: Translation.tr("Reading"), icon: "arrow_upward", col: MonitorStyle.p, n: root.duoA.n, u: root.duoA.u },
                    { label: Translation.tr("Writing to disk"), icon: "arrow_downward", col: MonitorStyle.t, n: root.duoB.n, u: root.duoB.u }
                ] : [
                    { label: Translation.tr("Downloading"), icon: "arrow_downward", col: MonitorStyle.p, n: root.duoA.n, u: root.duoA.u },
                    { label: Translation.tr("Uploading"), icon: "arrow_upward", col: MonitorStyle.t, n: root.duoB.n, u: root.duoB.u }
                ]
                Column {
                    id: duoCol
                    required property var modelData
                    spacing: 18
                    Row {
                        spacing: 8
                        MaterialSymbol {
                            text: duoCol.modelData.icon
                            iconSize: 24
                            color: duoCol.modelData.col
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        MText {
                            text: duoCol.modelData.label
                            size: 17
                            axes: MonitorStyle.axesStrong
                            color: MonitorStyle.tx
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    Row {
                        x: -3
                        spacing: 10
                        MLine {
                            id: duoNum
                            text: duoCol.modelData.n
                            unit: ""
                            size: 124
                            tightness: 0.8
                            spacing: -0.015
                        }
                        MText {
                            visible: duoCol.modelData.u.length > 0
                            text: duoCol.modelData.u
                            size: 38
                            axes: MonitorStyle.axesDigits
                            color: MonitorStyle.tx
                            anchors.bottom: duoNum.bottom
                            anchors.bottomMargin: -2
                        }
                    }
                }
            }
        }

        Item {
            id: duoPlot
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: duoHead.bottom
            anchors.bottom: parent.bottom
            anchors.leftMargin: 32
            anchors.rightMargin: 32
            anchors.topMargin: 18
            anchors.bottomMargin: 44

            ChartMirror {
                anchors.fill: parent
                mode: root.kind
                topBars: root.groupedA
                bottomBars: root.groupedB
                topSamples: root.rawA
                bottomSamples: root.rawB
                maxVal: root.duoMax
                hoveredIndex: root.hoverBar
                motion: clock
            }
            ChartTip {
                active: root.hovering && !root.loading
                isBar: root.kind === "disk"
                fx: root.tipFx
                fy: root.tipFy
                valueText: root.tipValue
                agoText: root.agoText(root.tipFx)
                edgePad: 170
            }
        }

        MText {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: 32
            anchors.bottomMargin: 14
            text: root.axisStart
            size: 13
            axes: MonitorStyle.axesStrong
            color: MonitorStyle.sub
        }
        MText {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 32
            anchors.bottomMargin: 14
            text: Translation.tr("now")
            size: 13
            axes: MonitorStyle.axesStrong
            color: MonitorStyle.sub
        }
    }

    // ── Battery 24-hour layout ──────────────────────────────────────────

    ChartHours {
        visible: root.isBat
        width: parent.width
        height: parent.height
        x: root.contentShift
        opacity: root.contentOpacity
        part: root.part
    }

    // ── Pointer hover ───────────────────────────────────────────────────

    HoverHandler {
        enabled: root.isSolo || root.isDuo
        onPointChanged: {
            const p = point.position;
            const plot = root.isDuo ? duoPlot : soloPlot;
            const localX = p.x - plot.x;
            root.hoverF = Math.max(0, Math.min(1, localX / Math.max(1, plot.width)));
            root.hovering = localX >= 0 && localX <= plot.width && p.y >= plot.y && p.y <= plot.y + plot.height;
        }
        onHoveredChanged: {
            if (!hovered) root.hovering = false;
        }
    }
}
