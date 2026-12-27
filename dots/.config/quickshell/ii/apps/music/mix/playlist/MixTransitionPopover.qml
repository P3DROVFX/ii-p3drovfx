// Transition popover content placed inside MixPopover.
// Matches MixTransicao prototype: large 348x76 seam with both titles, name + detail + Edit,
// 3 choice rows (Mix / Hard cut / No mix), Copy / Paste / Use Auto grouped bar, scope note.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "../../MusicMixLogic.js" as MixLogic

ColumnLayout {
    id: root

    property string playlistId: ""
    property var fromTrack: null
    property var toTrack: null

    signal closeRequested()

    readonly property string fromId: String(root.fromTrack?.videoId || "")
    readonly property string toId: String(root.toTrack?.videoId || "")
    readonly property var savedTr: {
        void MusicMix.stateVersion;
        return (root.playlistId && root.fromId && root.toId)
            ? MusicMix.shownTransition(root.playlistId, root.fromId, root.toId)
            : null;
    }
    readonly property var disp: MixLogic.transitionDisplay(root.savedTr)
    readonly property var seam: MixLogic.seamCurves(root.savedTr, MusicMix.backend.catalog)
    readonly property bool isNoMix: MixLogic.isNoMix(root.savedTr)
    readonly property bool isCut: Boolean(root.savedTr && !root.isNoMix && (root.savedTr.mode === "none" || Number(root.savedTr.bars) === 0))
    readonly property string activeChoice: root.isNoMix ? "nomix" : (root.isCut ? "cut" : "mix")

    implicitWidth: 348
    spacing: 12

    // Large 348x76 seam thumbnail with Track A & Track B titles overlaid
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: MusicStyle.mixSeamHeroH

        MixSeam {
            anchors.fill: parent
            kind: root.seam.kind
            bars: root.seam.bars > 0 ? root.seam.bars : 8
            cornerRadius: 18
            volA: root.seam.volA
            volB: root.seam.volB
            interp: root.seam.interp
            gapColor: MusicStyle.colSurfaceHigh
        }

        MusicText {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.leftMargin: 16
            anchors.topMargin: 13
            width: parent.width * 0.62
            text: String(root.fromTrack?.title || "")
            font.pixelSize: 16
            font.weight: 750
            color: MusicStyle.colOnPrimaryContainer
            elide: Text.ElideRight
        }

        MusicText {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 16
            anchors.bottomMargin: 13
            width: parent.width * 0.62
            horizontalAlignment: Text.AlignRight
            text: String(root.toTrack?.title || "")
            font.pixelSize: 16
            font.weight: 750
            color: MusicStyle.colOnTertiaryContainer
            elide: Text.ElideRight
        }
    }

    // Header: Name + detail on left, Edit filled pill button on right
    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            MusicText {
                Layout.fillWidth: true
                text: MusicStyle.mixStyleName(root.disp)
                font.pixelSize: 24
                axes: MusicStyle.axesMixNumber
                color: MusicStyle.colOnSurface
                elide: Text.ElideRight
            }

            MusicText {
                Layout.fillWidth: true
                text: root.disp.kind === "mix" ? MusicStyle.plural(root.disp.bars, "1 bar", "%1 bars") : Translation.tr(root.disp.detail)
                font.pixelSize: 14
                font.weight: 450
                color: MusicStyle.colSubtext
                elide: Text.ElideRight
            }
        }

        RippleButton {
            Layout.preferredHeight: 48
            implicitWidth: editRow.implicitWidth + 40
            buttonRadius: 24
            colBackground: MusicStyle.colPrimary
            colBackgroundHover: MusicStyle.colPrimaryHover
            colRipple: MusicStyle.colPrimaryActive
            Accessible.name: Translation.tr("Edit")
            onClicked: {
                root.closeRequested();
                MusicMix.openEditor(root.playlistId, root.fromTrack, root.toTrack);
            }
            contentItem: Item {
                RowLayout {
                    id: editRow
                    anchors.centerIn: parent
                    spacing: 8
                    MusicIcon {
                        symbol: "tune"
                        filled: MusicStyle.mixIconFilled
                        size: 20
                        color: MusicStyle.colOnPrimary
                    }
                    MusicText {
                        text: Translation.tr("Edit")
                        font.pixelSize: 15
                        font.weight: 650
                        color: MusicStyle.colOnPrimary
                    }
                }
            }
        }
    }

    // 3 stacked choices: 56px tall, 3px gap, outer 18px, inner 6px
    ColumnLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.mixGroupGap

        Repeater {
            model: [
                {
                    id: "mix",
                    title: Translation.tr("Mix them"),
                    sub: Translation.tr("Both cross on the beat"),
                    tr: 18, tl: 18, br: 6, bl: 6
                },
                {
                    id: "cut",
                    title: Translation.tr("Hard cut"),
                    sub: Translation.tr("Cuts straight and trims trailing silence"),
                    tr: 6, tl: 6, br: 6, bl: 6
                },
                {
                    id: "nomix",
                    title: Translation.tr("No mix"),
                    sub: Translation.tr("The first plays to the last second"),
                    tr: 6, tl: 6, br: 18, bl: 18
                }
            ]
            delegate: RippleButton {
                required property var modelData
                readonly property bool selected: root.activeChoice === modelData.id
                Layout.fillWidth: true
                Layout.preferredHeight: 56
                topLeftRadius: modelData.tl
                topRightRadius: modelData.tr
                bottomRightRadius: modelData.br
                bottomLeftRadius: modelData.bl
                colBackground: selected ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2
                colBackgroundHover: selected ? MusicStyle.colSecondaryContainerHover : MusicStyle.colLayer2Hover
                colRipple: selected ? MusicStyle.colSecondaryContainerActive : MusicStyle.colLayer2Active
                Accessible.name: modelData.title
                onClicked: {
                    if (modelData.id === "mix") {
                        if (root.isNoMix || root.isCut) MusicMix.resetTransition(root.playlistId, root.fromId, root.toId);
                    } else if (modelData.id === "cut") {
                        MusicMix.setNoTransition(root.playlistId, root.fromId, root.toId);
                    } else if (modelData.id === "nomix") {
                        MusicMix.setNoMix(root.playlistId, root.fromId, root.toId);
                    }
                }
                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12

                    MusicIcon {
                        symbol: parent.parent.selected ? "radio_button_checked" : "radio_button_unchecked"
                        filled: MusicStyle.mixIconFilled
                        size: 22
                        color: parent.parent.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        MusicText {
                            Layout.fillWidth: true
                            text: modelData.title
                            font.pixelSize: 15
                            font.weight: 650
                            color: parent.parent.parent.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                            elide: Text.ElideRight
                        }

                        MusicText {
                            Layout.fillWidth: true
                            text: modelData.sub
                            font.pixelSize: 13
                            font.weight: 450
                            color: parent.parent.parent.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                            opacity: 0.86
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // Grouped action bar: Copy / Paste / Use Auto (44px tall, 3px gap, outer 22px, inner 8px)
    RowLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.mixGroupGap

        RippleButton {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: 44
            topLeftRadius: 22
            bottomLeftRadius: 22
            topRightRadius: 8
            bottomRightRadius: 8
            colBackground: MusicStyle.colSecondaryContainer
            colBackgroundHover: MusicStyle.colSecondaryContainerHover
            colRipple: MusicStyle.colSecondaryContainerActive
            Accessible.name: Translation.tr("Copy")
            onClicked: MusicMix.copyTransition(root.playlistId, root.fromId, root.toId)
            contentItem: MusicText {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: Translation.tr("Copy")
                font.pixelSize: 14
                font.weight: 650
                color: MusicStyle.colOnSecondaryContainer
            }
        }

        RippleButton {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: 44
            topLeftRadius: 8
            bottomLeftRadius: 8
            topRightRadius: 8
            bottomRightRadius: 8
            enabled: MusicMix.hasClipboard
            opacity: enabled ? 1.0 : 0.45
            colBackground: MusicStyle.colSecondaryContainer
            colBackgroundHover: MusicStyle.colSecondaryContainerHover
            colRipple: MusicStyle.colSecondaryContainerActive
            Accessible.name: Translation.tr("Paste")
            onClicked: MusicMix.pasteTransition(root.playlistId, root.fromId, root.toId)
            contentItem: MusicText {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: Translation.tr("Paste")
                font.pixelSize: 14
                font.weight: 650
                color: MusicStyle.colOnSecondaryContainer
            }
        }

        RippleButton {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: 44
            topLeftRadius: 8
            bottomLeftRadius: 8
            topRightRadius: 22
            bottomRightRadius: 22
            colBackground: MusicStyle.colSecondaryContainer
            colBackgroundHover: MusicStyle.colSecondaryContainerHover
            colRipple: MusicStyle.colSecondaryContainerActive
            Accessible.name: Translation.tr("Use Auto")
            onClicked: MusicMix.resetTransition(root.playlistId, root.fromId, root.toId)
            contentItem: MusicText {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: Translation.tr("Use Auto")
                font.pixelSize: 14
                font.weight: 650
                color: MusicStyle.colOnSecondaryContainer
            }
        }
    }

    // Scope line
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        MusicIcon {
            symbol: "join_inner"
            filled: MusicStyle.mixIconFilled
            size: 18
            color: MusicStyle.colSubtext
        }

        MusicText {
            Layout.fillWidth: true
            text: Translation.tr("Only in this transition")
            font.pixelSize: 13
            font.weight: 600
            color: MusicStyle.colSubtext
        }
    }
}
