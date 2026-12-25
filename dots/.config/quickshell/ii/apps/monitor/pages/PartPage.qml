pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.monitor
import qs.monitor.components
import qs.services

/**
 * The page of one resource (CPU, memory, GPU, NPU, disk, network, battery/accessory):
 * left column holds the chart or state panel above the hardware card + device switcher row;
 * right 300 px aside holds the special block and the top list (except memory, state panels, and
 * accessories).
 *
 * Choosing another device of the same kind moves it: its block grows into the hardware card while
 * the old one shrinks into the block's place, each drawing travelling with its card.
 */
Item {
    id: root
    /// The part on the page. During a switch it stays the old one until its content has faded out.
    property var part: null
    readonly property var wanted: MonitorStore.part
    readonly property bool isMem: root.part?.kind === "mem"
    readonly property bool hasNotice: {
        MonitorData.beat;
        return root.part ? MonitorDevices.notice(root.part) !== null : false;
    }
    readonly property bool hasAside: !root.hasNotice && !!root.part && (!root.part.accessory || MonitorDevices.record(root.part) !== null)

    onWantedChanged: {
        const was = root.part, now = root.wanted;
        if (was && now && was.kind === now.kind && was.id === now.id) {
            root.part = now; // the same device, read again
            return;
        }
        morph.stop();
        if (was && now && was.kind === now.kind && !MonitorStyle.still && root._measure(was, now))
            morph.start();
        else
            root._settle();
    }
    Component.onCompleted: root.part = root.wanted

    function _settle(): void {
        root.part = root.wanted;
        root.veil = 0;
        root.cardVeil = 0;
        root.slide = 0;
        root.travel = -1;
    }

    // ── The switch ──────────────────────────────────────────────────────

    property real veil: 0     // chart and aside out of sight
    property real cardVeil: 0 // the hardware row out of sight, its travelling copies in it
    property real slide: 0
    property real travel: -1  // 0..1 along the way, -1 at rest
    property int way: 1
    property var _rects: null // {hero, block, heroArt, blockArt, target, targetArt, from, to}

    function _rect(item: Item): var {
        if (!item || item.width <= 0)
            return null;
        const p = item.mapToItem(stage, 0, 0);
        return Qt.rect(p.x, p.y, item.width, item.height);
    }
    // The other devices keep their order, so both ends of the way are known before the page changes.
    function _measure(was: var, now: var): bool {
        const all = MonitorStore.parts, shown = all.length > 4 ? 2 : 4;
        const from = all.filter(x => x.id !== was.id).findIndex(x => x.id === now.id);
        const to = all.filter(x => x.id !== now.id).findIndex(x => x.id === was.id);
        if (from < 0 || to < 0 || from >= shown)
            return false; // unplugged, or chosen where it has no block
        const block = root._rect(blocks.cardAt(from)), target = to < shown ? root._rect(blocks.cardAt(to)) : null;
        if (!block)
            return false;
        root.way = all.findIndex(x => x.id === now.id) > all.findIndex(x => x.id === was.id) ? 1 : -1;
        root._rects = { hero: root._rect(hero), heroArt: root._rect(hero.drawing), block: block, blockArt: root._rect(blocks.drawingAt(from)), target: target, targetArt: target ? root._rect(blocks.drawingAt(to)) : null, to: now, from: was };
        return true;
    }
    function _between(a: var, b: var): rect {
        const t = Math.max(0, root.travel);
        return a && b ? Qt.rect(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.width + (b.width - a.width) * t, a.height + (b.height - a.height) * t) : Qt.rect(0, 0, 0, 0);
    }

    SequentialAnimation {
        id: morph
        ScriptAction {
            script: root.travel = 0
        }
        ParallelAnimation {
            NumberAnimation { target: root; property: "travel"; from: 0; to: 1; duration: MonitorStyle.slow; easing.type: Easing.InOutCubic }
            SequentialAnimation {
                ParallelAnimation {
                    NumberAnimation { target: root; property: "veil"; to: 1; duration: MonitorStyle.fast / 2 }
                    NumberAnimation { target: root; property: "cardVeil"; to: 1; duration: MonitorStyle.fast / 2 }
                    NumberAnimation { target: root; property: "slide"; from: 0; to: -20; duration: MonitorStyle.fast / 2; easing.type: Easing.InCubic }
                }
                ScriptAction {
                    script: root.part = root.wanted
                }
                ParallelAnimation {
                    NumberAnimation { target: root; property: "veil"; to: 0; duration: MonitorStyle.slow / 2 }
                    NumberAnimation { target: root; property: "slide"; from: 36; to: 0; duration: MonitorStyle.slow - MonitorStyle.fast / 2; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.decel }
                    SequentialAnimation {
                        // The real cards come back once their copies are all but there.
                        PauseAnimation { duration: MonitorStyle.slow - MonitorStyle.fast * 0.9 }
                        NumberAnimation { target: root; property: "cardVeil"; to: 0; duration: MonitorStyle.fast * 0.8 }
                    }
                }
            }
        }
        ScriptAction {
            script: root._settle()
        }
    }

    // ── The page ────────────────────────────────────────────────────────

    RowLayout {
        anchors.fill: parent
        spacing: MonitorStyle.gap

        // Main column: chart or state panel + hardware row
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: MonitorStyle.gap

            PartNotice {
                visible: root.hasNotice
                Layout.fillWidth: true
                Layout.fillHeight: true
                part: root.part
                opacity: 1 - root.veil
            }

            PartChart {
                visible: !root.hasNotice
                Layout.fillWidth: true
                Layout.fillHeight: true
                part: root.part
                contentOpacity: 1 - root.veil
                contentShift: root.slide * root.way
            }

            // Hardware row: PartHero + optional PartBlocks
            RowLayout {
                id: hwRow
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: MonitorStyle.hero
                spacing: MonitorStyle.gap
                opacity: 1 - root.cardVeil

                PartHero {
                    id: hero
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    part: root.part
                }

                PartBlocks {
                    id: blocks
                    Layout.fillWidth: false
                    Layout.fillHeight: true
                    Layout.preferredWidth: hwRow.width <= 640 ? 168 : 236
                    compact: hwRow.width <= 640
                    part: root.part
                }
            }
        }

        // Aside column (300 px): special block + top list (or full-height PartAside for memory and accessories)
        ColumnLayout {
            readonly property bool tall: root.isMem || !!root.part?.accessory
            visible: root.hasAside
            opacity: 1 - root.veil
            Layout.fillWidth: false
            Layout.fillHeight: true
            Layout.preferredWidth: MonitorStyle.aside
            spacing: MonitorStyle.tight
            Accessible.name: Translation.tr("Details")

            PartAside {
                Layout.fillWidth: true
                Layout.fillHeight: parent.tall
                Layout.preferredHeight: parent.tall ? -1 : 292
                part: root.part
            }

            TopList {
                visible: !parent.tall
                Layout.fillWidth: true
                Layout.fillHeight: false
                part: root.part
            }

            Item {
                visible: !parent.tall
                Layout.fillHeight: true
            }
        }
    }

    // The two cards on their way. They give way to the real ones as those come back.
    Item {
        id: stage
        anchors.fill: parent

        component Traveller: Item {
            id: traveller
            property var a: null
            property var b: null
            property var artA: null
            property var artB: null
            property var device: null
            property bool growing: false
            anchors.fill: parent
            opacity: root.cardVeil

            Rectangle {
                readonly property rect box: root._between(traveller.a, traveller.b)
                visible: !!traveller.b
                x: box.x
                y: box.y
                width: box.width
                height: box.height
                radius: Math.min(height / 2, MonitorStyle.radiusHero)
                color: MonitorStyle.mix(MonitorStyle.sc, MonitorStyle.l1, traveller.growing ? root.travel : 1 - root.travel)

                PartArt {
                    readonly property rect spot: root._between(traveller.artA, traveller.artB)
                    visible: !!traveller.artA && !!traveller.artB
                    x: spot.x - parent.box.x
                    y: spot.y - parent.box.y
                    width: spot.width
                    height: spot.height
                    art: traveller.device?.art ?? ""
                    surface: traveller.growing ? MonitorStyle.sc : MonitorStyle.l1
                    level: traveller.device?.kind === "bat" ? MonitorDevices.value(traveller.device) ?? 0 : 100
                }
            }
        }
        Loader {
            anchors.fill: parent
            active: root.travel >= 0
            sourceComponent: Item {
                Traveller {
                    a: root._rects.hero
                    b: root._rects.target
                    artA: root._rects.heroArt
                    artB: root._rects.targetArt
                    device: root._rects.from
                }
                Traveller {
                    growing: true
                    a: root._rects.block
                    b: root._rects.hero
                    artA: root._rects.blockArt
                    artB: root._rects.heroArt
                    device: root._rects.to
                }
            }
        }
    }
}
