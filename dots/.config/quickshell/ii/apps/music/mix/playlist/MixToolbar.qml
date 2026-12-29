// Mix action toolbar: grouped 3-button bar (Organize the set / Live desk / Project)
// plus "Organized order · Back to original" indicator on the right.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Item {
    id: root

    property string playlistId: ""
    property string playlistTitle: ""
    property var tracks: []
    property bool compact: false
    property bool hasCustomOrder: root.playlistId.length > 0 && MusicMix.hasCustomOrder(root.playlistId)

    implicitHeight: root.compact ? (flowLayout.implicitHeight) : 48

    onVisibleChanged: if (visible && MusicStyle.animate) appear.restart()
    NumberAnimation {
        id: appear
        target: root
        property: "opacity"
        from: 0
        to: 1
        duration: MusicStyle.motionFast.duration
        easing.type: Easing.OutCubic
    }

    Flow {
        id: flowLayout
        width: parent.width
        spacing: 12

        // 3-segment grouped button bar (48px tall, 3px gap, outer 24px, inner 8px)
        Row {
            id: segGroup
            spacing: MusicStyle.mixGroupGap

            RippleButton {
                id: organizeBtn
                height: 48
                implicitWidth: organizeRow.implicitWidth + (root.compact ? 26 : 36)
                topLeftRadius: 24
                bottomLeftRadius: 24
                topRightRadius: 8
                bottomRightRadius: 8
                colBackground: MusicStyle.colSecondaryContainer
                colBackgroundHover: MusicStyle.colSecondaryContainerHover
                colRipple: MusicStyle.colSecondaryContainerActive
                enabled: root.tracks.length >= 3
                Accessible.name: Translation.tr("Organize the set")
                onClicked: MusicMix.openReorderPreview(root.playlistId, root.tracks, String(MusicPlayer.current?.videoId || ""))
                contentItem: Item {
                    anchors.fill: parent
                    RowLayout {
                        id: organizeRow
                        anchors.centerIn: parent
                        spacing: 8
                        MusicIcon {
                            symbol: "swap_vert"
                            filled: MusicStyle.mixIconFilled
                            size: 20
                            color: MusicStyle.colOnSecondaryContainer
                        }
                        MusicText {
                            text: root.compact ? Translation.tr("Organize") : Translation.tr("Organize the set")
                            font.pixelSize: 15
                            font.weight: 650
                            color: MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
            }

            RippleButton {
                id: deskBtn
                height: 48
                implicitWidth: deskRow.implicitWidth + (root.compact ? 26 : 36)
                topLeftRadius: 8
                bottomLeftRadius: 8
                topRightRadius: 8
                bottomRightRadius: 8
                colBackground: MusicMix.playback.djDeckOpen ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                colBackgroundHover: MusicMix.playback.djDeckOpen ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
                colRipple: MusicMix.playback.djDeckOpen ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
                Accessible.name: Translation.tr("Live desk")
                onClicked: MusicMix.playback.djDeckOpen = !MusicMix.playback.djDeckOpen
                contentItem: Item {
                    anchors.fill: parent
                    RowLayout {
                        id: deskRow
                        anchors.centerIn: parent
                        spacing: 8
                        MusicIcon {
                            symbol: "instant_mix"
                            filled: MusicStyle.mixIconFilled
                            size: 20
                            color: MusicMix.playback.djDeckOpen ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                        }
                        MusicText {
                            text: root.compact ? Translation.tr("Desk") : Translation.tr("Live desk")
                            font.pixelSize: 15
                            font.weight: 650
                            color: MusicMix.playback.djDeckOpen ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
            }

            RippleButton {
                id: projectBtn
                height: 48
                implicitWidth: projectRow.implicitWidth + (root.compact ? 26 : 36)
                topLeftRadius: 8
                bottomLeftRadius: 8
                topRightRadius: 24
                bottomRightRadius: 24
                colBackground: MusicStyle.colSecondaryContainer
                colBackgroundHover: MusicStyle.colSecondaryContainerHover
                colRipple: MusicStyle.colSecondaryContainerActive
                Accessible.name: Translation.tr("Project file")
                onClicked: MusicStore.openSheet("mixProject", {
                    playlistId: root.playlistId,
                    title: root.playlistTitle,
                    tracks: MusicMix.orderedTracks(root.playlistId, root.tracks)
                })
                contentItem: Item {
                    anchors.fill: parent
                    RowLayout {
                        id: projectRow
                        anchors.centerIn: parent
                        spacing: 8
                        MusicIcon {
                            symbol: "folder_zip"
                            filled: MusicStyle.mixIconFilled
                            size: 20
                            color: MusicStyle.colOnSecondaryContainer
                        }
                        MusicText {
                            text: Translation.tr("Project file")
                            font.pixelSize: 15
                            font.weight: 650
                            color: MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
            }
        }

        // Right-aligned spacer when wide
        Item {
            visible: !root.compact && root.hasCustomOrder
            width: Math.max(0, flowLayout.width - segGroup.implicitWidth - orderRow.implicitWidth - 24)
            height: 1
        }

        // Organized order status + Back to original
        Row {
            id: orderRow
            visible: root.hasCustomOrder
            height: 48
            spacing: 4

            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("Organized order")
                font.pixelSize: 14
                font.weight: 600
                color: MusicStyle.colSubtext
            }

            RippleButton {
                anchors.verticalCenter: parent.verticalCenter
                height: 44
                implicitWidth: origLbl.implicitWidth + 24
                buttonRadius: 22
                colBackground: "transparent"
                colBackgroundHover: MusicStyle.colLayer2Hover
                colRipple: MusicStyle.colLayer2Active
                Accessible.name: Translation.tr("Back to original")
                onClicked: MusicMix.restoreOriginalOrder(root.playlistId)
                contentItem: MusicText {
                    id: origLbl
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Back to original")
                    font.pixelSize: 14
                    font.weight: 650
                    color: MusicStyle.colPrimary
                }
            }
        }
    }
}
