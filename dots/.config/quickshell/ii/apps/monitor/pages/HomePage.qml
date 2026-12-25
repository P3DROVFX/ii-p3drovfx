import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.modules.common.widgets
import qs.services
import qs.monitor
import qs.monitor.components
import "../MonitorShapes.js" as Shapes

/// The overview page: a 12x3 grid whose bottom row and right column adapt to the machine's parts.
Item {
    id: root
    ChartMotion { id: clock }

    readonly property bool ready: MonitorData.ready
    readonly property bool narrow: MonitorStore.sheet.length > 0
    readonly property bool hasGpu: MonitorDevices.gpus.length > 0
    readonly property bool hasNpu: MonitorDevices.npus.length > 0
    readonly property bool hasBat: MonitorDevices.batteries.length > 0

    readonly property int gap: MonitorStyle.gap
    readonly property real colW: Math.max(0, (root.width - 11 * root.gap) / 12)
    readonly property real rowH: Math.max(0, (root.height - 2 * root.gap) / 3)

    function gridX(c1: int): real {
        return (c1 - 1) * (root.colW + root.gap);
    }
    function gridY(r1: int): real {
        return (r1 - 1) * (root.rowH + root.gap);
    }
    function gridW(c1: int, c2: int): real {
        return (c2 - c1) * root.colW + (c2 - c1 - 1) * root.gap;
    }
    function gridH(r1: int, r2: int): real {
        return (r2 - r1) * root.rowH + (r2 - r1 - 1) * root.gap;
    }

    // Current readings derived from MonitorData / MonitorDevices.
    readonly property var tick: MonitorData.tick
    readonly property real cpuPct: root.ready && root.tick?.cpuAll !== null && root.tick?.cpuAll !== undefined ? Number(root.tick.cpuAll) : 0
    readonly property var cpuNow: root.tick?.cpu?.[0] ?? null
    readonly property var cpuSamples: MonitorData.samples("cpu", "1m", clock.buffered)

    readonly property var memPart: MonitorDevices.memories[0] ?? null
    readonly property var memNow: root.tick?.mem ?? null
    readonly property real memTotal: root.memPart?.total ?? root.memNow?.total ?? 1
    readonly property real memUsed: root.memNow?.used ?? 0
    readonly property real memCache: root.memNow?.cache ?? 0
    readonly property real memPct: root.memTotal > 0 ? root.memUsed / root.memTotal * 100 : 0
    readonly property int memUsedDots: Math.round(root.memPct * 0.32)
    readonly property int memCacheDots: Math.min(32, root.memUsedDots + Math.round(root.memCache / root.memTotal * 32))

    readonly property var gpuBest: MonitorDevices.busiestGpu
    readonly property var gpuPart: root.gpuBest?.part ?? MonitorDevices.gpus[0] ?? null
    readonly property var gpuNow: root.gpuPart ? MonitorDevices.now(root.gpuPart) : null
    readonly property real gpuPct: root.ready && root.gpuBest?.value !== null && root.gpuBest?.value !== undefined ? Number(root.gpuBest.value) : 0
    readonly property var gpuRing: Shapes.ring(root.ready ? root.gpuPct / 100 : 0, 12, 41, 1.9)

    readonly property var npuPart: MonitorDevices.npus[0] ?? null
    readonly property var npuNow: root.npuPart ? MonitorDevices.now(root.npuPart) : null
    readonly property real npuPct: root.ready && root.npuNow?.usage !== null && root.npuNow?.usage !== undefined ? Number(root.npuNow.usage) : 0

    readonly property real batPct: MonitorDevices.batteryPercent
    readonly property string batMode: MonitorDevices.batteryMode

    readonly property int topLimit: root.hasGpu ? 5 : 8
    readonly property var topList: {
        const raw = root.tick?.top?.cpu ?? [];
        const out = [];
        for (let i = 0; i < raw.length; i++) {
            const x = raw[i];
            if (!x || x[1] <= 0)
                continue;
            const info = MonitorNames.of(x[0]);
            out.push({
                pid: x[0],
                val: Number(x[1]),
                name: info.name,
                who: info
            });
        }
        return MonitorProcesses.steady(root._topMemory, "cpu", out, root.topLimit, reading.hovered);
    }
    property var _topMemory: ({})
    readonly property real topMax: root.topList.reduce((a, x) => Math.max(a, x.val), 0.001)

    readonly property var topVolumes: {
        const all = MonitorDevices.volumes ?? [];
        if (!all.length)
            return [];
        const ranked = all.slice().sort((a, b) => b.used - a.used).slice(0, 3);
        ranked.sort((a, b) => all.indexOf(a) - all.indexOf(b));
        return ranked;
    }

    readonly property var netRxSamples: MonitorData.samples("net:rx", "1m", clock.buffered)
    readonly property var netTxSamples: MonitorData.samples("net:tx", "1m", clock.buffered)
    readonly property real netRxNow: {
        const r = root.netRxSamples;
        const v = r && r.length ? r[r.length - 1] : null;
        return v !== null && v !== undefined ? Number(v) : 0;
    }
    readonly property real netTxNow: {
        const r = root.netTxSamples;
        const v = r && r.length ? r[r.length - 1] : null;
        return v !== null && v !== undefined ? Number(v) : 0;
    }

    // Card grid placement matching CSS grid-area: r1 / c1 / r2 / c2.
    readonly property int netEndCol: root.hasNpu ? 4 : root.hasBat ? 5 : 6
    readonly property int diskStartCol: root.hasNpu ? 4 : root.hasBat ? 5 : 6
    readonly property int diskEndCol: root.hasNpu ? 6 : root.hasBat ? 8 : 10

    // ── 1. CPU Card (1 / 1 / 3 / 7) ─────────────────────────────────────
    DynCard {
        id: cpuCard
        x: root.gridX(1)
        y: root.gridY(1)
        width: root.gridW(1, 7)
        height: root.gridH(1, 3)
        base: MonitorStyle.pc
        clickable: true
        lift: true
        label: Translation.tr("Processor")
        onClicked: MonitorStore.go("cpu")

        Item {
            anchors.fill: parent
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            anchors.topMargin: 24
            anchors.bottomMargin: 28

            RowLayout {
                id: cpuHead
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: 10

                MaterialSymbol {
                    text: "memory"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.onpc
                }
                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Processor")
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.onpc
                }
                MText {
                    visible: !MonitorDevices.virtual
                    text: MonitorFormat.temperature(root.cpuNow?.temp)
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.onpc
                }
            }

            Item {
                id: cpuHero
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: cpuHead.bottom
                anchors.topMargin: 18
                height: Math.round(190 * 0.8)

                MText {
                    id: cpuDigits
                    x: -5
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.ready ? MonitorFormat.f0(root.cpuPct) : MonitorFormat.dash
                    size: 190
                    axes: MonitorStyle.axesDigits
                    color: MonitorStyle.onpc
                    font.letterSpacing: 190 * -0.015
                }
                MText {
                    visible: root.ready
                    x: cpuDigits.x + cpuDigits.implicitWidth + 8
                    y: cpuDigits.y + cpuDigits.height * 0.25
                    text: "%"
                    size: 74
                    axes: MonitorStyle.axesDigits
                    color: MonitorStyle.onpc
                }
                MLine {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 2
                    text: root.ready ? MonitorDevices.word(root.cpuPct) : Translation.tr("Measuring")
                    size: 34
                    axes: MonitorStyle.axesWide
                    tightness: 0.94
                    spacing: -0.03
                    color: MonitorStyle.onpc
                }
            }

            HomeCapsules {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: cpuHero.bottom
                anchors.topMargin: 14
                anchors.bottom: parent.bottom
                samples: root.cpuSamples
                ready: root.ready
                motion: clock
                fg: MonitorStyle.onpc
                bg: MonitorStyle.pc
            }
        }
    }

    // ── 2. Memory Card (1 / 7 / 3 / 10) ─────────────────────────────────
    DynCard {
        id: memCard
        x: root.gridX(7)
        y: root.gridY(1)
        width: root.gridW(7, 10)
        height: root.gridH(1, 3)
        base: MonitorStyle.l1
        clickable: true
        lift: true
        label: Translation.tr("Memory")
        onClicked: MonitorStore.go("mem")

        readonly property real numSize: root.narrow ? 98 : 124

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            anchors.topMargin: 22
            anchors.bottomMargin: 22
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 10

                MaterialSymbol {
                    text: "memory_alt"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.tx
                }
                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Memory")
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
            }

            MLine {
                Layout.fillWidth: false
                Layout.topMargin: 24
                Layout.leftMargin: -3
                text: MonitorFormat.f1(root.memUsed / 1073741824)
                unit: "GB"
                size: memCard.numSize
                unitSize: memCard.numSize * 0.36
                unitGap: 8
                color: MonitorStyle.tx
            }

            // 8x4 waffle grid (32 dots)
            Item {
                id: waffle
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: 26

                readonly property int cols: 8
                readonly property int rows: 4
                readonly property int dotGap: 5
                readonly property real cellW: (waffle.width - (waffle.cols - 1) * waffle.dotGap) / waffle.cols
                readonly property real cellH: (waffle.height - (waffle.rows - 1) * waffle.dotGap) / waffle.rows

                Repeater {
                    model: 32
                    delegate: Rectangle {
                        required property int index
                        readonly property int col: index % waffle.cols
                        readonly property int row: Math.floor(index / waffle.cols)
                        x: col * (waffle.cellW + waffle.dotGap)
                        y: row * (waffle.cellH + waffle.dotGap)
                        width: Math.max(0, waffle.cellW)
                        height: Math.max(0, waffle.cellH)
                        radius: index < root.memCacheDots ? 8 : Math.min(width, height) / 2
                        color: index < root.memUsedDots
                            ? MonitorStyle.p
                            : index < root.memCacheDots
                                ? MonitorStyle.cache
                                : MonitorStyle.hst

                        Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.spatial } }
                        Behavior on radius { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.spatial } }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.topMargin: 14
                spacing: 0

                RowLayout {
                    Layout.fillWidth: false
                    Layout.fillHeight: false
                    spacing: 6
                    Rectangle {
                        width: 12; height: 12; radius: 4
                        color: MonitorStyle.p
                    }
                    MText {
                        text: Translation.tr("In use")
                        size: 14
                        axes: MonitorStyle.axesText
                    }
                }
                Item { Layout.fillWidth: true }
                RowLayout {
                    Layout.fillWidth: false
                    Layout.fillHeight: false
                    spacing: 6
                    Rectangle {
                        width: 12; height: 12; radius: 4
                        color: MonitorStyle.cache
                    }
                    MText {
                        text: Translation.tr("Cache")
                        size: 14
                        axes: MonitorStyle.axesText
                    }
                }
                Item { Layout.fillWidth: true }
                RowLayout {
                    Layout.fillWidth: false
                    Layout.fillHeight: false
                    spacing: 6
                    Rectangle {
                        width: 12; height: 12; radius: 6
                        color: MonitorStyle.hst
                    }
                    MText {
                        text: Translation.tr("Free")
                        size: 14
                        axes: MonitorStyle.axesText
                    }
                }
            }
        }
    }

    // ── 3. GPU Card (1 / 10 / 2 / 13) ───────────────────────────────────
    DynCard {
        id: gpuCard
        visible: root.hasGpu
        x: root.gridX(10)
        y: root.gridY(1)
        width: root.gridW(10, 13)
        height: root.gridH(1, 2)
        base: MonitorStyle.sc
        clickable: true
        lift: true
        label: "GPU"
        onClicked: MonitorStore.go("gpu")

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            anchors.topMargin: 22
            anchors.bottomMargin: 22
            spacing: 8

            ColumnLayout {
                Layout.fillWidth: false
                Layout.fillHeight: true
                spacing: 0

                RowLayout {
                    Layout.fillWidth: false
                    Layout.fillHeight: false
                    spacing: 10
                    MaterialSymbol {
                        text: "view_in_ar"
                        iconSize: 22
                        fill: 1
                        color: MonitorStyle.onsc
                    }
                    MText {
                        text: "GPU"
                        size: 16
                        axes: MonitorStyle.axesStrong
                        color: MonitorStyle.onsc
                    }
                }
                Item { Layout.fillHeight: true }
                MText {
                    text: MonitorFormat.temperature(root.gpuNow?.temp ?? (root.gpuPart?.integrated ? root.cpuNow?.temp : null)) + "\n" + (MonitorDevices.gpus.length > 1 ? Translation.tr("%1 graphics cards").arg(MonitorDevices.gpus.length) : MonitorFormat.watts(root.gpuNow?.power))
                    size: 16
                    leading: 23
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.onsc
                }
            }

            Item {
                id: gpuRingWrap
                Layout.fillWidth: true
                Layout.fillHeight: true

                readonly property real d: Math.max(0, Math.min(172, gpuRingWrap.width, gpuRingWrap.height))
                readonly property real numSize: root.narrow ? 50 : 72

                Item {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: gpuRingWrap.d
                    height: gpuRingWrap.d

                    Shape {
                        x: parent.width / 2
                        y: parent.height / 2
                        scale: parent.width / 100
                        transformOrigin: Item.TopLeft
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: MonitorStyle.alpha(MonitorStyle.onsc, 0.16)
                            strokeWidth: 9
                            capStyle: ShapePath.RoundCap
                            PathSvg { path: root.gpuRing.track }
                        }
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: MonitorStyle.p
                            strokeWidth: 9
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            PathSvg { path: root.gpuRing.on }
                        }
                    }

                    MLine {
                        anchors.centerIn: parent
                        text: root.ready ? MonitorFormat.f0(root.gpuPct) : MonitorFormat.dash
                        unit: root.ready ? "%" : ""
                        size: gpuRingWrap.numSize
                        unitSize: gpuRingWrap.numSize * 0.42
                        unitGap: 2
                        tightness: 1
                        color: MonitorStyle.onsc
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }

    // ── 4. Processes Card (with GPU: 2/10/4/13, without: 1/10/4/13) ─────
    DynCard {
        id: procCard
        x: root.gridX(10)
        y: root.gridY(root.hasGpu ? 2 : 1)
        width: root.gridW(10, 13)
        height: root.gridH(root.hasGpu ? 2 : 1, 4)
        base: MonitorStyle.l1
        label: Translation.tr("Heaviest processes")

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.leftMargin: 10
                Layout.bottomMargin: 10
                spacing: 10

                MaterialSymbol {
                    text: "table_rows"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.tx
                }
                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Processes")
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
                IconButton {
                    icon: "arrow_forward"
                    base: MonitorStyle.hst
                    label: Translation.tr("View all processes")
                    onClicked: MonitorStore.go("proc")
                }
            }

            ColumnLayout {
                id: procList
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 3

                HoverHandler {
                    id: reading
                }

                Repeater {
                    model: root.topList.length
                    delegate: DynCard {
                        id: procRow
                        required property int index
                        readonly property var item: root.topList[index]
                        readonly property real rowWeight: [82, 70, 58, 58, 58][Math.min(index, 4)]
                        readonly property int nameSize: (root.narrow ? [16, 15, 15, 15, 15] : [21, 18, 16, 16, 16])[Math.min(index, 4)]
                        readonly property int valSize: (root.narrow ? [18, 16, 15, 15, 15] : [24, 20, 17, 17, 17])[Math.min(index, 4)]

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: rowWeight
                        base: MonitorStyle.l2
                        radii: Shapes.columnRadii(index, root.topList.length, -1, rowWeight)
                        clickable: true
                        label: item?.name ?? ""
                        activationPid: procRow.item?.pid ?? 0
                        onClicked: {
                            if (procRow.item)
                                MonitorStore.openProcess(procRow.item.pid, "cpu");
                        }

                        // Progress fill rounded on the left to match the row.
                        DynCard {
                            visible: root.ready
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: share.value * procRow.width
                            base: MonitorStyle.sc
                            tinted: false
                            radii: [procRow.topLeftRadius, 23, 23, procRow.bottomLeftRadius]

                            Glide {
                                id: share
                                to: Math.max(0.18, Math.min(1, (procRow.item?.val ?? 0) / root.topMax))
                                span: procRow.width
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: root.narrow ? 16 : 12
                            anchors.rightMargin: 16
                            spacing: 12

                            ProgramIcon {
                                visible: !root.narrow
                                who: procRow.item?.who ?? null
                                badge: true
                                badgeSize: procRow.index < 1 ? 46 : 38
                                size: procRow.index < 1 ? 38 : 32
                                symbolSize: 22
                                shape: procRow.index < 2 && procRow.item ? procRow.item.who.shape : MonitorStyle.shapes.circle
                                badgeColor: procRow.index < 2 ? MonitorStyle.p : MonitorStyle.l1
                                color: procRow.index < 2 ? MonitorStyle.onp : MonitorStyle.onsc
                            }
                            MText {
                                Layout.fillWidth: true
                                text: procRow.item?.name ?? ""
                                size: procRow.nameSize
                                axes: procRow.index < 2 ? MonitorStyle.axesWide : MonitorStyle.axesStrong
                                color: MonitorStyle.tx
                                font.letterSpacing: procRow.index < 2 ? procRow.nameSize * -0.02 : 0
                            }
                            MText {
                                text: root.ready ? MonitorFormat.text("cpu", procRow.item?.val) : MonitorFormat.dash
                                size: procRow.valSize
                                axes: MonitorStyle.axesValue
                                color: MonitorStyle.tx
                            }
                        }
                    }
                }
            }
        }
    }

    // ── 5. Network Card (3 / 1 / 4 / netEndCol) ─────────────────────────
    DynCard {
        id: netCard
        x: root.gridX(1)
        y: root.gridY(3)
        width: root.gridW(1, root.netEndCol)
        height: root.gridH(3, 4)
        base: MonitorStyle.l1
        clickable: true
        lift: true
        label: Translation.tr("Network")
        onClicked: MonitorStore.go("net")

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            anchors.topMargin: 22
            spacing: 12

            RowLayout {
                Layout.fillWidth: false
                Layout.fillHeight: false
                spacing: 10
                MaterialSymbol {
                    text: "swap_vert"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.tx
                }
                MText {
                    text: Translation.tr("Network")
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
            }
            Item { Layout.fillWidth: true }
            RowLayout {
                Layout.fillWidth: false
                Layout.fillHeight: false
                spacing: root.narrow ? 10 : 18

                RowLayout {
                    Layout.fillWidth: false
                    Layout.fillHeight: false
                    spacing: 5
                    MaterialSymbol {
                        text: "arrow_downward"
                        iconSize: 20
                        color: MonitorStyle.p
                    }
                    Reading {
                        text: root.ready ? MonitorFormat.text("net", root.netRxNow) : MonitorFormat.dash
                        widest: "MB/s"
                        size: root.narrow ? 15 : 18
                        axes: MonitorStyle.axesValue
                        color: MonitorStyle.tx
                    }
                }
                RowLayout {
                    visible: !root.hasNpu
                    Layout.fillWidth: false
                    Layout.fillHeight: false
                    spacing: 5
                    MaterialSymbol {
                        text: "arrow_upward"
                        iconSize: 20
                        color: MonitorStyle.t
                    }
                    Reading {
                        text: root.ready ? MonitorFormat.text("net", root.netTxNow) : MonitorFormat.dash
                        widest: "MB/s"
                        size: root.narrow ? 15 : 18
                        axes: MonitorStyle.axesValue
                        color: MonitorStyle.tx
                    }
                }
            }
        }

        HomeNetChart {
            anchors.left: parent.left
            anchors.right: parent.right
            y: 62
            height: Math.max(0, parent.height - y - 18)
            rxSamples: root.netRxSamples
            txSamples: root.netTxSamples
            ready: root.ready
            motion: clock
        }
    }

    // ── 6. Disks Card (3 / diskStartCol / 4 / diskEndCol) ───────────────
    DynCard {
        id: diskCard
        x: root.gridX(root.diskStartCol)
        y: root.gridY(3)
        width: root.gridW(root.diskStartCol, root.diskEndCol)
        height: root.gridH(3, 4)
        base: MonitorStyle.l1
        clickable: true
        lift: true
        label: Translation.tr("Disks")
        onClicked: MonitorStore.go("disk")

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 22
            anchors.bottomMargin: 14
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.leftMargin: 10
                spacing: 10

                MaterialSymbol {
                    text: "hard_drive"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.tx
                }
                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Disks")
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 3

                Repeater {
                    model: root.topVolumes.length
                    delegate: DynCard {
                        id: volRow
                        required property int index
                        readonly property var vol: root.topVolumes[index]
                        readonly property real pct: Math.max(0, Math.min(100, vol?.used ?? 0))

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        base: MonitorStyle.hst
                        tinted: false
                        radii: Shapes.columnRadii(index, root.topVolumes.length, -1, 60)

                        DynCard {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: (volRow.pct / 100) * volRow.width
                            base: volRow.pct > 75 ? MonitorStyle.tc : MonitorStyle.sc
                            tinted: false
                            radii: [volRow.topLeftRadius, 23, 23, volRow.bottomLeftRadius]
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 8

                            MText {
                                Layout.fillWidth: true
                                text: volRow.vol?.name ?? ""
                                size: 16
                                axes: MonitorStyle.axesStrong
                                color: MonitorStyle.tx
                            }
                            MText {
                                text: (volRow.vol?.used ?? 0) + "%"
                                size: 17
                                axes: MonitorStyle.axesValue
                                color: MonitorStyle.tx
                            }
                        }
                    }
                }
            }
        }
    }

    // ── 7. NPU Card (3 / 6 / 4 / 8) ─────────────────────────────────────
    DynCard {
        id: npuCard
        visible: root.hasNpu
        x: root.gridX(6)
        y: root.gridY(3)
        width: root.gridW(6, 8)
        height: root.gridH(3, 4)
        base: MonitorStyle.hst
        clickable: true
        lift: true
        label: "NPU"
        onClicked: MonitorStore.go("npu")

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.topMargin: 22
            anchors.bottomMargin: 22
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 10
                MaterialSymbol {
                    text: "neurology"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.tx
                }
                MText {
                    Layout.fillWidth: true
                    text: "NPU"
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
            }

            MLine {
                Layout.topMargin: 22
                Layout.leftMargin: -2
                text: root.ready ? MonitorFormat.f0(root.npuPct) : MonitorFormat.dash
                unit: root.ready ? "%" : ""
                size: 92
                unitSize: 36
                unitGap: 4
                color: MonitorStyle.tx
            }

            Item { Layout.fillHeight: true }

            MText {
                text: !root.ready ? Translation.tr("Measuring") : root.npuPct < 3 ? Translation.tr("NPU idle") : Translation.tr("In use")
                size: 17
                axes: MonitorStyle.axesValue
                color: MonitorStyle.tx
            }
        }
    }

    // ── 8. Battery Card (3 / 8 / 4 / 10) ────────────────────────────────
    DynCard {
        id: batCard
        visible: root.hasBat
        x: root.gridX(8)
        y: root.gridY(3)
        width: root.gridW(8, 10)
        height: root.gridH(3, 4)
        base: MonitorStyle.mix(MonitorStyle.tc, MonitorStyle.l1, 0.48)
        clickable: true
        lift: true
        label: Translation.tr("Battery")
        onClicked: MonitorStore.go("bat")

        // Wavy liquid fill on the left; top-left and bottom-left corners match the card radius.
        Shape {
            id: batShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            readonly property real w: batCard.width
            readonly property real h: batCard.height
            readonly property real r: batCard.topLeftRadius
            readonly property real rB: batCard.bottomLeftRadius
            readonly property real e: w * 0.82
            readonly property real a: w * 0.04
            readonly property string liqPath: {
                if (w <= 0 || h <= 0)
                    return "";
                const f = v => v.toFixed(1);
                return `M0,${f(r)}Q0,0 ${f(r)},0L${f(e)},0`
                    + `C${f(e + a)},${f(h * 0.10)} ${f(e + a)},${f(h * 0.16)} ${f(e)},${f(h * 0.26)}`
                    + `S${f(e - a)},${f(h * 0.42)} ${f(e)},${f(h * 0.51)}`
                    + `S${f(e + a)},${f(h * 0.68)} ${f(e)},${f(h * 0.77)}`
                    + `S${f(e - a * 0.75)},${f(h * 0.92)} ${f(e)},${f(h)}`
                    + `L${f(rB)},${f(h)}Q0,${f(h)} 0,${f(h - rB)}Z`;
            }

            ShapePath {
                strokeWidth: -1
                fillColor: batCard.hovered ? MonitorStyle.hover(MonitorStyle.tc) : MonitorStyle.tc
                PathSvg { path: batShape.liqPath }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.topMargin: 22
            anchors.bottomMargin: 22
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 10
                MaterialSymbol {
                    text: "battery_5_bar"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.ontc
                }
                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Battery")
                    size: 16
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.ontc
                }
            }

            MLine {
                Layout.topMargin: 22
                Layout.leftMargin: -2
                text: MonitorFormat.f0(root.batPct)
                unit: "%"
                size: root.narrow ? 88 : 104
                unitSize: 42
                unitGap: 4
                color: MonitorStyle.ontc
            }

            Item { Layout.fillHeight: true }

            MText {
                text: root.batMode === "charging"
                    ? Translation.tr("Charging")
                    : root.batMode === "held"
                        ? Translation.tr("Plugged in")
                        : MonitorFormat.duration(MonitorDevices.batteryLeft)
                size: 17
                axes: MonitorStyle.axesValue
                color: MonitorStyle.ontc
            }
        }
    }
}
