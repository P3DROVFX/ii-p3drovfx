pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.services
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// CPU thread load: wavy cookies (normal or grouped by core type) or dots above 64 threads.
Rectangle {
    id: root
    property var part: null

    readonly property var cpus: root.part?.cpus ?? []
    readonly property var groups: root.part?.groups ?? []
    readonly property int threads: root.part?.threads ?? root.cpus.length
    readonly property bool isGrp: root.groups.length > 1
    readonly property bool isMany: !root.isGrp && root.threads > 64
    readonly property bool isNorm: !root.isGrp && !root.isMany
    readonly property int normCols: root.threads <= 4 ? 2 : root.threads <= 16 ? 4 : 8
    readonly property int normRows: Math.max(1, Math.ceil(root.threads / root.normCols))

    // Quantise petal depth into 6 cached paths so Shapes never rebuild geometry every tick.
    readonly property var cookiePaths: {
        const pts = root.threads > 16 ? 36 : 72;
        const out = [];
        for (let s = 0; s < 6; s++) {
            const l = s / 5;
            out.push(Shapes.petals(9, 0.015 + 0.085 * l, pts));
        }
        return out;
    }

    function threadLoad(cpuNum: int): real {
        MonitorData.beat;
        if (!MonitorData.ready)
            return 0.05;
        const arr = MonitorData.tick?.threads ?? [];
        const raw = cpuNum >= 0 && cpuNum < arr.length ? arr[cpuNum] : 0;
        return Math.max(0.05, Math.min(1, Number(raw || 0) / 100));
    }

    function depthStep(l: real): int {
        return Math.max(0, Math.min(5, Math.round(l * 5)));
    }

    readonly property int busyCount: {
        MonitorData.beat;
        if (!root.isMany || !MonitorData.ready)
            return 0;
        let n = 0;
        for (let i = 0; i < root.cpus.length; i++) {
            if (root.threadLoad(root.cpus[i]) > 0.5)
                n++;
        }
        return n;
    }

    implicitWidth: MonitorStyle.aside
    implicitHeight: 292
    radius: 28
    color: MonitorStyle.l1

    // One thread cell: background circle + animated wavy cookie Shape.
    component ThreadCookie: Item {
        id: tc
        property int cpuNum: 0
        readonly property real load: root.threadLoad(tc.cpuNum)
        readonly property int step: root.depthStep(tc.load)
        readonly property real cellSize: Math.max(1, Math.min(tc.width, tc.height))

        Rectangle {
            anchors.centerIn: parent
            width: tc.cellSize
            height: tc.cellSize
            radius: width / 2
            color: MonitorStyle.hst
        }

        Item {
            id: animWrap
            anchors.centerIn: parent
            width: tc.cellSize
            height: tc.cellSize
            scale: 0.26 + 0.74 * Math.sqrt(tc.load)
            Behavior on scale {
                enabled: !MonitorStyle.still && MonitorData.live
                ScaleAnimator {
                    duration: Math.min(MonitorStyle.slow, MonitorData.interval)
                    easing.type: Easing.OutCubic
                }
            }

            Shape {
                x: animWrap.width / 2
                y: animWrap.height / 2
                scale: animWrap.width / 100
                transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: -1
                    fillColor: tc.load > 0.84 ? MonitorStyle.t : MonitorStyle.p
                    PathSvg { path: root.cookiePaths[tc.step] }
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 20
        anchors.bottomMargin: 20
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        spacing: 0

        MLine {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            text: Translation.tr("%1 threads").arg(root.threads)
            size: 22
            axes: MonitorStyle.axesWide
            tightness: 0.94
            spacing: -0.03
        }

        // Normal grid (<= 64 threads, single core type)
        MText {
            visible: root.isNorm
            Layout.fillWidth: true
            text: Translation.tr("Bigger is busier")
            size: 14
            leading: 19
            color: MonitorStyle.sub
        }

        GridLayout {
            visible: root.isNorm
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 12
            columns: root.normCols
            rowSpacing: 6
            columnSpacing: 6

            Repeater {
                model: root.isNorm ? root.cpus.length : 0
                ThreadCookie {
                    required property int index
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    cpuNum: root.cpus[index] ?? index
                }
            }
        }

        // Grouped by core type (hybrid CPUs)
        ColumnLayout {
            id: grpList
            visible: root.isGrp
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 8
            spacing: 0

            Repeater {
                model: root.isGrp ? root.groups.length : 0
                Item {
                    id: grpItem
                    required property int index
                    readonly property var grp: root.groups[index] ?? ({ name: "", cpus: [] })
                    readonly property int count: grp.cpus ? grp.cpus.length : 0
                    readonly property int cols: count > 8 ? Math.ceil(count / 2) : 8
                    readonly property int rows: Math.max(1, Math.ceil(count / cols))

                    Layout.fillWidth: true
                    Layout.fillHeight: grpItem.index < root.groups.length - 1
                    Layout.minimumHeight: grpCol.implicitHeight
                    implicitHeight: grpCol.implicitHeight

                    ColumnLayout {
                        id: grpCol
                        width: parent.width
                        spacing: 5

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            spacing: 6

                            MText {
                                Layout.fillWidth: true
                                text: grpItem.grp.name ?? ""
                                size: 14
                                leading: 18
                                axes: MonitorStyle.axesStrong
                            }
                            MText {
                                text: String(grpItem.count)
                                size: 14
                                leading: 18
                                axes: MonitorStyle.axesStrong
                            }
                        }

                        Grid {
                            id: grpGrid
                            Layout.fillWidth: true
                            columns: grpItem.cols
                            rowSpacing: 5
                            columnSpacing: 5
                            readonly property real cellW: (width - (grpItem.cols - 1) * columnSpacing) / grpItem.cols

                            Repeater {
                                model: grpItem.count
                                ThreadCookie {
                                    required property int index
                                    width: grpGrid.cellW
                                    height: grpGrid.cellW
                                    cpuNum: grpItem.grp.cpus[index] ?? 0
                                }
                            }
                        }
                    }
                }
            }

            // Spacer between groups to emulate CSS justify-content: space-between
            Item {
                visible: root.groups.length === 1
                Layout.fillHeight: true
            }
        }

        // More than 64 threads: 16-column dot matrix
        MText {
            visible: root.isMany
            Layout.fillWidth: true
            text: Translation.tr("Darker is busier")
            size: 14
            leading: 19
            color: MonitorStyle.sub
        }

        Item {
            visible: root.isMany
            Layout.fillWidth: true
            Layout.fillHeight: true

            Grid {
                id: dotsGrid
                anchors.centerIn: parent
                width: parent.width
                columns: 16
                spacing: 4
                readonly property real dotSize: (width - (columns - 1) * spacing) / columns

                Repeater {
                    model: root.isMany ? root.cpus.length : 0
                    Rectangle {
                        required property int index
                        readonly property real load: root.threadLoad(root.cpus[index] ?? index)
                        width: dotsGrid.dotSize
                        height: dotsGrid.dotSize
                        radius: width / 2
                        color: load > 0.84 ? MonitorStyle.t : MonitorStyle.mix(MonitorStyle.p, MonitorStyle.hst, 0.08 + 0.92 * load)
                        Behavior on color {
                            enabled: !MonitorStyle.still && MonitorData.live
                            ColorAnimation { duration: MonitorStyle.spatial }
                        }
                    }
                }
            }
        }

        MText {
            visible: root.isMany
            Layout.fillWidth: true
            text: Translation.tr("%1 above half").arg(root.busyCount)
            size: 15
            leading: 20
            axes: MonitorStyle.axesStrong
        }
    }
}
