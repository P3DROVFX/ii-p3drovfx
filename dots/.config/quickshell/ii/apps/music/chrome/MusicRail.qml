pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    signal createPlaylistRequested()

    readonly property var navItems: MusicStore.signedIn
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

    implicitWidth: MusicStyle.railWidth
    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1

    function isNavSelected(idx: int): bool {
        if (idx < 0 || idx >= root.navItems.length) return false;
        return root.navItems[idx].id === MusicNav.currentPage;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: MusicStyle.railPadding
        spacing: MusicStyle.rowGap

        Repeater {
            model: root.navItems
            delegate: RippleButton {
                id: navBtn
                required property var modelData
                required property int index

                readonly property bool selected: root.isNavSelected(index)
                readonly property bool topGroupEdge: index === 0 || root.isNavSelected(index - 1)
                readonly property bool bottomGroupEdge: index === root.navItems.length - 1 || root.isNavSelected(index + 1)
                readonly property real topR: selected ? MusicStyle.pill(MusicStyle.railNavRow) : (topGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny)
                readonly property real botR: selected ? MusicStyle.pill(MusicStyle.railNavRow) : (bottomGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny)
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

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: MusicStyle.railNavPadX
                    anchors.rightMargin: MusicStyle.railNavPadX
                    spacing: MusicStyle.railNavGap

                    MusicIcon {
                        symbol: navBtn.modelData.symbol
                        size: MusicStyle.iconMedium
                        color: navBtn.fg
                    }

                    MusicText {
                        Layout.fillWidth: true
                        text: navBtn.modelData.label
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: navBtn.selected ? MusicStyle.textTitleRowWeight : Font.DemiBold
                        color: navBtn.fg
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                MusicFocusRing {
                    target: navBtn
                    radiusValue: navBtn.topR
                }
            }
        }

        // Cabeçalho de Playlists (conectado)
        RowLayout {
            visible: MusicStore.signedIn
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.railSectionTop
            Layout.bottomMargin: MusicStyle.railSectionBottom
            Layout.leftMargin: MusicStyle.railSectionPadLeft
            Layout.rightMargin: MusicStyle.railSectionPadRight

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("PLAYLISTS")
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                color: MusicStyle.colSubtext
            }

            MusicIconButton {
                symbol: "add"
                label: Translation.tr("New playlist")
                kind: "tonal"
                size: MusicStyle.iconButtonSmall
                iconPx: MusicStyle.iconNormal
                onClicked: root.createPlaylistRequested()
            }
        }

        // Lista de playlists (conectado)
        ListView {
            visible: MusicStore.signedIn
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: MusicStyle.rowGap
            boundsBehavior: Flickable.StopAtBounds
            model: MusicStore.playlists

            delegate: RippleButton {
                id: plRow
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
                buttonRadiusPressed: MusicStyle.radiusSmall
                animationsEnabled: MusicStyle.animate

                colBackground: selected ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2Transparent
                colBackgroundHover: selected ? MusicStyle.colSecondaryContainerHover : MusicStyle.colLayer2
                colBackgroundActive: selected ? MusicStyle.colSecondaryContainerActive : MusicStyle.colLayer2Active
                colRipple: selected ? MusicStyle.colSecondaryContainerActive : MusicStyle.colLayer2Active

                Accessible.name: modelData.title ?? ""
                onClicked: MusicNav.go("playlist", { id: modelData.id ?? "" })

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: MusicStyle.railPlaylistPadX
                    anchors.rightMargin: MusicStyle.railPlaylistPadX
                    spacing: MusicStyle.gap

                    MusicCover {
                        url: plRow.modelData.coverUrl ?? ""
                        size: MusicStyle.railPlaylistCover
                        radius: MusicStyle.radiusCoverSmall
                    }

                    Column {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter

                        MusicText {
                            width: parent.width
                            text: plRow.modelData.title ?? ""
                            font.family: MusicStyle.fontMain
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: Font.DemiBold
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textLabelLineHeight
                            color: plRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                            elide: Text.ElideRight
                        }

                        MusicText {
                            width: parent.width
                            visible: (plRow.modelData.subtitle ?? "").length > 0
                            text: plRow.modelData.subtitle ?? ""
                            font.family: MusicStyle.fontMain
                            font.pixelSize: MusicStyle.textCaptionSize
                            font.weight: Font.Medium
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textCaptionLineHeight
                            color: MusicStyle.colSubtext
                            elide: Text.ElideRight
                        }
                    }
                }

                MusicFocusRing {
                    target: plRow
                    radiusValue: plRow.buttonEffectiveRadius
                }
            }
        }

        // Card de visitante (§8.4 item 5)
        Rectangle {
            visible: !MusicStore.signedIn
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.railSectionTop
            implicitHeight: guestCol.implicitHeight + MusicStyle.railGuestCardPad * 2
            radius: MusicStyle.radiusLarge
            color: MusicStyle.colTertiaryContainer

            ColumnLayout {
                id: guestCol
                anchors.fill: parent
                anchors.margins: MusicStyle.railGuestCardPad
                spacing: MusicStyle.gap

                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Sign in to see your playlists, likes and history")
                    font.family: MusicStyle.fontMain
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: Font.Medium
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textSmallLineHeight
                    color: MusicStyle.colOnTertiaryContainer
                    wrapMode: Text.Wrap
                }

                MusicButton {
                    label: Translation.tr("Sign in")
                    kind: "filled"
                    size: MusicStyle.buttonHeightSmall
                    onClicked: MusicNav.go("signin")
                }
            }
        }

        Item {
            visible: !MusicStore.signedIn
            Layout.fillHeight: true
        }

        // Rodapé: Preferências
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

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: MusicStyle.railNavPadX
                anchors.rightMargin: MusicStyle.railNavPadX
                spacing: MusicStyle.railNavGap

                MusicIcon {
                    symbol: "settings"
                    size: MusicStyle.iconNormal
                    color: prefsBtn.fg
                }

                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Preferences")
                    font.family: MusicStyle.fontMain
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: prefsBtn.selected ? MusicStyle.textTitleRowWeight : Font.DemiBold
                    color: prefsBtn.fg
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }

            MusicFocusRing {
                target: prefsBtn
                radiusValue: prefsBtn.buttonEffectiveRadius
            }
        }
    }
}
