import QtQuick
import Quickshell.Widgets
import qs.gallery
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// Every option of the phone, by subject.
Item {
    id: root
    readonly property var category: ToolsOptions.categories.find(c => c.id === ToolsStore.category) ?? ToolsOptions.categories[0]
    readonly property int across: root.width >= 1080 ? 2 : 1
    Follow { topics: ["link", "contacts"] }

    onCategoryChanged: {
        if (!MonitorStyle.still)
            catEnter.restart();
    }
    ParallelAnimation {
        id: catEnter
        NumberAnimation { target: categoryBody; property: "opacity"; from: 0; to: 1; duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
        NumberAnimation { target: catShift; property: "y"; from: 14; to: 0; duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
    }

    // Sections go to the shortest column so far, in reading order.
    readonly property var dealt: {
        const columns = Array.from({ length: root.across }, () => ({ weight: 0, ids: [] }));
        for (const id of root.category.sections) {
            const best = columns.reduce((a, b) => b.weight < a.weight ? b : a);
            best.ids.push(id);
            best.weight += 1.5 + (ToolsOptions.sections[id]?.rows.length ?? 5);
        }
        return columns.map(c => c.ids);
    }
    ClippingRectangle {
        anchors.fill: parent
        topLeftRadius: 24
        topRightRadius: 24
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: "transparent"
        contentUnderBorder: true

        Scroller {
            id: page
            anchors.fill: parent
            spacing: 18
            end: 112
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && contentY > 1
            layer.effect: EdgeFadeMask {
                readonly property real h: Math.max(1, page.height)
                startClear: 0
                startSolid: Math.min(0.05, 18 / h)
                endSolid: 1
                endClear: 1
            }
        Flickable { // the subjects, in one line that scrolls when it has to
            id: tabs
            width: page.width
            height: 48
            contentWidth: Math.max(width, line.implicitWidth)
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            Row {
                id: line
                y: 2
                spacing: 3
                // The names decide the widths; what is left over is shared.
                property int made: 0
                readonly property real spare: {
                    let used = -3;
                    for (let i = 0; i < line.made; i++)
                        used += (names.itemAt(i)?.natural ?? 0) + 3;
                    return Math.max(0, (tabs.width - used) / Math.max(1, names.count));
                }
                Repeater {
                    id: names
                    onItemAdded: line.made++
                    model: ToolsOptions.categories
                    DynCard {
                        id: tab
                        required property var modelData
                        required property int index
                        readonly property bool on: tab.modelData.id === root.category.id
                        readonly property real natural: word.implicitWidth + 63
                        readonly property int last: ToolsOptions.categories.length - 1
                        width: natural + line.spare
                        height: 44
                        radii: tab.on ? 22 : [index === 0 ? 22 : 6, index === last ? 22 : 6, index === last ? 22 : 6, index === 0 ? 22 : 6]
                        base: tab.on ? MonitorStyle.p : MonitorStyle.sc
                        clickable: true
                        label: tab.modelData.name
                        onClicked: ToolsStore.category = tab.modelData.id
                        Row {
                            anchors.centerIn: parent
                            spacing: 7
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: tab.modelData.icon; iconSize: 20; fill: tab.on ? 1 : 0; color: word.color }
                            MText { id: word; anchors.verticalCenter: parent.verticalCenter; text: tab.modelData.name; size: 14.5; axes: MonitorStyle.axesStrong; color: tab.on ? MonitorStyle.onp : MonitorStyle.onsc }
                        }
                    }
                }
            }
        }
        Column {
            id: categoryBody
            width: page.width
            spacing: 22
            transform: Translate { id: catShift }

            Loader {
                width: parent.width
                active: root.category.id === "link"
                visible: active
                height: item?.implicitHeight ?? 0
                sourceComponent: PairCard {}
            }
            Repeater {
                model: root.category.id === "modules" ? ToolsOptions.modules : []
                Column {
                    id: group
                    required property var modelData
                    required property int index
                    width: categoryBody.width
                    spacing: 12
                    Column {
                        x: 6
                        MText { text: group.modelData.name; size: 19; leading: 26; axes: MonitorStyle.axesStrong }
                        MText { text: group.modelData.about; size: 14; leading: 19; color: MonitorStyle.sub }
                    }
                    Grid {
                        id: tiles
                        columns: Math.max(1, Math.floor((categoryBody.width + 10) / 260))
                        spacing: 10
                        Repeater {
                            model: group.modelData.list
                            ModuleTile {
                                required property var modelData
                                required property int index
                                width: (categoryBody.width - 10 * (tiles.columns - 1)) / tiles.columns
                                spec: modelData
                                turn: index + group.index
                            }
                        }
                    }
                }
            }
            Row {
                id: columns
                spacing: 24
                Repeater {
                    model: root.dealt
                    Column {
                        id: column
                        required property var modelData
                        width: (categoryBody.width - 24 * (root.across - 1)) / root.across
                        spacing: 26
                        Repeater {
                            model: column.modelData
                            OptionSection {
                                required property string modelData
                                width: column.width
                                section: modelData
                            }
                        }
                    }
                }
            }
        }
        }
    }
}
