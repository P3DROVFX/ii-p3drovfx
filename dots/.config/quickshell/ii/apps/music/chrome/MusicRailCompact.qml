pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    signal createPlaylistRequested()

    readonly property var navItems: (!MusicSources.online || MusicStore.signedIn)
        ? [
            { id: "home", label: Translation.tr("Home"), symbol: "home" },
            { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
            { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
            { id: "liked", label: Translation.tr("Liked"), symbol: "favorite" },
            { id: "history", label: Translation.tr("History"), symbol: "history" }
        ]
        : [
            { id: "home", label: Translation.tr("Home"), symbol: "home" },
            { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
            { id: "library", label: Translation.tr("Library"), symbol: "library_music" }
        ]
    readonly property bool showPlaylists: !MusicSources.online || MusicStore.signedIn
    readonly property var activePlaylists: MusicSources.online ? MusicStore.playlists : MusicSources.playlists

    implicitWidth: MusicStyle.railCompactWidth
    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1

    function isNavSelected(idx: int): bool {
        if (idx < 0 || idx >= root.navItems.length) return false;
        return root.navItems[idx].id === MusicNav.currentPage;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: MusicStyle.railCompactPadding
        spacing: MusicStyle.rowGap

        // Botão compacto de fonte: abre menu com Online, Local e servidores.
        RippleButton {
            id: compactSourceBtn
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            implicitHeight: 54
            padding: 0
            leftPadding: 0
            rightPadding: 0
            topPadding: 0
            bottomPadding: 0
            leftInset: 0
            rightInset: 0
            topInset: 0
            bottomInset: 0
            buttonRadius: MusicStyle.pill(54)
            animationsEnabled: MusicStyle.animate
            colBackground: MusicSources.currentOffline ? MusicStyle.colErrorContainer : MusicStyle.colPrimary
            colBackgroundHover: MusicSources.currentOffline ? MusicStyle.colErrorContainerHover : MusicStyle.colPrimaryHover
            colBackgroundActive: MusicSources.currentOffline ? MusicStyle.colErrorContainerActive : MusicStyle.colPrimaryActive
            colRipple: MusicSources.currentOffline ? MusicStyle.colErrorContainerActive : MusicStyle.colPrimaryActive
            Accessible.name: Translation.tr("Source: %1").arg(MusicSources.name)
            onClicked: MusicSources.openSourceMenu(compactSourceBtn)

            contentItem: ColumnLayout {
                anchors.centerIn: parent
                spacing: 0
                MusicIcon {
                    Layout.alignment: Qt.AlignHCenter
                    symbol: MusicSources.online ? "language" : MusicSources.local ? "computer" : (MusicSources.currentOffline ? "cloud_off" : "dns")
                    size: MusicStyle.iconSmall
                    color: MusicSources.currentOffline ? MusicStyle.colOnErrorContainer : MusicStyle.colOnPrimary
                }
                MusicText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: compactSourceBtn.width - 10
                    text: MusicSources.name
                    font.family: MusicStyle.fontMain
                    font.pixelSize: Math.max(9, MusicStyle.textCaptionSize - 2)
                    font.weight: Font.DemiBold
                    color: MusicSources.currentOffline ? MusicStyle.colOnErrorContainer : MusicStyle.colOnPrimary
                    elide: Text.ElideRight
                }
            }

            MusicFocusRing {
                target: compactSourceBtn
                radiusValue: compactSourceBtn.buttonEffectiveRadius
            }

            StyledToolTip {
                requireOverlay: false
                text: Translation.tr("Switch source (%1)").arg(MusicSources.name)
            }
        }

        Repeater {
            model: root.navItems
            delegate: RippleButton {
                id: navBtn
                required property var modelData
                required property int index

                readonly property bool selected: root.isNavSelected(index)
                readonly property bool topGroupEdge: index === 0 || root.isNavSelected(index - 1)
                readonly property bool bottomGroupEdge: index === root.navItems.length - 1 || root.isNavSelected(index + 1)
                property real topR: selected ? MusicStyle.pill(MusicStyle.railNavRow) : (topGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny)
                property real botR: selected ? MusicStyle.pill(MusicStyle.railNavRow) : (bottomGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny)
                Behavior on topR {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                Behavior on botR {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                readonly property color fg: selected ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface

                Layout.fillWidth: true
                implicitHeight: MusicStyle.railNavRow
                padding: 0
                leftPadding: 0
                rightPadding: 0
                topPadding: 0
                bottomPadding: 0
                leftInset: 0
                rightInset: 0
                topInset: 0
                bottomInset: 0
                animationsEnabled: MusicStyle.animate
                topLeftRadius: navBtn.topR
                topRightRadius: navBtn.topR
                bottomLeftRadius: navBtn.botR
                bottomRightRadius: navBtn.botR

                colBackground: selected ? MusicStyle.colPrimary : MusicStyle.colLayer2
                colBackgroundHover: selected ? MusicStyle.colPrimaryHover : MusicStyle.colLayer2Hover
                colBackgroundActive: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active
                colRipple: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active

                Accessible.name: modelData.label
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: MusicNav.go(modelData.id)

                contentItem: Item {
                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: navBtn.modelData.symbol
                        size: MusicStyle.iconMedium
                        color: navBtn.fg
                    }
                }

                MusicFocusRing {
                    target: navBtn
                    radiusValue: navBtn.topR
                }

                StyledToolTip {
                    requireOverlay: false
                    text: navBtn.modelData.label
                }
            }
        }

        MusicIconButton {
            visible: root.showPlaylists
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: MusicStyle.gap
            symbol: "add"
            label: Translation.tr("New playlist")
            kind: "tonal"
            size: MusicStyle.railNavRow
            iconPx: MusicStyle.iconMedium
            onClicked: root.createPlaylistRequested()
        }

        ListView {
            id: playlistList
            visible: root.showPlaylists
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: MusicStyle.rowGap
            boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
            model: root.activePlaylists
            TouchpadScrollHandler {
                flickable: playlistList
                forceEnabled: true
                bounce: MusicStyle.scrollBounce
            }

            delegate: RippleButton {
                id: plBtn
                required property var modelData
                readonly property bool selected: MusicNav.currentPage === "playlist"
                    && (MusicNav.currentArgs?.id ?? "") === (modelData.id ?? "")

                width: ListView.view.width
                implicitHeight: MusicStyle.railPlaylistRow
                padding: 0
                leftPadding: 0
                rightPadding: 0
                topPadding: 0
                bottomPadding: 0
                leftInset: 0
                rightInset: 0
                topInset: 0
                bottomInset: 0
                buttonRadius: MusicStyle.radiusRow
                animationsEnabled: MusicStyle.animate

                colBackground: selected ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2Transparent
                colBackgroundHover: selected ? MusicStyle.colSecondaryContainerHover : MusicStyle.colLayer2
                colBackgroundActive: selected ? MusicStyle.colSecondaryContainerActive : MusicStyle.colLayer2Active
                colRipple: selected ? MusicStyle.colSecondaryContainerActive : MusicStyle.colLayer2Active

                Accessible.name: modelData.title ?? ""
                onClicked: MusicNav.openPlaylist(modelData.title ?? "", modelData.id ?? "")

                contentItem: Item {
                    MusicCover {
                        anchors.centerIn: parent
                        url: plBtn.modelData.coverUrl ?? ""
                        size: MusicStyle.railPlaylistCoverCompact
                        radius: MusicStyle.radiusCoverSmall
                    }
                }

                MusicFocusRing {
                    target: plBtn
                    radiusValue: plBtn.buttonEffectiveRadius
                }

                StyledToolTip {
                    requireOverlay: false
                    text: plBtn.modelData.title ?? ""
                }
            }
        }

        Item {
            visible: !root.showPlaylists
            Layout.fillHeight: true
        }

        RippleButton {
            id: prefsBtn
            readonly property bool selected: MusicNav.currentPage === "preferences"
            readonly property color fg: selected ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface

            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.gapSmall
            implicitHeight: MusicStyle.railFooterHeight
            padding: 0
            leftPadding: 0
            rightPadding: 0
            topPadding: 0
            bottomPadding: 0
            leftInset: 0
            rightInset: 0
            topInset: 0
            bottomInset: 0
            buttonRadius: selected ? MusicStyle.pill(MusicStyle.railFooterHeight) : MusicStyle.radiusLarge
            buttonRadiusPressed: MusicStyle.radiusSmall
            animationsEnabled: MusicStyle.animate

            colBackground: selected ? MusicStyle.colPrimary : MusicStyle.colLayer2
            colBackgroundHover: selected ? MusicStyle.colPrimaryHover : MusicStyle.colLayer2Hover
            colBackgroundActive: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active
            colRipple: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active

            Accessible.name: Translation.tr("Preferences")
            onClicked: MusicNav.go("preferences")

            contentItem: Item {
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "settings"
                    size: MusicStyle.iconNormal
                    color: prefsBtn.fg
                }
            }

            MusicFocusRing {
                target: prefsBtn
                radiusValue: prefsBtn.buttonEffectiveRadius
            }

            StyledToolTip {
                requireOverlay: false
                text: Translation.tr("Preferences")
            }
        }
    }
}
