pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic

// Interactive transition pill inserted between Track A and Track B when Mix mode is enabled.
// Click opens the Dual-Waveform Transition Editor; 3-dot button offers Copy / Paste / Reset.
Item {
    id: root

    property string playlistId: ""
    property var fromTrack: null
    property var toTrack: null
    property var scheme: null

    readonly property string fromId: String(root.fromTrack?.videoId || "")
    readonly property string toId: String(root.toTrack?.videoId || "")
    readonly property var savedTr: {
        void MusicMix.stateVersion;
        return (root.playlistId && root.fromId && root.toId)
            ? MusicMix.transitionFor(root.playlistId, root.fromId, root.toId)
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
    readonly property bool isNoMix: MixLogic.isNoMix(root.savedTr)
    readonly property bool customized: root.savedTr !== null && root.savedTr.mode !== "auto" && !root.isNoMix
    readonly property bool isNoTrans: Boolean(root.savedTr && !root.isNoMix && (root.savedTr.mode === "none" || Number(root.savedTr.bars) === 0))
    readonly property string label: MixLogic.transitionLabel(root.savedTr)
    readonly property int bars: root.savedTr ? Number(root.savedTr.bars ?? 8) : 8
    readonly property bool isLiveTransition: MusicMix.playback.active
        && MusicMix.playback.inTransition
        && MusicMix.playback.activeFromId === root.fromId
        && MusicMix.playback.activeToId === root.toId
    readonly property bool harmonicMatch: Boolean(
        root.metaA?.camelot && root.metaB?.camelot
        && MixLogic.isHarmonicPair(root.metaA.camelot, root.metaB.camelot)
    )
    readonly property string harmonicLabel: (root.metaA?.camelot && root.metaB?.camelot)
        ? MixLogic.harmonicCompatibilityLabel(root.metaA.camelot, root.metaB.camelot)
        : ""
    readonly property real bpmDiff: (root.metaA?.bpm > 0 && root.metaB?.bpm > 0)
        ? Math.round(MixLogic.effectiveBpmMatch(root.metaA.bpm, root.metaB.bpm).diff * 10) / 10
        : -1

    implicitHeight: 34

    // Subtle vertical connector spine aligning under the track number/cover column
    Rectangle {
        x: 26
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 2
        radius: 1
        color: root.isLiveTransition
            ? MusicStyle.sc(root.scheme, "colPrimary")
            : Qt.rgba(MusicStyle.sc(root.scheme, "colOnSurface").r,
                      MusicStyle.sc(root.scheme, "colOnSurface").g,
                      MusicStyle.sc(root.scheme, "colOnSurface").b, 0.12)
    }

    RowLayout {
        anchors.left: parent.left
        anchors.leftMargin: 44
        anchors.right: parent.right
        anchors.rightMargin: MusicStyle.gap
        anchors.verticalCenter: parent.verticalCenter
        spacing: MusicStyle.gapSmall

        AbstractButton {
            id: pillBtn
            implicitHeight: 28
            implicitWidth: Math.ceil(pillRow.implicitWidth) + 28
            Layout.preferredWidth: implicitWidth
            Layout.preferredHeight: implicitHeight
            padding: 0
            hoverEnabled: true
            onClicked: MusicMix.openEditor(root.playlistId, root.fromTrack, root.toTrack)
            HoverHandler { id: pillHover; cursorShape: Qt.PointingHandCursor }

            background: Rectangle {
                radius: height / 2
                color: root.isLiveTransition
                    ? MusicStyle.sc(root.scheme, "colPrimary")
                    : root.isNoMix
                        ? (pillBtn.down ? MusicStyle.sc(root.scheme, "colLayer2Active")
                            : pillHover.hovered ? MusicStyle.sc(root.scheme, "colLayer2Hover")
                            : MusicStyle.sc(root.scheme, "colLayer1"))
                        : root.customized
                            ? (pillBtn.down ? MusicStyle.sc(root.scheme, "colPrimaryContainerActive")
                                : pillHover.hovered ? MusicStyle.sc(root.scheme, "colPrimaryContainerHover")
                                : MusicStyle.sc(root.scheme, "colPrimaryContainer"))
                            : (pillBtn.down ? MusicStyle.sc(root.scheme, "colLayer2Active")
                                : pillHover.hovered ? MusicStyle.sc(root.scheme, "colLayer2Hover")
                                : MusicStyle.sc(root.scheme, "colLayer2"))
                border.width: root.customized || root.isLiveTransition ? 0 : 1
                border.color: Qt.rgba(MusicStyle.sc(root.scheme, "colOnSurface").r,
                                      MusicStyle.sc(root.scheme, "colOnSurface").g,
                                      MusicStyle.sc(root.scheme, "colOnSurface").b, root.isNoMix ? 0.14 : 0.08)
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                MusicFocusRing {
                    active: pillBtn.visualFocus
                    radiusValue: height / 2
                }
            }

            contentItem: RowLayout {
                id: pillRow
                anchors.centerIn: parent
                spacing: 6

                MusicIcon {
                    symbol: root.isLiveTransition
                        ? "graphic_eq"
                        : root.isNoMix
                            ? "link_off"
                            : (root.customized ? "tune" : "auto_awesome")
                    size: 14
                    color: root.isLiveTransition
                        ? MusicStyle.sc(root.scheme, "colOnPrimary")
                        : root.isNoMix
                            ? MusicStyle.sc(root.scheme, "colSubtext")
                            : root.customized
                                ? MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
                                : MusicStyle.sc(root.scheme, "colPrimary")
                }

                MusicText {
                    wrapMode: Text.NoWrap
                    text: root.isLiveTransition
                        ? Translation.tr("Mezclando · %1%").arg(Math.round(MusicMix.playback.transitionProgress * 100))
                        : root.label
                    color: root.isLiveTransition
                        ? MusicStyle.sc(root.scheme, "colOnPrimary")
                        : root.isNoMix
                            ? MusicStyle.sc(root.scheme, "colSubtext")
                            : root.customized
                                ? MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
                                : MusicStyle.sc(root.scheme, "colOnSurface")
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: root.isNoMix ? Font.Medium : Font.DemiBold
                }

                MusicText {
                    wrapMode: Text.NoWrap
                    visible: !root.isLiveTransition && root.customized && !root.isNoTrans && !root.isNoMix && root.bars > 0
                    text: "· " + (root.bars === 1 ? "1 bar" : Translation.tr("%1 bars").arg(root.bars))
                    color: MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
                    opacity: 0.78
                    font.pixelSize: MusicStyle.textSmallSize - 1
                }

                // Subtle harmonic compatibility dot when both tracks are analyzed
                Rectangle {
                    visible: !root.isLiveTransition && !root.isNoMix && root.harmonicMatch
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    radius: 3
                    color: MusicStyle.sc(root.scheme, "colPrimary")
                }

                MusicIcon {
                    symbol: "chevron_right"
                    size: 14
                    color: root.isLiveTransition
                        ? MusicStyle.sc(root.scheme, "colOnPrimary")
                        : root.customized
                            ? MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
                            : MusicStyle.sc(root.scheme, "colSubtext")
                }
            }
        }

        // Subtle compatibility hint when analyzed
        MusicText {
            visible: !root.isNoMix && root.bpmDiff >= 0 && root.width >= 380
            text: root.harmonicLabel.length > 0
                ? (root.harmonicLabel + " · Δ" + root.bpmDiff + " BPM")
                : Translation.tr("Δ%1 BPM").arg(root.bpmDiff)
            color: MusicStyle.sc(root.scheme, "colSubtext")
            opacity: 0.72
            font.pixelSize: MusicStyle.textSmallSize - 1
        }

        Item { Layout.fillWidth: true }

        // 1-click "Sin mix" toggle for this specific track pair
        MusicIconButton {
            id: noMixToggleBtn
            scheme: root.scheme
            kind: root.isNoMix ? "tonal" : "text-neutral"
            size: 26
            iconPx: 15
            symbol: root.isNoMix ? "graphic_eq" : "link_off"
            label: root.isNoMix
                ? Translation.tr("Reactivar mix en este par")
                : Translation.tr("Sin mix (solo este par)")
            onClicked: MusicMix.toggleNoMix(root.playlistId, root.fromId, root.toId)
        }

        // 3-dot Copy / Paste / Reset menu button
        MusicIconButton {
            id: menuBtn
            scheme: root.scheme
            kind: "text-neutral"
            size: 26
            iconPx: 16
            symbol: "more_horiz"
            label: Translation.tr("Opciones de transición")
            onClicked: trMenu.open()
        }
    }

    component PillMenuItem: MenuItem {
        id: pmi
        implicitHeight: 34
        background: Rectangle {
            radius: MusicStyle.radiusNormal
            color: pmi.highlighted ? MusicStyle.colLayer2Hover : "transparent"
        }
        contentItem: MusicText {
            leftPadding: 8
            verticalAlignment: Text.AlignVCenter
            text: pmi.text
            color: pmi.enabled ? MusicStyle.colOnSurface : MusicStyle.colSubtext
            opacity: pmi.enabled ? 1.0 : 0.45
            font.pixelSize: 12
            font.weight: Font.Medium
        }
    }

    Menu {
        id: trMenu
        x: Math.max(0, menuBtn.x + menuBtn.width - width)
        y: menuBtn.y + menuBtn.height + 2
        padding: 6
        background: Rectangle {
            implicitWidth: 220
            radius: MusicStyle.radiusLarge
            color: MusicStyle.colFloatingSurface
            border.width: 1
            border.color: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.16)
        }

        PillMenuItem {
            text: Translation.tr("Editar transición")
            onTriggered: MusicMix.openEditor(root.playlistId, root.fromTrack, root.toTrack)
        }
        PillMenuItem {
            text: Translation.tr("Copiar transición")
            onTriggered: MusicMix.copyTransition(root.playlistId, root.fromId, root.toId)
        }
        PillMenuItem {
            enabled: MusicMix.hasClipboard
            text: MusicMix.hasClipboard
                ? Translation.tr("Pegar transición (%1)").arg(MixLogic.transitionLabel(MusicMix.clipboardTransition))
                : Translation.tr("Pegar transición")
            onTriggered: MusicMix.pasteTransition(root.playlistId, root.fromId, root.toId)
        }
        PillMenuItem {
            text: root.isNoMix ? Translation.tr("Reactivar mix (Auto)") : Translation.tr("Sin mix (pista completa)")
            onTriggered: MusicMix.toggleNoMix(root.playlistId, root.fromId, root.toId)
        }
        PillMenuItem {
            text: Translation.tr("Sin transición (corte 0 bars)")
            onTriggered: MusicMix.setNoTransition(root.playlistId, root.fromId, root.toId)
        }
        PillMenuItem {
            enabled: root.customized || root.isNoMix
            text: Translation.tr("Restablecer a Auto")
            onTriggered: MusicMix.resetTransition(root.playlistId, root.fromId, root.toId)
        }
    }
}
