pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "../../MusicMixLogic.js" as MixLogic
import "../ui"

// "Join with" 7-style morphing radio strip for immediate live mixing.
RowLayout {
    id: root

    property string selectedPreset: "club_overlap"
    property bool stacked: false
    signal presetSelected(string presetId)

    readonly property var styles: [
        { id: "club_overlap", label: Translation.tr("Club Overlap"), curveId: "club_overlap" },
        { id: "auto",         label: "Auto",         curveId: "dissolve" },
        { id: "drop_build",   label: Translation.tr("Drop Build"),   curveId: "drop_build" },
        { id: "echo_out",     label: Translation.tr("Echo Out"),     curveId: "echo_out" },
        { id: "vinyl_brake",  label: Translation.tr("Vinyl Brake"),  curveId: "slam" },
        { id: "rise",         label: Translation.tr("Rise"),         curveId: "rise" },
        { id: "blend",        label: Translation.tr("Blend"),        curveId: "blend" }
    ]

    function curvesFor(curveId: string): var {
        const cat = MusicMix.backend.catalog;
        const mac = cat?.macros?.[curveId] || cat?.macros?.["smooth_crossfade"] || null;
        if (mac && mac.vol_a && mac.vol_b) {
            return { volA: mac.vol_a, volB: mac.vol_b, interp: "smooth", bars: mac.bars || 8 };
        }
        const vp = (mac && mac.volume_preset) ? mac.volume_preset : "smooth_crossfade";
        const vc = cat?.volume_presets?.[vp] || null;
        if (vc && vc.vol_a && vc.vol_b) {
            return { volA: vc.vol_a, volB: vc.vol_b, interp: vc.interp || "cosine", bars: mac?.bars || 8 };
        }
        if (curveId === "slam") {
            return { volA: [[0, 1], [0.5, 0], [1, 0]], volB: [[0, 0], [0.5, 1], [1, 1]], interp: "step", bars: 1 };
        }
        if (curveId === "drop_build") {
            return { volA: [[0, 1], [0.96, 1], [1, 0]], volB: [[0, 0], [0.68, 1], [1, 1]], interp: "smooth", bars: 4 };
        }
        if (curveId === "echo_out") {
            return { volA: [[0, 1], [0.7, 0.95], [0.88, 0.15], [1, 0]], volB: [[0, 0], [0.65, 1], [1, 1]], interp: "smooth", bars: 4 };
        }
        if (curveId === "club_overlap") {
            return { volA: [[0, 1], [0.78, 1], [1, 0]], volB: [[0, 0], [0.22, 1], [1, 1]], interp: "smooth", bars: 16 };
        }
        if (curveId === "rise" || curveId === "blend") {
            return { volA: [[0, 1], [0.78, 1], [1, 0]], volB: [[0, 0], [0.22, 1], [1, 1]], interp: "smooth", bars: 8 };
        }
        return { volA: [[0, 1], [0.5, 0.45], [0.85, 0], [1, 0]], volB: [[0, 0], [0.15, 0], [0.5, 0.45], [1, 1]], interp: "smooth", bars: 8 };
    }

    spacing: 14

    MusicText {
        Layout.preferredWidth: root.stacked ? -1 : 74
        Layout.alignment: Qt.AlignVCenter
        text: Translation.tr("Join\nwith")
        font.pixelSize: 14
        font.weight: 650
        lineHeightMode: Text.FixedHeight
        lineHeight: 18
        color: MusicStyle.colSubtext
        visible: !root.stacked
    }

    Flickable {
        Layout.fillWidth: true
        implicitHeight: 60
        contentWidth: Math.max(width, stripRow.implicitWidth)
        contentHeight: 60
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Row {
            id: stripRow
            height: 60
            spacing: MusicStyle.mixGroupGap
            width: Math.max(parent.width, implicitWidth)

            Repeater {
                model: root.styles
                delegate: AbstractButton {
                    id: btn
                    required property var modelData
                    required property int index
                    readonly property bool selected: root.selectedPreset === modelData.id
                    readonly property real outerR: 30
                    readonly property real innerR: 8
                    readonly property var curveData: root.curvesFor(modelData.curveId)
                    readonly property color bgColor: btn.selected
                        ? MusicStyle.colPrimary
                        : (btn.hovered ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer2)

                    height: 60
                    width: root.stacked
                        ? Math.max(126, contentRow.implicitWidth + 28)
                        : Math.max(112, (stripRow.width - (root.styles.length - 1) * stripRow.spacing) / root.styles.length)
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    activeFocusOnTab: true
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: btn.selected
                    Accessible.name: btn.modelData.label
                    onClicked: root.presetSelected(btn.modelData.id)

                    HoverHandler { cursorShape: Qt.PointingHandCursor }

                    background: Rectangle {
                        color: btn.bgColor
                        topLeftRadius: btn.selected || btn.index === 0 ? btn.outerR : btn.innerR
                        bottomLeftRadius: btn.selected || btn.index === 0 ? btn.outerR : btn.innerR
                        topRightRadius: btn.selected || btn.index === root.styles.length - 1 ? btn.outerR : btn.innerR
                        bottomRightRadius: btn.selected || btn.index === root.styles.length - 1 ? btn.outerR : btn.innerR

                        Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 180 } }
                        Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
                        Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
                        Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
                        Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }

                        MusicFocusRing {
                            active: btn.visualFocus
                            radiusValue: btn.selected ? btn.outerR : btn.innerR
                        }
                    }

                    contentItem: Item {
                        Row {
                            id: contentRow
                            anchors.centerIn: parent
                            spacing: 8

                            MixSeam {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 56
                                height: 32
                                cornerRadius: 10
                                kind: "mix"
                                bars: btn.curveData.bars
                                volA: btn.curveData.volA
                                volB: btn.curveData.volB
                                interp: btn.curveData.interp
                                deckAColor: MusicStyle.colPrimaryContainer
                                deckBColor: MusicStyle.colTertiaryContainer
                                gapColor: btn.bgColor
                                gapWidth: 2.5
                            }

                            MusicText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: btn.modelData.label
                                font.pixelSize: 13
                                font.weight: 650
                                color: btn.selected ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
