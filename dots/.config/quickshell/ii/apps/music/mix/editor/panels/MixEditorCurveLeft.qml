// Left curve panel: grid of real sub-preset cards from the catalog (Volume, EQ, Filter)
// with two-line curve drawings, including "By hand" for custom curves.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    property var ed: null
    readonly property string kind: root.ed?.tool === "eq" ? "eq" : (root.ed?.tool === "filter" ? "filter" : "volume")

    radius: 28
    color: MusicStyle.colLayer1
    implicitHeight: Math.max(194, grid.implicitHeight + 32)

    readonly property var presets: {
        if (root.kind === "eq") {
            return [
                { id: "none",            label: Translation.tr("Flat") },
                { id: "center_bass",     label: Translation.tr("Center bass") },
                { id: "start_bass_swap", label: Translation.tr("Early bass") },
                { id: "end_bass_swap",   label: Translation.tr("Late bass") },
                { id: "quick_bass_cut",  label: Translation.tr("Quick cut") },
                { id: "long_bass_cut",   label: Translation.tr("Long cut") },
                { id: "bass_fade_out",   label: Translation.tr("Bass out") },
                { id: "start_fade_out",  label: Translation.tr("A fades early") },
                { id: "3_band_fade",     label: Translation.tr("Three bands") },
                { id: "custom",          label: Translation.tr("By hand") }
            ];
        }
        if (root.kind === "filter") {
            return [
                { id: "none",           label: Translation.tr("No filter") },
                { id: "lpf_out",        label: Translation.tr("A muffles") },
                { id: "lpf_in",         label: Translation.tr("B opens") },
                { id: "hpf_out",        label: Translation.tr("A thins") },
                { id: "hpf_in",         label: Translation.tr("B gains bass") },
                { id: "lpf_in_hpf_out", label: Translation.tr("Muffle & thin") },
                { id: "lpf_in_lpf_out", label: Translation.tr("Muffle both") },
                { id: "hpf_in_hpf_out", label: Translation.tr("Thin both") },
                { id: "hpf_in_lpf_out", label: Translation.tr("Thin & muffle") },
                { id: "hpf_half_out",   label: Translation.tr("A thins late") },
                { id: "noise_out_end",  label: Translation.tr("Noise at end") }
            ];
        }
        return [
            { id: "smooth_crossfade", label: Translation.tr("Smooth cross") },
            { id: "crossfade",        label: Translation.tr("Linear cross") },
            { id: "overlap",          label: Translation.tr("Overlap") },
            { id: "fade_in_fade_out", label: Translation.tr("Fade & enter") },
            { id: "cut_in_fade_out",  label: Translation.tr("Hard enter") },
            { id: "fade_in_cut_out",  label: Translation.tr("Hard exit") },
            { id: "fade_in_fast_out", label: Translation.tr("Fast exit") },
            { id: "center_cut",       label: Translation.tr("Center cut") },
            { id: "custom",           label: Translation.tr("By hand") }
        ];
    }

    readonly property string activeId: {
        if (!root.ed) return "custom";
        if (root.kind === "eq") return String(root.ed.eqPreset || "custom");
        if (root.kind === "filter") return String(root.ed.filterPreset || "custom");
        return String(root.ed.volumePreset || "custom");
    }

    function curvesFor(presetId) {
        if (!root.ed) return { a: [[0, 0.5], [1, 0.5]], b: [[0, 0.5], [1, 0.5]], interp: "smooth" };
        const cat = root.ed.catalog;
        if (presetId === "custom") {
            if (root.kind === "eq") {
                return {
                    a: root.ed.curvePointsFor("a_" + root.ed.eqBand),
                    b: root.ed.curvePointsFor("b_" + root.ed.eqBand),
                    interp: root.ed.activeCurveDefaultInterp()
                };
            }
            if (root.kind === "filter") {
                return {
                    a: root.ed.curvePointsFor("filter_a"),
                    b: root.ed.curvePointsFor("filter_b"),
                    interp: root.ed.activeCurveDefaultInterp()
                };
            }
            return {
                a: root.ed.curvePointsFor("vol_a"),
                b: root.ed.curvePointsFor("vol_b"),
                interp: root.ed.activeCurveDefaultInterp()
            };
        }
        if (root.kind === "eq") {
            const p = cat?.equalizers?.[presetId];
            return {
                a: p?.a_low || [[0, 0.5], [1, 0.5]],
                b: p?.b_low || [[0, 0.5], [1, 0.5]],
                interp: "smooth"
            };
        }
        if (root.kind === "filter") {
            const p = cat?.filter_subpresets?.[presetId];
            return {
                a: p?.filter_a || [[0, 0.5], [1, 0.5]],
                b: p?.filter_b || [[0, 0.5], [1, 0.5]],
                interp: "smooth"
            };
        }
        const p = cat?.volume_subpresets?.[presetId];
        return {
            a: p?.vol_a || [[0, 1], [1, 0]],
            b: p?.vol_b || [[0, 0], [1, 1]],
            interp: p?.interp || "smooth"
        };
    }

    GridLayout {
        id: grid
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        columns: root.width < 380 ? 3 : (root.width < 480 ? 4 : 6)
        columnSpacing: MusicStyle.mixGroupGap
        rowSpacing: MusicStyle.mixGroupGap

        Repeater {
            model: root.presets
            delegate: RippleButton {
                id: card
                required property var modelData
                readonly property string presetId: String(modelData.id)
                readonly property bool active: root.activeId === presetId
                readonly property var crv: root.curvesFor(presetId)

                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: 78
                buttonRadius: card.active ? 20 : 10
                activeFocusOnTab: true

                Behavior on buttonRadius {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
                }

                colBackground: card.active ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2
                colBackgroundHover: card.active ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSurfaceHighHover
                colRipple: card.active ? MusicStyle.colSecondaryContainerActive : MusicStyle.colSurfaceHighActive

                Accessible.name: String(modelData.label)
                Accessible.role: Accessible.RadioButton
                Accessible.checked: card.active
                onClicked: root.ed?.applySubpreset(root.kind, card.presetId)

                contentItem: Item {
                    anchors.fill: parent

                    MixEditorMiniCurve {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 9
                        width: Math.min(84, parent.width - 8)
                        height: 40
                        curveA: card.crv.a
                        curveB: card.crv.b
                        interp: card.crv.interp
                    }

                    MusicText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 9
                        anchors.leftMargin: 1
                        anchors.rightMargin: 1
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: String(card.modelData.label)
                        font.pixelSize: 12
                        axes: MusicStyle.axesMixStyleLabel
                        color: card.active ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                    }
                }

                MusicFocusRing { target: card }
            }
        }
    }
}
