// Sleek 40px transition seam row between two tracks in Mix mode.
// Matches MixPlaylist and MixEstados: seam thumbnail, name, detail, optional Adjusted tag,
// harmony icon & colour, Δ BPM, chevron. Live state fills with progress and shows %.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "../../MusicMixLogic.js" as MixLogic

Rectangle {
    id: root

    property string playlistId: ""
    property var fromTrack: null
    property var toTrack: null
    property bool activePopover: false

    signal clicked(Item anchorItem)

    readonly property string fromId: String(root.fromTrack?.videoId || "")
    readonly property string toId: String(root.toTrack?.videoId || "")
    readonly property var savedTr: {
        void MusicMix.stateVersion;
        return (root.playlistId && root.fromId && root.toId)
            ? MusicMix.shownTransition(root.playlistId, root.fromId, root.toId)
            : null;
    }
    readonly property var metaA: {
        void MusicMix.analysis.analysisVersion;
        return root.fromId ? MusicMix.analysis.analysisOf(root.fromId) : null;
    }
    readonly property var metaB: {
        void MusicMix.analysis.analysisVersion;
        return root.toId ? MusicMix.analysis.analysisOf(root.toId) : null;
    }
    readonly property bool pendingAnalysis: !root.metaA || !(root.metaA.bpm > 0) || !root.metaB || !(root.metaB.bpm > 0)
    readonly property var disp: MixLogic.transitionDisplay(root.savedTr)
    readonly property var seam: MixLogic.seamCurves(root.savedTr, MusicMix.backend.catalog)
    readonly property var harm: root.bpmInfo.diff >= 40
        ? { id: "drop", label: "Tempo change", icon: "bolt", dist: 0 }
        : (root.metaA?.camelot && root.metaB?.camelot)
        ? MixLogic.pairHarmony(root.savedTr, root.metaA.camelot, root.metaB.camelot)
        : { id: "unknown", label: "", icon: "help_outline", dist: 2 }
    readonly property var bpmInfo: (root.metaA?.bpm > 0 && root.metaB?.bpm > 0)
        ? MixLogic.bpmDiffInfo(root.metaA.bpm, root.metaB.bpm)
        : { diff: 0, label: "" }

    readonly property bool isLive: MusicMix.playback.active
        && MusicMix.playback.inTransition
        && MusicMix.playback.activeFromId === root.fromId
        && MusicMix.playback.activeToId === root.toId
    readonly property real livePct: Math.max(0, Math.min(1, Number(MusicMix.playback.transitionProgress || 0)))

    // Responsive drop priority (brief: Δ -> harmony text -> chevron)
    readonly property bool showDelta: root.width >= 600 && !root.isLive && root.bpmInfo.label.length > 0
    readonly property bool showHarmonyText: root.width >= 480 && !root.isLive && root.harm.label.length > 0
    readonly property bool showHarmonyIcon: root.width >= 400 && !root.isLive && root.harm.id !== "unknown"
    readonly property bool showDetail: root.width >= 440

    readonly property color harmColor: root.harm.id === "clash" ? MusicStyle.colError : MusicStyle.colSubtext

    implicitHeight: 40
    height: 40
    radius: MusicStyle.mixInnerRadius
    color: root.activePopover || hoverHandler.hovered ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer1
    clip: true

    Behavior on color {
        enabled: MusicStyle.animate
        ColorAnimation { duration: MusicStyle.motionFast.duration }
    }

    // Live transition fill bar
    Rectangle {
        visible: root.isLive
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width * root.livePct
        color: MusicStyle.colSecondaryContainer
        opacity: 0.72
        Behavior on width {
            enabled: MusicStyle.animate
            NumberAnimation { duration: 120 }
        }
    }

    HoverHandler {
        id: hoverHandler
        cursorShape: Qt.PointingHandCursor
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked(root)
    }

    Accessible.role: Accessible.Button
    Accessible.name: Translation.tr("%1 transition").arg(root.disp.name)
    activeFocusOnTab: true
    Keys.onReturnPressed: root.clicked(root)
    Keys.onSpacePressed: root.clicked(root)

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.width >= 520 ? 60 : 12
        anchors.rightMargin: 14
        spacing: 12

        // Seam thumbnail (72x28) with real transition curves
        MixSeam {
            Layout.preferredWidth: MusicStyle.mixSeamRowW
            Layout.preferredHeight: MusicStyle.mixSeamRowH
            kind: root.pendingAnalysis ? "pending" : root.seam.kind
            bars: root.seam.bars > 0 ? root.seam.bars : 8
            volA: root.seam.volA
            volB: root.seam.volB
            interp: root.seam.interp
            progress: root.isLive ? root.livePct : -1
            gapColor: root.color
        }

        // Transition name
        MusicText {
            text: root.isLive
                ? Translation.tr("Mixing now")
                : (root.pendingAnalysis ? Translation.tr("No analysis") : MusicStyle.mixStyleName(root.disp))
            font.pixelSize: 14
            font.weight: 700
            color: MusicStyle.colOnSurface
            elide: Text.ElideRight
        }

        // Detail (e.g. "8 bars" / "trims silence at the end")
        MusicText {
            visible: root.showDetail
            text: root.isLive
                ? Translation.tr("The line stays live and shows the percentage")
                : (root.pendingAnalysis ? Translation.tr("Appears while the app listens to the songs") : root.disp.kind === "mix" ? MusicStyle.plural(root.disp.bars, "1 bar", "%1 bars") : Translation.tr(root.disp.detail))
            font.pixelSize: 13
            font.weight: 450
            color: MusicStyle.colSubtext
            elide: Text.ElideRight
            Layout.maximumWidth: 260
        }

        // "Adjusted" badge
        Rectangle {
            visible: !root.isLive && !root.pendingAnalysis && root.disp.adjusted
            implicitWidth: adjLbl.implicitWidth + 18
            implicitHeight: 22
            radius: 11
            color: MusicStyle.colSecondaryContainer

            MusicText {
                id: adjLbl
                anchors.centerIn: parent
                text: Translation.tr("Adjusted")
                font.pixelSize: 12
                font.weight: 700
                color: MusicStyle.colOnSecondaryContainer
            }
        }

        Item { Layout.fillWidth: true }

        // Live percentage readout
        MusicText {
            visible: root.isLive
            text: Math.round(root.livePct * 100) + "%"
            font.pixelSize: 20
            axes: MusicStyle.axesMixNumber
            font.features: MusicStyle.tabular
            color: MusicStyle.colPrimary
        }

        // Harmony indicator
        RowLayout {
            visible: root.showHarmonyIcon
            spacing: 5
            MusicIcon {
                symbol: root.harm.icon
                filled: MusicStyle.mixIconFilled
                size: 17
                color: root.harmColor
            }
            MusicText {
                visible: root.showHarmonyText
                text: root.harm.id === "unknown" ? Translation.tr("No musical key") : Translation.tr(root.harm.label)
                font.pixelSize: 13
                font.weight: 600
                color: root.harmColor
            }
        }

        // Δ BPM
        MusicText {
            visible: root.showDelta
            Layout.preferredWidth: 84
            horizontalAlignment: Text.AlignRight
            text: root.bpmInfo.label === "Same BPM" ? Translation.tr("Same BPM") : root.bpmInfo.label
            font.pixelSize: 13
            font.weight: 450
            font.features: MusicStyle.tabular
            color: MusicStyle.colSubtext
        }

        // Chevron
        MusicIcon {
            visible: !root.isLive
            symbol: "expand_more"
            filled: MusicStyle.mixIconFilled
            size: 20
            color: MusicStyle.colSubtext
            rotation: root.activePopover ? 180 : 0
            Behavior on rotation {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
            }
        }
    }

    MusicFocusRing {
        active: root.activeFocus
        radiusValue: root.radius
    }
}
