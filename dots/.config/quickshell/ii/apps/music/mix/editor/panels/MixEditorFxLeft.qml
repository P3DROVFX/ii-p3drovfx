// Left panel for Effects tool: Effect 1/2 slot selector, summary of both decks'
// FX chain, effect family tiles, and variant/subdivision chips for the active family.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    property var ed: null

    radius: 28
    color: MusicStyle.colLayer1
    implicitHeight: 196

    readonly property bool editDeckA: root.ed?.curveTarget !== "B"
    readonly property int activeSlot: root.ed ? root.ed.activeFxSlot(root.editDeckA) : 0
    readonly property string activeType: root.ed ? String(root.ed.fxMeta(root.editDeckA, root.activeSlot)?.type || "none") : "none"

    readonly property var families: [
        { id: "none",    label: Translation.tr("None"),    icon: "block",      variants: [{ id: "none", label: "" }] },
        { id: "reverb",  label: "Reverb",                  icon: "waves",      variants: [
            { id: "reverb_out_center", label: Translation.tr("In the center") },
            { id: "reverb_cut_end",    label: Translation.tr("Cut at end") },
            { id: "reverb_out_end",    label: Translation.tr("Fade at end") },
            { id: "freeze",            label: Translation.tr("Freeze") }
        ]},
        { id: "echo",    label: Translation.tr("Echo"),    icon: "graphic_eq", variants: [
            { id: "echo_12_cut_end", label: Translation.tr("½ cut") },
            { id: "echo_12_out_end", label: Translation.tr("½ out") },
            { id: "echo_34_cut_end", label: Translation.tr("¾ cut") },
            { id: "echo_34_out_end", label: Translation.tr("¾ out") },
            { id: "echo_1_cut_end",  label: Translation.tr("1 cut") },
            { id: "echo_1_out_end",  label: Translation.tr("1 out") },
            { id: "dub_echo",        label: "Dub" }
        ]},
        { id: "delay",   label: "Delay",                   icon: "timer",      variants: [
            { id: "delay_12", label: "½" },
            { id: "delay_34", label: "¾" }
        ]},
        { id: "noise",   label: Translation.tr("Noise"),   icon: "blur_on",    variants: [
            { id: "noise_out_end", label: Translation.tr("Rises at end") },
            { id: "downlifter",    label: Translation.tr("Falls") },
            { id: "swell",         label: Translation.tr("Reversed") }
        ]},
        { id: "volume",  label: "Pump",                    icon: "compress",   variants: [
            { id: "volume_pump_18",     label: "⅛" },
            { id: "volume_pump_116",    label: "1/16" },
            { id: "volume_pump_1",      label: Translation.tr("1 beat") },
            { id: "volume_pump_12_inv", label: Translation.tr("½ inverted") },
            { id: "volume_pump_1_inv",  label: Translation.tr("1 inverted") },
            { id: "gate_116",           label: "Gate" }
        ]},
        { id: "roll",    label: "Loop",                    icon: "repeat",     variants: [
            { id: "roll_14", label: "¼" },
            { id: "roll_18", label: Translation.tr("Rise ⅛") },
            { id: "roll_build", label: "½ → 1/16" }
        ]},
        { id: "flanger", label: "Flanger",                 icon: "air",        variants: [
            { id: "flanger", label: Translation.tr("Sweep") },
            { id: "phaser",  label: "Phaser" }
        ]},
        { id: "vinyl",   label: Translation.tr("Vinyl"),   icon: "album",      variants: [
            { id: "vinyl_brake", label: Translation.tr("Brake platter") },
            { id: "spinback",    label: "Spinback" }
        ]},
        { id: "hit",     label: Translation.tr("Hits"),    icon: "bolt",       variants: [
            { id: "impact",      label: Translation.tr("Impact") },
            { id: "snare_build", label: Translation.tr("Snare build") }
        ]},
        { id: "lofi",    label: "Lo-fi",                   icon: "radio",      variants: [
            { id: "radio",    label: Translation.tr("Radio") },
            { id: "bitcrush", label: "Bitcrush" }
        ]}
    ]

    function familyFor(fxId) {
        const s = String(fxId || "none");
        for (let i = 0; i < root.families.length; i++) {
            const f = root.families[i];
            if (f.variants.some(v => v.id === s)) return f;
        }
        return root.families[0];
    }

    function shortFamilyName(fxId) {
        const f = root.familyFor(fxId);
        return f.id === "none" ? "" : f.label;
    }

    function summaryText(isDeckA) {
        if (!root.ed) return Translation.tr("no effect");
        const f1 = root.shortFamilyName(root.ed.fxMeta(isDeckA, 0)?.type);
        const f2 = root.shortFamilyName(root.ed.fxMeta(isDeckA, 1)?.type);
        if (f1 && f2) return f1 + " → " + f2;
        if (f1) return f1;
        if (f2) return f2;
        return Translation.tr("no effect");
    }

    readonly property var activeFamily: root.familyFor(root.activeType)
    readonly property var activeVariants: activeFamily.variants.filter(v => Boolean(v.label))

    function applyType(fxId) {
        if (!root.ed) return;
        const t = root.ed.curveTarget;
        if (t === "A" || t === "both") root.ed.applyFxType(true, fxId, root.ed.fxSlotA);
        if (t === "B" || t === "both") root.ed.applyFxType(false, fxId, root.ed.fxSlotB);
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.topMargin: 16
        anchors.bottomMargin: 16
        spacing: 10

        // Slot switcher + summary
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            MixSegment {
                controlHeight: 36
                innerRadius: 7
                idleColor: MusicStyle.colSecondaryContainer
                idleTextColor: MusicStyle.colOnSecondaryContainer
                idleHoverColor: MusicStyle.colSecondaryContainerHover
                idleActiveColor: MusicStyle.colSecondaryContainerActive
                selectedColor: MusicStyle.colPrimary
                selectedTextColor: MusicStyle.colOnPrimary
                fontSize: 14
                fontWeight: 650
                minItemWidth: 96
                items: [
                    { id: "0", label: Translation.tr("Effect 1") },
                    { id: "1", label: Translation.tr("Effect 2") }
                ]
                selectedId: String(root.activeSlot)
                onPicked: id => root.ed?.setFxSlot(root.ed.curveTarget, parseInt(id, 10))
            }

            Item { Layout.fillWidth: true }

            RowLayout {
                spacing: 4
                MusicText {
                    text: "A"
                    font.pixelSize: 13
                    font.weight: 700
                    color: MusicStyle.colOnSurfaceVariant
                }
                MusicText {
                    text: root.summaryText(true)
                    font.pixelSize: 13
                    font.weight: 450
                    color: MusicStyle.colOnSurfaceVariant
                }
                MusicText {
                    Layout.leftMargin: 6
                    text: "B"
                    font.pixelSize: 13
                    font.weight: 700
                    color: MusicStyle.colOnSurfaceVariant
                }
                MusicText {
                    text: root.summaryText(false)
                    font.pixelSize: 13
                    font.weight: 450
                    color: MusicStyle.colOnSurfaceVariant
                }
            }
        }

        // Effect tiles
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.mixGroupGap

            Repeater {
                model: root.families
                delegate: RippleButton {
                    id: tile
                    required property var modelData
                    readonly property bool active: root.activeFamily.id === String(modelData.id)

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 72
                    buttonRadius: tile.active ? 20 : 10
                    activeFocusOnTab: true

                    Behavior on buttonRadius {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
                    }

                    colBackground: tile.active ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2
                    colBackgroundHover: tile.active ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSurfaceHighHover
                    colRipple: tile.active ? MusicStyle.colSecondaryContainerActive : MusicStyle.colSurfaceHighActive

                    Accessible.name: String(modelData.label)
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: tile.active
                    onClicked: {
                        const firstId = String(tile.modelData.variants[0].id);
                        root.applyType(firstId);
                    }

                    contentItem: ColumnLayout {
                        anchors.fill: parent
                        spacing: 4
                        Item { Layout.fillHeight: true }
                        MusicIcon {
                            Layout.alignment: Qt.AlignHCenter
                            symbol: String(tile.modelData.icon)
                            size: 24
                            filled: MusicStyle.mixIconFilled
                            color: tile.active ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                        }
                        MusicText {
                            Layout.alignment: Qt.AlignHCenter
                            text: String(tile.modelData.label)
                            font.pixelSize: 12
                            axes: MusicStyle.axesMixStyleLabel
                            color: tile.active ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                        }
                        Item { Layout.fillHeight: true }
                    }

                    MusicFocusRing { target: tile }
                }
            }
        }

        // Subdivision / variant chips
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 6

            MixSegment {
                visible: root.activeVariants.length > 0
                controlHeight: 36
                innerRadius: 7
                idleColor: MusicStyle.colSecondaryContainer
                idleTextColor: MusicStyle.colOnSecondaryContainer
                idleHoverColor: MusicStyle.colSecondaryContainerHover
                idleActiveColor: MusicStyle.colSecondaryContainerActive
                selectedColor: MusicStyle.colPrimary
                selectedTextColor: MusicStyle.colOnPrimary
                fontSize: 13
                fontWeight: 650
                minItemWidth: root.width < 520 ? 44 : 60
                sidePadding: root.width < 520 ? 7 : 14
                items: root.activeVariants
                selectedId: root.activeType
                onPicked: id => root.applyType(id)
            }

            Item { Layout.fillWidth: true }
        }
    }
}
