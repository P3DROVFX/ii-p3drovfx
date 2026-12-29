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

    readonly property var styleDefs: MixNames.styles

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

                    // Room for the whole name, whatever the language.
                    width: Math.max(70, card.fitWidth, styleLabel.implicitWidth + 12)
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
                            id: styleLabel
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
