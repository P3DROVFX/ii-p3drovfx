import QtQuick
import QtQuick.Layouts
import qs.monitor
import qs.services

/**
 * The hardware card of a part: drawing on the left, name, about line and up to five facts on the
 * right. Follows the container queries of monitor.css (760 px and 460 px).
 */
DynCard {
    id: root
    property var part: null

    readonly property alias drawing: art
    readonly property bool failing: !!(root.part?.failing)
    readonly property bool removable: !!(root.part?.removable) && MonitorDevices.state(root.part) !== "sleep" && MonitorDevices.state(root.part) !== "noread" && MonitorDevices.state(root.part) !== "off" && MonitorDevices.state(root.part) !== "nocable"
    readonly property var facts: {
        MonitorData.beat;
        return root.part ? MonitorDevices.facts(root.part) : [];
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
    readonly property real level: root.part?.kind === "bat" ? (MonitorDevices.value(root.part) ?? 0) : 100

    // Container query breakpoints matching ref/monitor.css
    readonly property bool narrow: root.width <= 760
    readonly property bool tiny: root.width <= 460
    readonly property var visibleFacts: root.narrow ? root.facts.slice(0, 4) : root.facts.slice(0, 5)
    readonly property bool sparseRow: !root.narrow && (root.visibleFacts.length === 2 || root.visibleFacts.length === 3)

    // The value size at which one row holds every fact, 0 when none does: then the facts take
    // the two-column grid of a narrow card. An address or a translated word is as long as it is.
    readonly property real factGap: 18
    readonly property real artWidth: root.narrow ? root.width * 0.32 : Math.min(root.width * 0.38, 340)
    // From the card, not from the column: a row that does not fit widens its own column.
    readonly property real factRoom: root.width - 32 - 36 - 52 - root.artWidth
    readonly property int factSize: {
        if (root.narrow)
            return 0;
        const cells = [];
        let gaps = 0;
        for (let i = 0; i < factRuler.count; i++) {
            const cell = factRuler.itemAt(i);
            if (!cell)
                return 23;
            cells.push([cell.labelWidth, cell.valueWidth]);
            gaps += i > 0 ? (root.sparseRow ? 64 : root.factGap) : 0;
        }
        for (let size = 23; size >= 18; size--) {
            if (gaps + cells.reduce((sum, c) => sum + Math.max(c[0], Math.ceil(c[1] * size / 23)), 0) <= root.factRoom)
                return size;
        }
        return 0;
    }
    readonly property bool factGrid: root.factSize === 0

    Repeater {
        id: factRuler
        model: root.narrow ? 0 : root.visibleFacts.length
        delegate: Item {
            required property int index
            readonly property var fact: root.visibleFacts[index] ?? ({ label: "", value: "" })
            readonly property real labelWidth: rulerLabel.implicitWidth
            readonly property real valueWidth: rulerValue.implicitWidth
            visible: false
            MText { id: rulerLabel; text: parent.fact.label ?? ""; size: 14; axes: MonitorStyle.axesText }
            MText { id: rulerValue; text: parent.fact.value ?? ""; size: 23; axes: MonitorStyle.axesValue; font.letterSpacing: 23 * -0.01 }
        }
    }

    base: root.failing ? MonitorStyle.erc : MonitorStyle.sc
    radii: MonitorStyle.radiusHero
    height: MonitorStyle.hero
    implicitHeight: MonitorStyle.hero
    Accessible.name: Translation.tr("Part")

    readonly property color fg: root.failing ? MonitorStyle.tx : MonitorStyle.onsc

    RowLayout {
        anchors.fill: parent
        anchors.topMargin: root.tiny ? 22 : root.narrow ? 24 : 26
        anchors.bottomMargin: root.tiny ? 22 : root.narrow ? 24 : 26
        anchors.leftMargin: root.tiny ? 24 : root.narrow ? 28 : 32
        anchors.rightMargin: root.tiny ? 24 : root.narrow ? 28 : 36
        spacing: root.tiny ? 0 : root.narrow ? 32 : 52

        Item {
            visible: !root.tiny
            Layout.fillWidth: false
            Layout.fillHeight: false
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: root.artWidth
            Layout.preferredHeight: root.narrow ? 150 : 180

            PartArt {
                id: art
                anchors.fill: parent
                art: root.part?.art ?? ""
                surface: root.base
                cores: root.cores
                level: root.level
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            MText {
                Layout.fillWidth: true
                Layout.topMargin: root.narrow ? 0 : 8
                Layout.rightMargin: root.removable ? 44 : 0
                text: root.part?.name ?? ""
                size: root.tiny ? 27 : root.narrow ? 29 : 44
                leading: Math.round((root.tiny ? 27 : root.narrow ? 29 : 44) * 1.02)
                axes: MonitorStyle.axesWide
                color: root.fg
                wrapMode: root.tiny ? Text.WordWrap : Text.NoWrap
                elide: root.tiny ? Text.ElideNone : Text.ElideRight
                font.letterSpacing: (root.tiny ? 27 : root.narrow ? 29 : 44) * -0.03
            }
            MText {
                Layout.fillWidth: true
                Layout.topMargin: root.narrow ? 6 : 9
                Layout.rightMargin: root.removable ? 44 : 0
                text: root.part?.accessory ? MonitorDevices.chargedText(root.part) : root.part?.about ?? ""
                size: root.narrow ? 15 : 17
                leading: root.narrow ? 20 : 23
                axes: MonitorStyle.axesText
                color: root.fg
                wrapMode: Text.WordWrap
            }

            Item { Layout.fillHeight: true }

            // Wide mode: single row
            RowLayout {
                visible: !root.factGrid
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.bottomMargin: 4
                spacing: root.sparseRow ? 64 : 0

                Repeater {
                    model: root.visibleFacts.length
                    delegate: RowLayout {
                        required property int index
                        readonly property var fact: root.visibleFacts[index] ?? ({ label: "", value: "" })
                        Layout.fillWidth: !root.sparseRow && index < root.visibleFacts.length - 1
                        Layout.fillHeight: false
                        spacing: 0

                        ColumnLayout {
                            Layout.fillWidth: false
                            Layout.fillHeight: false
                            spacing: 3

                            MText {
                                text: fact.label ?? ""
                                size: 14
                                leading: 19
                                axes: MonitorStyle.axesText
                                color: root.fg
                            }
                            MText {
                                text: fact.value ?? ""
                                size: root.factSize || 23
                                leading: 28
                                axes: MonitorStyle.axesValue
                                color: root.fg
                                font.letterSpacing: size * -0.01
                            }
                        }
                        Item {
                            visible: !root.sparseRow && index < root.visibleFacts.length - 1
                            Layout.fillWidth: true
                            Layout.minimumWidth: root.factGap
                        }
                    }
                }
            }

            // Narrow / tiny mode: 2-column grid (up to 4 facts)
            GridLayout {
                visible: root.factGrid
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.bottomMargin: 4
                columns: 2
                columnSpacing: 18
                rowSpacing: 10

                Repeater {
                    model: root.visibleFacts.length
                    delegate: ColumnLayout {
                        required property int index
                        readonly property var fact: root.visibleFacts[index] ?? ({ label: "", value: "" })
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        spacing: 3

                        MText {
                            Layout.fillWidth: true
                            text: fact.label ?? ""
                            size: 14
                            leading: 19
                            axes: MonitorStyle.axesText
                            color: root.fg
                        }
                        MText {
                            Layout.fillWidth: true
                            text: fact.value ?? ""
                            size: 20
                            leading: 24
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 13
                            axes: MonitorStyle.axesValue
                            color: root.fg
                            font.letterSpacing: 20 * -0.01
                        }
                    }
                }
            }
        }
    }

    IconButton {
        visible: root.removable
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 18
        anchors.topMargin: 18
        icon: "eject"
        filled: true
        base: MonitorStyle.p
        iconColor: MonitorStyle.onp
        label: Translation.tr("Eject")
        onClicked: if (root.part) MonitorStore.eject(root.part)
    }
}
