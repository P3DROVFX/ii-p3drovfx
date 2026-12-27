pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic
import "../mix/ui"

// Transition row shown between two consecutive queue tracks when Mix is active.
// Used both in NowPlayingMixQueue (full-page MixFila style) and in NowPlayingQueue panel.
Rectangle {
    id: root

    property var scheme: null
    property bool primaryPage: false     // true on MixFila solid colPrimaryContainer page
    property string playlistId: ""
    property var fromTrack: null
    property var toTrack: null

    readonly property string fromId: String(root.fromTrack?.videoId || "")
    readonly property string toId: String(root.toTrack?.videoId || "")
    readonly property var tr: (root.playlistId && root.fromId && root.toId)
        ? MusicMix.shownTransition(root.playlistId, root.fromId, root.toId) : null
    readonly property var disp: MixLogic.transitionDisplay(root.tr)
    readonly property var seam: MixLogic.seamCurves(root.tr, MusicMix.backend.catalog)
    readonly property bool isNoMix: root.seam.kind === "nomix"
    readonly property bool isCut: root.seam.kind === "cut"
    readonly property int bars: Number(root.seam.bars || 8)
    readonly property string presetName: String(root.disp.preset || "auto")
    readonly property var analysisA: root.fromId ? MusicMix.analysis.analysisOf(root.fromId) : null
    readonly property var analysisB: root.toId ? MusicMix.analysis.analysisOf(root.toId) : null
    readonly property var harmony: MixLogic.pairHarmony(root.tr, root.analysisA?.camelot || "", root.analysisB?.camelot || "")
    readonly property var volCurves: ({ a: root.seam.volA, b: root.seam.volB, interp: root.seam.interp })
    readonly property string labelText: root.isNoMix
        ? Translation.tr("No mix")
        : root.isCut ? Translation.tr("Hard cut")
        : String(root.disp.name || "Auto")
    readonly property string detailText: root.isNoMix
        ? Translation.tr("both play in full")
        : root.isCut ? Translation.tr("no overlap")
        : MusicStyle.plural(root.bars, "1 bar", "%1 bars")
    readonly property string harmonyText: {
        const hid = root.harmony?.id || "";
        if (hid === "harmonic") return Translation.tr("Harmonic");
        if (hid === "matched") return Translation.tr("Key matched");
        if (hid === "drop") return Translation.tr("Tempo change");
        if (hid === "energy") return Translation.tr("Energy shift");
        if (hid === "clash") return Translation.tr("Dissonant");
        return "";
    }
    readonly property color rowBg: root.primaryPage
        ? MusicStyle.mixDark(MusicStyle.colPrimaryContainer, 0.90)
        : MusicStyle.sc(root.scheme, "colLayer2")
    readonly property color ink: root.primaryPage
        ? MusicStyle.colOnPrimaryContainer
        : MusicStyle.sc(root.scheme, "colOnSurface")
    readonly property color subInk: root.primaryPage
        ? MusicStyle.colOnPrimaryContainer
        : MusicStyle.sc(root.scheme, "colSubtext")

    implicitHeight: root.primaryPage ? 40 : 34
    radius: root.primaryPage ? 8 : MusicStyle.radiusTiny
    color: root.rowBg

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.primaryPage ? 16 : 10
        anchors.rightMargin: 6
        spacing: root.primaryPage ? 12 : 8

        MixSeam {
            Layout.preferredWidth: root.primaryPage ? 72 : 54
            Layout.preferredHeight: root.primaryPage ? 26 : 22
            kind: root.isNoMix ? "nomix" : (root.isCut ? "cut" : "mix")
            bars: root.bars
            volA: root.volCurves.a
            volB: root.volCurves.b
            interp: root.volCurves.interp
            cornerRadius: root.primaryPage ? 9 : 6
            deckAColor: root.primaryPage ? MusicStyle.colOnPrimaryContainer : MusicStyle.colPrimaryContainer
            deckBColor: MusicStyle.colTertiaryContainer
            gapColor: root.rowBg
            gapWidth: root.primaryPage ? 2.5 : 2.0
        }

        // Transition name (click opens editor)
        Item {
            Layout.preferredWidth: trLabel.implicitWidth
            Layout.preferredHeight: parent.height
            MusicText {
                id: trLabel
                anchors.verticalCenter: parent.verticalCenter
                text: root.labelText
                font.pixelSize: root.primaryPage ? 15 : 13
                font.weight: 700
                color: root.ink
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (root.playlistId && root.fromTrack && root.toTrack) {
                    MusicMix.openEditor(root.playlistId, root.fromTrack, root.toTrack);
                }
            }
        }

        MusicText {
            visible: root.detailText.length > 0 && root.width > 220
            Layout.maximumWidth: 260
            text: root.detailText
            font.pixelSize: root.primaryPage ? 14 : 12
            font.weight: 450
            color: root.subInk
            elide: Text.ElideRight
        }

        Item { Layout.fillWidth: true }

        MusicText {
            visible: root.harmonyText.length > 0 && root.width > 520
            text: root.harmonyText
            font.pixelSize: root.primaryPage ? 14 : 12
            font.weight: 600
            color: root.harmony?.id === "clash" && !root.primaryPage
                ? MusicStyle.colError : root.subInk
        }

        RippleButton {
            id: editBtn
            Layout.preferredWidth: root.primaryPage ? 44 : 32
            Layout.preferredHeight: root.primaryPage ? 36 : 28
            buttonRadius: 18
            colBackground: "transparent"
            colBackgroundHover: root.primaryPage
                ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.14)
                : MusicStyle.colSurfaceHigh
            Accessible.name: Translation.tr("Edit transition")
            onClicked: if (root.playlistId && root.fromTrack && root.toTrack) {
                MusicMix.openEditor(root.playlistId, root.fromTrack, root.toTrack);
            }
            contentItem: MusicIcon {
                anchors.centerIn: parent
                symbol: "tune"
                filled: MusicStyle.mixIconFilled
                size: root.primaryPage ? 20 : 17
                color: root.ink
            }
            MusicToolTip { text: Translation.tr("Edit transition") }
            MusicFocusRing { target: editBtn; radiusValue: 18; ringColor: root.ink }
        }

        RippleButton {
            id: linkBtn
            Layout.preferredWidth: root.primaryPage ? 44 : 32
            Layout.preferredHeight: root.primaryPage ? 36 : 28
            buttonRadius: 18
            colBackground: "transparent"
            colBackgroundHover: root.primaryPage
                ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.14)
                : MusicStyle.colSurfaceHigh
            Accessible.name: root.isNoMix
                ? Translation.tr("Mix with %1").arg(root.toTrack?.title || "")
                : Translation.tr("No mix before %1").arg(root.toTrack?.title || "")
            onClicked: if (root.playlistId && root.fromId && root.toId) {
                MusicMix.toggleNoMix(root.playlistId, root.fromId, root.toId);
            }
            contentItem: MusicIcon {
                anchors.centerIn: parent
                symbol: root.isNoMix ? "link" : "link_off"
                filled: MusicStyle.mixIconFilled
                size: root.primaryPage ? 20 : 17
                color: root.ink
            }
            MusicToolTip {
                text: root.isNoMix ? Translation.tr("Restore mix") : Translation.tr("Skip mix for this pair")
            }
            MusicFocusRing { target: linkBtn; radiusValue: 18; ringColor: root.ink }
        }
    }
}
