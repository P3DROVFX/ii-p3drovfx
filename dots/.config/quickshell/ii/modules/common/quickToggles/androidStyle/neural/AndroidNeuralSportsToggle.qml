pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

NeuralTile {
    id: root

    readonly property var game: SportsService.apiEnabled ? SportsService.currentGame : null
    readonly property bool playing: game?.state === "in"
    readonly property bool upcoming: game?.state === "pre"
    readonly property bool leaderboard: game?.isLeaderboard === true && (game?.leaders?.length ?? 0) > 0
    readonly property bool multiple: !!game && SportsService.allGames.length > 1
    readonly property string league: game?.league || Translation.tr("Sports")
    readonly property string status: game ? SportsService.compactMatchStatus(game.status ?? "", game.state ?? "") : ""
    readonly property string kickoff: {
        const date = new Date(game?.date ?? "");
        return isNaN(date.getTime()) ? status : Qt.locale(Translation.languageCode).toString(date, Config.options.time.format);
    }
    readonly property string score: upcoming ? kickoff : (game?.home?.score ?? "–") + " – " + (game?.away?.score ?? "–")
    readonly property bool vertical: roomWidth < 125 || roomHeight > roomWidth * 1.75
    readonly property bool header: !!game && roomWidth >= 128 && roomHeight >= 76
    readonly property bool external: header && /^https?:\/\//.test(game?.link ?? "")
    readonly property int buttonSize: Math.min(36, Math.max(26, Math.round(roomHeight * 0.24)))
    readonly property bool footer: !leaderboard && roomHeight >= 139 && roomWidth >= 144 && !!game?.lastPlay

    card.lights: Qt.vector4d(1.00, 0.25, 0.13, 1.00)
    tooltipText: game ? (game.name || league) + " · " + status : Translation.tr("Neural Sports")
    actionName: multiple ? Translation.tr("Next game") : ""
    onActivated: SportsService.nextGame()

    // The loader owns exactly one subscription, even in a kept-warm sidebar.
    Loader {
        active: root.polling && SportsService.apiEnabled
        sourceComponent: QtObject {
            Component.onCompleted: SportsService.acquireWidgetSubscriber()
            Component.onDestruction: SportsService.releaseWidgetSubscriber()
        }
    }

    Loader {
        active: !root.game
        anchors.fill: parent
        sourceComponent: Item {
            readonly property bool inline: width > height * 2.2
            readonly property real badge: Math.min(width * 0.62, height * (inline ? 0.89 : 0.6), 115)
            MaterialSymbol {
                x: parent.inline ? 0 : (parent.width - width) / 2
                y: parent.inline ? (parent.height - height) / 2 : (parent.height - height - message.height - 4) / 2
                color: Appearance.colors.colPrimary
                iconSize: parent.badge
                text: "scoreboard"
                fill: 1
                rotation: root.lifted ? -10 : 0
                Behavior on rotation {
                    enabled: root.responding
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
            TileLabel {
                id: message
                x: parent.inline ? parent.badge + 8 : 0
                width: parent.width - x
                height: Math.min(32, parent.height * 0.37)
                y: (parent.height - height + (parent.inline ? 0 : parent.badge + 4)) / 2
                display: true
                stretch: 101
                weight: 710
                horizontalAlignment: Text.AlignHCenter
                text: !SportsService.apiEnabled ? Translation.tr("Sports is off")
                    : SportsService.loading ? Translation.tr("Loading...") : Translation.tr("No live games")
            }
        }
    }

    Item {
        id: top
        visible: root.header
        width: parent.width
        height: visible ? root.buttonSize + 4 : 0
        TileLabel {
            width: Math.max(0, parent.width - actions.width - 5)
            height: root.buttonSize
            text: root.league
            color: Appearance.colors.colPrimary
            fontSizeMode: Text.HorizontalFit
            font.pixelSize: Math.round(height * 0.51)
            weight: 720
        }
        Row {
            id: actions
            anchors.right: parent.right
            spacing: 5
            NeuralPill {
                visible: root.roomWidth >= 247 && (root.playing || root.leaderboard)
                anchors.verticalCenter: parent.verticalCenter
                height: Math.min(implicitHeight, root.buttonSize)
                width: Math.min(implicitWidth, root.roomWidth * 0.38)
                icon: root.playing ? "sensors" : "leaderboard"
                label: root.playing ? Translation.tr("Live") : root.status
                accented: true
            }
            TileAction {
                visible: root.external
                label: Translation.tr("Match details")
                materialIcon: "north_east"
                iconMotion: NeuralButton.IconMotion.Lean
                width: root.buttonSize
                height: width
                onClicked: Qt.openUrlExternally(root.game.link)
            }
            TileAction {
                objectName: "nextGame"
                visible: root.multiple
                label: Translation.tr("Next game")
                materialIcon: "chevron_right"
                tone: NeuralButton.Tone.Primary
                width: root.buttonSize
                height: width
                onClicked: SportsService.nextGame()
            }
        }
    }

    Loader {
        active: !!root.game
        width: parent.width
        height: Math.max(0, parent.height - top.height - (root.footer ? 29 : 0))
        y: top.height
        sourceComponent: root.leaderboard ? standings : matchup
    }

    Component {
        id: matchup
        Item {
            id: field
            readonly property bool compact: width < 113 && height < 76
            readonly property bool stacked: root.vertical && !compact
            readonly property bool extraLine: !compact && (stacked ? height >= 131 : height >= 39)
            readonly property real wingWidth: stacked ? width : Math.floor(width * (root.upcoming ? 0.27 : 0.293))
            readonly property real wingHeight: stacked ? Math.floor(height * 0.32) : height

            NeuralTeam {
                width: field.wingWidth
                height: field.wingHeight
                team: root.game?.home
                live: root.live
                lifted: root.lifted
            }
            Item {
                id: center
                anchors.centerIn: parent
                width: field.stacked ? parent.width : parent.width - 2 * field.wingWidth - 4
                height: Math.min(field.stacked ? parent.height - 2 * field.wingHeight : parent.height, width + 18)
                TileLabel {
                    objectName: "score"
                    width: parent.width
                    height: parent.height - stateText.height
                    horizontalAlignment: Text.AlignHCenter
                    display: true
                    stretch: 97
                    text: root.score
                }
                TileLabel {
                    id: stateText
                    width: parent.width
                    height: field.extraLine ? Math.min(28, Math.max(16, parent.height * 0.33)) : 0
                    visible: height > 0
                    anchors.bottom: parent.bottom
                    horizontalAlignment: Text.AlignHCenter
                    text: root.upcoming ? Translation.tr("Upcoming") : root.status
                    fontSizeMode: Text.HorizontalFit
                    font.pixelSize: Math.round(Math.max(10, height * 0.7))
                    color: root.playing ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                }
            }
            NeuralTeam {
                x: parent.width - width
                y: parent.height - height
                width: field.wingWidth
                height: field.wingHeight
                team: root.game?.away
                live: root.live
                lifted: root.lifted
                away: true
            }
        }
    }
    Component {
        id: standings
        Item {
            id: ranks
            readonly property int count: Math.max(1, Math.min(root.game?.leaders?.length ?? 0, Math.floor(height / 21)))
            Repeater {
                model: ranks.count
                delegate: Item {
                    id: line
                    required property int index
                    readonly property var player: root.game?.leaders?.[index]
                    width: ranks.width
                    height: ranks.height / ranks.count
                    y: index * height
                    TileLabel {
                        width: parent.width * 0.17
                        height: parent.height
                        text: line.player?.pos ?? ""
                        color: Appearance.colors.colPrimary
                        display: true
                        font.pixelSize: Math.max(10, Math.min(32, parent.height * 0.7))
                    }
                    TileLabel {
                        x: parent.width * 0.17
                        width: parent.width * (parent.width > 121 ? 0.53 : 0.83)
                        height: parent.height
                        text: line.player?.shortName ?? ""
                        weight: 760
                        fontSizeMode: Text.HorizontalFit
                        color: Appearance.colors.colOnSurface
                    }
                    TileLabel {
                        visible: parent.width > 121
                        anchors.right: parent.right
                        width: parent.width * 0.3
                        height: parent.height
                        text: line.player?.score ?? ""
                        horizontalAlignment: Text.AlignRight
                        fontSizeMode: Text.HorizontalFit
                    }
                }
            }
        }
    }
    NeuralPill {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.footer
        width: Math.min(parent.width, implicitWidth)
        icon: "sports"
        label: root.game?.lastPlay ?? ""
    }
}
