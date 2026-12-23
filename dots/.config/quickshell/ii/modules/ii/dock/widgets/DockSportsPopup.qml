pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services

// The scoreboard's matches, shown while the widget is hovered: the card rises
// out of the widget and rests past the dock, and never takes the pointer, so
// the widget stays the only thing being hovered.
DockMorphPopup {
    id: root

    property bool showPopup: false
    onShowPopupChanged: root.showPopup ? root.open() : root.close()
    Component.onCompleted: if (root.showPopup) root.open()

    detached: true
    passive: true
    scalesContent: true
    originCount: 0
    surfaceColor: Appearance.colors.colLayer1
    originColor: ColorUtils.applyAlpha(root.surfaceColor, 0)
    cardRadius: Appearance.rounding.large
    cardPadding: Appearance.sizes.elevationMargin * 1.25

    readonly property real gameWidth: Appearance.sizes.dockButtonSize * 8.5
    readonly property real gameHeight: Appearance.sizes.dockButtonSize * 2.45
    readonly property real cardWithPlayHeight: Appearance.sizes.dockButtonSize * 3.3
    readonly property real teamLogoSize: Appearance.sizes.dockButtonSize * 1.15
    readonly property real gamePadding: Appearance.sizes.elevationMargin * 1.5
    readonly property real cardSpacing: Appearance.sizes.elevationMargin
    readonly property real teamColumnWidth: Appearance.sizes.dockButtonSize * 2.45
    readonly property real centerColumnWidth: Appearance.sizes.dockButtonSize * 2.2
    readonly property int maxCards: Math.max(1, Config.options?.bar?.sports?.maxCardsPopup ?? 3)
    readonly property var orderedGames: {
        const games = SportsService.allGames ?? []
        if (games.length === 0)
            return []

        const currentIndex = Math.max(0, Math.min(SportsService.currentGameIndex, games.length - 1))
        return games.slice(currentIndex).concat(games.slice(0, currentIndex))
    }
    readonly property var displayGames: root.orderedGames.slice(0, root.maxCards)

    contentComponent: Column {
        spacing: root.cardSpacing

        Repeater {
            model: root.displayGames

            delegate: Rectangle {
                id: gameCard
                required property var modelData
                required property int index

                width: root.gameWidth
                height: modelData?.lastPlay ? root.cardWithPlayHeight : root.gameHeight
                radius: Appearance.rounding.normal
                color: index === 0
                    ? Appearance.colors.colPrimaryContainer
                    : Appearance.colors.colSurfaceContainerHigh

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(gameCard)
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const selectedIndex = SportsService.allGames.indexOf(gameCard.modelData)
                        if (selectedIndex >= 0) {
                            SportsService.currentGameIndex = selectedIndex
                            SportsService.currentGame = SportsService.allGames[selectedIndex]
                        }
                    }
                }

                Row {
                    id: matchRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: root.gamePadding
                    height: root.gameHeight - root.gamePadding * 2
                    spacing: Appearance.sizes.elevationMargin

                    Item {
                        width: root.teamColumnWidth
                        height: parent.height

                        Column {
                            anchors.fill: parent
                            spacing: Appearance.sizes.elevationMargin * 0.5

                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: Appearance.sizes.elevationMargin * 0.75

                                StyledText {
                                    visible: gameCard.modelData?.state !== "pre"
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: gameCard.modelData?.home?.score ?? ""
                                    color: gameCard.index === 0
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnLayer2
                                    font.pixelSize: Appearance.font.pixelSize.huge
                                    font.weight: Font.DemiBold
                                }

                                Rectangle {
                                    width: root.teamLogoSize
                                    height: root.teamLogoSize
                                    radius: Appearance.rounding.full
                                    color: gameCard.index === 0
                                        ? Appearance.colors.colPrimary
                                        : Appearance.colors.colLayer3

                                    StyledImage {
                                        anchors.fill: parent
                                        anchors.margins: Appearance.sizes.elevationMargin * 0.75
                                        source: gameCard.modelData?.home?.logo ?? ""
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                        mipmap: true
                                        cache: false
                                    }
                                }
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width
                                text: gameCard.modelData?.home?.name ?? ""
                                color: gameCard.index === 0
                                    ? Appearance.colors.colOnPrimaryContainer
                                    : Appearance.colors.colOnLayer2
                                font.pixelSize: Appearance.font.pixelSize.small
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }
                        }
                    }

                    Column {
                        width: root.centerColumnWidth
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Appearance.sizes.elevationMargin

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: statusLabel.implicitWidth + Appearance.sizes.elevationMargin * 2
                            height: Appearance.sizes.dockButtonSize * 0.55
                            radius: Appearance.rounding.full
                            color: gameCard.index === 0
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colSecondaryContainer

                            StyledText {
                                id: statusLabel
                                anchors.centerIn: parent
                                text: SportsService.compactMatchStatus(
                                    gameCard.modelData?.status ?? "",
                                    gameCard.modelData?.state ?? ""
                                )
                                color: gameCard.index === 0
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOnSecondaryContainer
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                            }
                        }

                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width
                            text: gameCard.modelData?.league ?? ""
                            color: gameCard.index === 0
                                ? Appearance.colors.colOnPrimaryContainer
                                : Appearance.colors.colOnLayer1
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                        }
                    }

                    Item {
                        width: root.teamColumnWidth
                        height: parent.height

                        Column {
                            anchors.fill: parent
                            spacing: Appearance.sizes.elevationMargin * 0.5

                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: Appearance.sizes.elevationMargin * 0.75

                                Rectangle {
                                    width: root.teamLogoSize
                                    height: root.teamLogoSize
                                    radius: Appearance.rounding.full
                                    color: gameCard.index === 0
                                        ? Appearance.colors.colPrimary
                                        : Appearance.colors.colLayer3

                                    StyledImage {
                                        anchors.fill: parent
                                        anchors.margins: Appearance.sizes.elevationMargin * 0.75
                                        source: gameCard.modelData?.away?.logo ?? ""
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                        mipmap: true
                                        cache: false
                                    }
                                }

                                StyledText {
                                    visible: gameCard.modelData?.state !== "pre"
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: gameCard.modelData?.away?.score ?? ""
                                    color: gameCard.index === 0
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnLayer2
                                    font.pixelSize: Appearance.font.pixelSize.huge
                                    font.weight: Font.DemiBold
                                }
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width
                                text: gameCard.modelData?.away?.name ?? ""
                                color: gameCard.index === 0
                                    ? Appearance.colors.colOnPrimaryContainer
                                    : Appearance.colors.colOnLayer2
                                font.pixelSize: Appearance.font.pixelSize.small
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                StyledText {
                    visible: Boolean(gameCard.modelData?.lastPlay)
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: root.gamePadding
                    height: root.cardWithPlayHeight - root.gameHeight - root.gamePadding
                    text: gameCard.modelData?.lastPlay ?? ""
                    color: gameCard.index === 0
                        ? Appearance.colors.colOnPrimaryContainer
                        : Appearance.colors.colOnLayer1
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }
        }

        StyledText {
            visible: root.displayGames.length === 0
            width: root.gameWidth
            height: Appearance.sizes.dockButtonSize * 2.5
            text: Translation.tr("No matches found.")
            color: Appearance.colors.colOnLayer1
            font.pixelSize: Appearance.font.pixelSize.normal
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
