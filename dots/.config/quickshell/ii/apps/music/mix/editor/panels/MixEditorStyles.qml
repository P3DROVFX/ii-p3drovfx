// Horizontal strip of transition style cards with real MixSeam thumbnails.
// Selected card morphs to primary pill; auto-scrolls to keep the active style visible.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Item {
    id: root

    property var ed: null

    implicitWidth: 1244
    implicitHeight: 80

    readonly property var styleDefs: [
        { id: "custom",        label: Translation.tr("By hand"), about: Translation.tr("The curves you drew") },
        { id: "auto",          label: "Auto", about: Translation.tr("Chosen by listening to how A ends and B begins") },
        { id: "club_overlap",  label: "Club Overlap", about: Translation.tr("Long overlap, bass swaps halfway, a touch of reverb") },
        { id: "blend",         label: "Blend", about: Translation.tr("Soft three-band blend, no filter") },
        { id: "rise",          label: "Rise", about: Translation.tr("B opens up while A thins out, bass swaps at the end") },
        { id: "afterglow",     label: "Afterglow", about: Translation.tr("Even crossfade, bass swaps halfway") },
        { id: "echo_out",      label: "Echo Out", about: Translation.tr("A leaves in an echo on the beat, bass cut fast") },
        { id: "drop_build",    label: "Drop Build", about: Translation.tr("A loops, thins out and builds up to the drop") },
        { id: "stutter_tease", label: "Stutter", about: Translation.tr("Chopped volume with a zigzagging filter") },
        { id: "surge",         label: "Surge", about: Translation.tr("Punchy entrance with echo and a noise sweep") },
        { id: "wave",          label: "Wave", about: Translation.tr("The filter sways, with airy reverb") },
        { id: "melt",          label: "Melt", about: Translation.tr("16 bars, A sinks into a deep filter and reverb") },
        { id: "voice_first",   label: "Voice First", about: Translation.tr("For a B that opens singing: its voice in front, A muffled under it") },
        { id: "drift",         label: "Drift", about: Translation.tr("For slow songs: B comes in from the treble down, its bass last") },
        { id: "bridge",        label: "Bridge", about: Translation.tr("A chord of A is held and B grows out of it") },
        { id: "trail",         label: "Trail", about: Translation.tr("The last phrase of A echoes away behind B") },
        { id: "dissolve",      label: "Dissolve", about: Translation.tr("A thins out and washes away in reverb") },
        { id: "slam",          label: "Slam", about: Translation.tr("One-bar cut with an echo tail") },
        { id: "echo_drop",     label: "Echo Drop", about: Translation.tr("A leaves in an echo and B hits on the beat") },
        { id: "roll_drop",     label: "Beat Roll", about: Translation.tr("The beat repeats faster until B drops") },
        { id: "riser_drop",    label: "Riser", about: Translation.tr("Tension and noise until the bass of B arrives") },
        { id: "brake_drop",    label: "Vinyl Brake", about: Translation.tr("A stops like a record and B starts") },
        { id: "pump_blend",    label: "Pump", about: Translation.tr("A pumps with the beat while B comes in") },
        { id: "loop_out",      label: "Loop Out", about: Translation.tr("The last bar of A loops and fades away") },
        { id: "loop_tease",    label: "Loop Tease", about: Translation.tr("A loop of B teases before it is let go") },
        { id: "bass_swap",     label: "Bass Swap", about: Translation.tr("Both songs stay up and only the bass changes hands") },
        { id: "muffle_out",    label: "Undertow", about: Translation.tr("A sinks under water while B takes over the top") },
        { id: "muffle_drop",   label: "Muffle Drop", about: Translation.tr("A is muffled more and more until B hits") },
        { id: "bass_tease",    label: "Bass Tease", about: Translation.tr("The bass of A is pulled out and comes back with B") },
        { id: "door_open",     label: "Next Room", about: Translation.tr("B plays muffled under A, then opens with its bass") },
        { id: "bass_trade",    label: "Bass Trade", about: Translation.tr("The two songs take turns on the bass") },
        { id: "handoff",       label: "Handoff", about: Translation.tr("A darkens and leaves in echoes while B comes in without bass") },
        { id: "dub_out",       label: "Dub Out", about: Translation.tr("A leaves in dark echoes that feed on themselves") },
        { id: "phase_ride",    label: "Phaser", about: Translation.tr("A phaser carries A away over the beat of B") },
        { id: "gate_out",      label: "Gate", about: Translation.tr("A is chopped on the beat until B takes over") },
        { id: "radio_in",      label: "Radio In", about: Translation.tr("B starts like a small radio and opens up") },
        { id: "crush_out",     label: "Crush", about: Translation.tr("A breaks up into digital grit") },
        { id: "wash_out",      label: "Wash Out", about: Translation.tr("A stops and its reverb rings under B") },
        { id: "freeze_out",    label: "Freeze", about: Translation.tr("The last chord of A hangs while B comes in") },
        { id: "spinback_drop", label: "Spinback", about: Translation.tr("The record is pulled back and B hits") },
        { id: "snare_drop",    label: "Snare Build", about: Translation.tr("A snare roll builds up to the drop of B") },
        { id: "impact_drop",   label: "Impact", about: Translation.tr("A cuts out and a deep hit brings B in") },
        { id: "swell_in",      label: "Swell", about: Translation.tr("A reversed swell pulls B in") },
        { id: "fade",          label: "Fade", about: Translation.tr("Plain fade, no beat matching") },
        { id: "no_transition", label: Translation.tr("Hard cut"), about: Translation.tr("B comes in the moment A ends") },
        { id: "no_mix",        label: Translation.tr("No mix"), about: Translation.tr("Both songs play in full") }
    ]

    readonly property string activeStyleId: {
        if (!root.ed) return "auto";
        if (root.ed.isNoMix) return "no_mix";
        if (root.ed.isHardCut) return "no_transition";
        const p = String(root.ed.presetName || "auto");
        if (p === "custom") return "custom";
        return p;
    }

    function _patchFor(id) {
        if (!root.ed) return null;
        if (id === "custom") return root.ed.draft;
        const patches = root.ed.catalog?.patches;
        if (id === "auto") {
            const autoName = String(root.ed.autoInfo?.preset_name || root.ed.autoInfo?.presetName || "club_overlap");
            return patches?.[autoName] || patches?.club_overlap || root.ed.draft;
        }
        return patches?.[id] || null;
    }

    function _seamKind(id) {
        if (id === "no_mix") return "nomix";
        if (id === "no_transition") return "cut";
        return "mix";
    }

    function _ensureSelectedVisible() {
        const idx = root.styleDefs.findIndex(s => s.id === root.activeStyleId);
        if (idx < 0 || !stripFlick.contentItem) return;
        const item = styleRepeater.itemAt(idx);
        if (!item) return;
        const left = item.x;
        const right = item.x + item.width;
        if (left < stripFlick.contentX) {
            stripFlick.contentX = Math.max(0, left - 8);
        } else if (right > stripFlick.contentX + stripFlick.width) {
            stripFlick.contentX = Math.min(Math.max(0, stripFlick.contentWidth - stripFlick.width), right - stripFlick.width + 8);
        }
    }

    onActiveStyleIdChanged: Qt.callLater(root._ensureSelectedVisible)
    onWidthChanged: Qt.callLater(root._ensureSelectedVisible)

    Flickable {
        id: stripFlick
        anchors.fill: parent
        contentWidth: Math.max(width, cardsRow.implicitWidth)
        contentHeight: height
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds

        Row {
            id: cardsRow
            height: parent.height
            spacing: MusicStyle.mixGroupGap

            Repeater {
                id: styleRepeater
                model: root.styleDefs

                delegate: RippleButton {
                    id: card
                    required property var modelData
                    required property int index

                    readonly property string styleId: String(modelData.id)
                    readonly property bool active: root.activeStyleId === styleId
                    readonly property var patch: root._patchFor(styleId)
                    readonly property var volA: card.patch?.curves?.vol_a || [[0, 1], [0.5, 0.707], [1, 0]]
                    readonly property var volB: card.patch?.curves?.vol_b || [[0, 0], [0.5, 0.707], [1, 1]]
                    readonly property string interp: String(card.patch?.curves?.vol_interp || "smooth")
                    readonly property int seamBars: Number(card.patch?.bars ?? 8)
                    readonly property real fitWidth: Math.max(66, (stripFlick.width - 16 * MusicStyle.mixGroupGap) / 17)

                    width: Math.max(70, card.fitWidth)
                    height: 80
                    buttonRadius: card.active ? 22 : 10
                    activeFocusOnTab: true

                    Behavior on buttonRadius {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
                    }

                    colBackground: card.active ? MusicStyle.colPrimary : MusicStyle.colLayer2
                    colBackgroundHover: card.active ? MusicStyle.colPrimaryHover : MusicStyle.colSurfaceHighHover
                    colRipple: card.active ? MusicStyle.colPrimaryActive : MusicStyle.colSurfaceHighActive

                    Accessible.name: String(modelData.label)
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: card.active

                    onClicked: {
                        if (!root.ed) return;
                        if (card.styleId === "custom") {
                            root.ed.setTool(root.ed.tool === "waves" ? "volume" : root.ed.tool);
                            return;
                        }
                        root.ed.applyPreset(card.styleId);
                    }

                    contentItem: Item {
                        anchors.fill: parent

                        MixSeam {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 13
                            width: Math.min(MusicStyle.mixSeamChipW, parent.width - 10)
                            height: MusicStyle.mixSeamChipH
                            cornerRadius: 10
                            kind: root._seamKind(card.styleId)
                            bars: card.seamBars
                            volA: card.volA
                            volB: card.volB
                            interp: card.interp
                            gapColor: card.active ? MusicStyle.colPrimary : MusicStyle.colLayer2
                        }

                        MusicText {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 12
                            anchors.leftMargin: 1
                            anchors.rightMargin: 1
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: String(card.modelData.label)
                            font.pixelSize: 12
                            axes: card.styleId === "club_overlap"
                                ? MusicStyle.axesMixStyleLabelTight
                                : MusicStyle.axesMixStyleLabel
                            color: card.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                        }
                    }

                    MusicToolTip {
                        visible: card.hovered
                        text: String(card.modelData.about)
                    }
                    MusicFocusRing { target: card }
                }
            }
        }
    }
}
