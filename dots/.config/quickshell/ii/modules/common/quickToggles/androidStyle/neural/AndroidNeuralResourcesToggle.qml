pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.resources

NeuralTile {
    id: root

    card.lights: Qt.vector4d(0.26, 0.00, 0.00, 0.98)
    tooltipText: Translation.tr("Neural Resources")
    readonly property bool canOpen: Config.options.monitorApp?.enable ?? true
    actionName: canOpen ? Translation.tr("System Monitor") : ""
    onActivated: GlobalStates.openMonitorApp("home")

    readonly property real gap: Math.round(Math.max(6, Math.min(21, shortSide * 0.084)))
    readonly property bool strip: roomHeight < 75 || roomWidth > roomHeight * 4.7
    readonly property bool portrait: !strip && (roomWidth < 148 || roomHeight > roomWidth * 1.17)
    readonly property bool showDial: !strip && (!portrait || roomHeight >= 145)
    readonly property real diameter: !showDial ? 0 : Math.floor(portrait
        ? Math.min(roomWidth, roomHeight * 0.46) : Math.min(roomHeight, roomWidth * 0.46))
    readonly property int count: Math.max(1, Math.min(4, Math.floor(strip
        ? (roomWidth + gap) / 83 : rows.height / 21)))
    readonly property real rowWidth: strip ? (roomWidth - (count - 1) * gap) / count : rows.width
    readonly property real rowHeight: strip ? roomHeight : rows.height / count
    readonly property bool traceBelow: showDial && rowWidth < 140 && rowHeight >= 67
    readonly property bool traces: showDial && (rowWidth >= 140 || traceBelow)
    readonly property bool details: showDial && rowHeight >= 48
    readonly property bool gpu: count >= 4 && ResourceUsage.gpuVendor !== "unknown"
    property int focusIndex: 0
    readonly property int selected: Math.min(count - 1, focusIndex)
    readonly property var names: [Translation.tr("CPU"), Translation.tr("RAM"), Translation.tr("Disk"),
        gpu ? Translation.tr("GPU") : Translation.tr("Swap")]
    readonly property var icons: ["memory", "memory_alt", "hard_drive", gpu ? "developer_board" : "swap_horiz"]
    readonly property var pages: ["cpu", "mem", "disk", gpu ? "gpu" : "mem"]
    readonly property var tints: [Appearance.colors.colPrimary, Appearance.colors.colTertiary,
        Appearance.colors.colSecondary, Appearance.colors.colOnSurface]
    readonly property var levels: live ? [ResourceUsage.cpuUsage, ResourceUsage.memoryUsedPercentage,
        ResourceUsage.diskUsedPercentage, gpu ? ResourceUsage.gpuUsage : ResourceUsage.swapUsedPercentage] : []

    function level(index: int): real {
        return Math.min(1, Math.max(0, levels[index] || 0));
    }
    function detail(index: int): string {
        if (index === 0)
            return ResourceUsage.cpuTemp > 0 ? Math.round(ResourceUsage.cpuTemp) + "°C" : Translation.tr("Processor");
        if (index === 1)
            return ResourceUsage.kbToGbString(ResourceUsage.memoryUsed)
                + (rowWidth < 132 ? "" : " / " + ResourceUsage.kbToGbString(ResourceUsage.memoryTotal));
        if (index === 2)
            return Math.round(ResourceUsage.diskUsed / 1073741824)
                + (rowWidth < 132 ? "" : " / " + Math.round(ResourceUsage.diskTotal / 1073741824)) + " GB";
        if (gpu)
            return ResourceUsage.gpuTemp > 0 ? Math.round(ResourceUsage.gpuTemp) + "°C" : Translation.tr("Graphics");
        return ResourceUsage.kbToGbString(ResourceUsage.swapUsed)
            + (rowWidth < 132 ? "" : " / " + ResourceUsage.kbToGbString(ResourceUsage.swapTotal));
    }

    ResourceMetricRequests {
        active: root.polling
        metrics: ({
            disk: root.count >= 3,
            swap: root.count >= 4 && !root.gpu,
            temperature: root.details,
            history: root.traces
        })
        // Detection itself needs the GPU request. Keep it while slot four is visible.
        gpu: root.count >= 4
    }

    Item {
        id: dial
        visible: root.showDial
        width: root.diameter
        height: width
        x: root.portrait ? (parent.width - width) / 2 : 0
        y: root.portrait ? 0 : (parent.height - height) / 2
        readonly property real pitch: width * 0.327 / root.count
        Repeater {
            model: root.showDial ? root.count : 0
            delegate: GaugeArc {
                required property int index
                anchors.centerIn: parent
                width: dial.width - index * 2 * dial.pitch
                height: width
                thickness: dial.pitch * (root.selected === index ? 0.86 : 0.60)
                start: -90
                span: 345
                fraction: root.level(index)
                tint: root.tints[index]
                trackOpacity: index === root.selected ? 0.23 : 0.11
                Behavior on thickness {
                    enabled: root.responding
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }

        NeuralInset {
            anchors.centerIn: parent
            width: dial.width * 0.335
            height: width
            light: root.tints[root.selected]
            highlighted: root.lifted
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.icons[root.selected]
                color: parent.ink
                iconSize: Math.round(parent.width * 0.66)
                fill: 1
            }
        }
    }

    Item {
        id: rows
        x: root.showDial && !root.portrait ? root.diameter + root.gap : 0
        y: root.showDial && root.portrait ? root.diameter + root.gap : 0
        width: parent.width - x
        height: parent.height - y
        Repeater {
            model: root.count
            delegate: AbstractButton {
                id: metric
                required property int index
                readonly property color tint: root.tints[index]
                readonly property real level: root.level(index)
                readonly property string percent: Math.round(level * 100) + "%"
                readonly property bool hot: hovered || visualFocus
                readonly property bool mini: root.strip || !root.showDial
                readonly property bool inlineTrace: root.traces && !root.traceBelow
                readonly property real labelSize: Math.max(10, Math.floor(Math.min(19, height * 0.53,
                    width * (inlineTrace ? 0.089 : 0.15))))
                readonly property real symbolSize: mini ? Math.max(0, Math.min(height * 0.86, width * 0.41))
                    : width >= 193 ? Math.min(height * 0.72, 26) : 0

                objectName: "metric" + index
                x: root.strip ? index * (width + root.gap) : 0
                y: root.strip ? 0 : index * height
                width: root.rowWidth
                height: root.rowHeight
                hoverEnabled: true
                padding: 0
                Accessible.name: root.names[index] + " " + percent
                onHotChanged: if (hot) root.focusIndex = index
                onClicked: if (root.canOpen) GlobalStates.openMonitorApp(root.pages[index])
                HoverHandler { cursorShape: root.canOpen ? Qt.PointingHandCursor : Qt.ArrowCursor }

                background: Rectangle {
                    radius: Math.min(height / 2, Appearance.rounding.small)
                    color: Qt.alpha(metric.tint, metric.down ? 0.21 : metric.hot ? 0.1 : 0)
                    border.color: metric.tint
                    border.width: metric.visualFocus ? 1 : 0
                }

                contentItem: Item {
                    Item {
                        id: symbol
                        visible: metric.symbolSize > 0
                        width: metric.symbolSize
                        height: width
                        anchors.verticalCenter: parent.verticalCenter
                        GaugeArc {
                            visible: metric.mini
                            anchors.fill: parent
                            tint: metric.tint
                            fraction: metric.level
                            thickness: Math.max(2, width * 0.09)
                        }
                        MaterialSymbol {
                            anchors.centerIn: parent
                            iconSize: Math.max(1, Math.floor(parent.width * (metric.mini ? 0.55 : 0.92)))
                            text: root.icons[metric.index]
                            color: metric.tint
                            fill: 1
                        }
                    }
                    TileLabel {
                        id: label
                        readonly property bool over: metric.mini && parent.height >= 36
                        visible: !metric.mini || over || parent.width >= 115
                        x: symbol.visible ? symbol.width + 5 : 1
                        width: over ? parent.width - x : Math.min(parent.width * 0.45, Math.max(39, metric.labelSize * 3))
                        height: over ? parent.height * 0.4 : root.traceBelow ? parent.height * 0.31
                            : root.details ? parent.height * 0.58 : parent.height
                        text: root.names[metric.index]
                        fontSizeMode: Text.HorizontalFit
                        font.pixelSize: over ? Math.min(15, Math.max(11, height * 0.6)) : metric.labelSize
                        weight: 700
                        color: metric.tint
                    }
                    TileLabel {
                        id: amount
                        width: Math.max(0, Math.min(parent.width - (label.over || !label.visible ? label.x : label.x + label.width),
                            Math.max(40, metric.labelSize * 3.25)))
                        height: label.over ? parent.height * 0.6 : label.height
                        y: label.over ? label.height : 0
                        x: label.over ? label.x : parent.width - width
                        text: metric.percent
                        horizontalAlignment: label.over ? Text.AlignLeft : Text.AlignRight
                        display: true
                        stretch: 100
                        font.pixelSize: Math.min(24, Math.round(metric.labelSize * 1.32))
                    }
                    Loader {
                        active: root.traces
                        x: root.traceBelow ? 1 : label.x + label.width + 3
                        width: root.traceBelow ? parent.width - 2 : Math.max(0, amount.x - x - 7)
                        height: root.traceBelow ? parent.height * 0.38 : Math.min(35, label.height * 0.8)
                        y: root.traceBelow ? parent.height - height - 4 : (label.height - height) / 2
                        sourceComponent: NeuralTrace {
                            tint: metric.tint
                            level: metric.level
                            samples: !root.live ? [] : metric.index === 0 ? ResourceUsage.cpuUsageHistory
                                : metric.index === 1 ? ResourceUsage.memoryUsageHistory
                                : metric.index === 3 && !root.gpu ? ResourceUsage.swapUsageHistory : []
                        }
                    }
                    TileLabel {
                        visible: root.details
                        x: label.x
                        width: parent.width - x
                        y: label.height
                        height: root.traceBelow ? parent.height * 0.24 : parent.height - y
                        text: visible && root.live ? root.detail(metric.index) : ""
                        fontSizeMode: Text.HorizontalFit
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
            }
        }
    }
}
