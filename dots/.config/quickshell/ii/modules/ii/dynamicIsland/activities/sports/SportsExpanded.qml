pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts
import qs.modules.ii.background.overview
import qs.modules.ii.dynamicIsland.core

/**
 * A live game: the crests where the timer card has its buttons, the score where it has its
 * time, who scored under each, and the other games being played to slide over to. A race or
 * a tournament has no two sides, and gets its leaders instead.
 */
Item {
    id: card
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null

    readonly property var source: IslandPolicy.sourceFor(card.parent, "sports")
    readonly property var games: card.sample ? card.sample.games
        : Array.from(SportsService.allGames ?? []).filter(game => game && game.state === "in")
    /** Chosen by hand, while it is played. */
    property string chosen: ""
    readonly property var live: card.games.find(game => String(game.id) === card.chosen) ?? card.source?.liveGame ?? card.games[0] ?? null
    /** Kept through the fold, when the final whistle has already taken the game away. */
    property var game: null
    onLiveChanged: if (card.live) card.game = card.live
    readonly property bool board: card.game?.isLeaderboard === true
    readonly property var leaders: card.board ? Array.from(card.game.leaders ?? []).slice(0, 3) : []
    readonly property var others: card.games.filter(game => String(game.id) !== String(card.live?.id))

    function scorersOf(team) {
        const people = [];
        for (const goal of Array.from(card.game?.scorers ?? [])) {
            if (!team?.id || String(goal.teamId) !== String(team.id) || goal.name === "")
                continue;
            const minute = goal.minute + (goal.penalty ? " (P)" : goal.ownGoal ? " (OG)" : "");
            const known = people.find(person => person.name === goal.name);
            if (known)
                known.minutes.push(minute);
            else
                people.push({ name: goal.name, minutes: [minute] });
        }
        return people.slice(-3).map(person => person.name.split(" ").pop() + " " + person.minutes.join(", "));
    }
    readonly property var homeScorers: card.scorersOf(card.game?.home)
    readonly property var awayScorers: card.scorersOf(card.game?.away)
    readonly property int scorerLines: Math.max(card.homeScorers.length, card.awayScorers.length)

    readonly property real bodyHeight: card.board ? 58 + 3 * 30 : 136 + (card.scorerLines > 0 ? 4 + card.scorerLines * 18 : 0)
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedHeight: card.bodyHeight + 14 + 36 + 24
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    implicitHeight: card.preferredExpandedHeight
    property bool cardExpanded: true
    readonly property var heroItems: card.board ? [] : [homeSide.crest, score, awaySide.crest]

    component Side: Item {
        id: side
        property var team: null
        property var scorers: []
        readonly property alias crest: plate
        y: 26
        width: 124
        height: card.height

        MaterialShape {
            id: plate
            anchors.horizontalCenter: parent.horizontalCenter
            implicitSize: 76
            shape: plateHover.hovered ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie9Sided
            color: Appearance.colors.colSecondaryContainer
            HoverHandler {
                id: plateHover
            }
            Image {
                id: picture
                anchors.centerIn: parent
                width: 48
                height: 48
                source: String(side.team?.logo ?? "")
                sourceSize: Qt.size(128, 128)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
            }
            MaterialSymbol {
                anchors.centerIn: parent
                visible: picture.status !== Image.Ready
                text: "sports_soccer"
                fill: 1
                iconSize: 40
                color: Appearance.colors.colOnSecondaryContainer
            }
        }
        StyledText {
            id: teamName
            y: 84
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: String(side.team?.name ?? "")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 680 })
            color: Appearance.colors.colOnLayer0
        }
        Column {
            y: 108
            width: parent.width
            Repeater {
                model: side.scorers
                delegate: StyledText {
                    required property string modelData
                    width: side.width
                    height: 18
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.features: ({ "tnum": 1 })
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }

    // ── What is being played, and how far in ─────────────────────────────────
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 27
        spacing: 6
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 8
            height: 8
            radius: 4
            color: Appearance.m3colors.m3error
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: String(card.game?.status ?? "")
            width: Math.min(implicitWidth, card.board ? 330 : 96)
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
            font.features: ({ "tnum": 1 })
            color: Appearance.colors.colSubtext
        }
    }

    // ── Two sides ────────────────────────────────────────────────────────────
    Side {
        id: homeSide
        visible: !card.board
        x: 14
        team: card.game?.home ?? null
        scorers: card.homeScorers
    }
    Side {
        id: awaySide
        visible: !card.board
        x: card.width - 14 - width
        team: card.game?.away ?? null
        scorers: card.awayScorers
    }
    LiveTime {
        id: score
        visible: !card.board
        value: String(card.game?.home?.score ?? "0") + "–" + String(card.game?.away?.score ?? "0")
        pixelSize: 54
        target: ({ x: 122, width: card.width - 244, middle: 72, align: 0 })
        onValueChanged: if (score.settled) score.pulse()
    }

    // ── Or a table ───────────────────────────────────────────────────────────
    Column {
        visible: card.board
        x: 26
        y: 56
        width: card.width - 52
        Repeater {
            model: card.leaders
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                width: parent.width
                height: 30
                StyledText {
                    id: rank
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    text: String(row.index + 1)
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.features: ({ "tnum": 1 })
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    x: rank.width
                    width: parent.width - x - result.width - 10
                    text: String(row.modelData.name ?? "")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: row.index === 0 ? 720 : 520 })
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    id: result
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(row.modelData.score ?? "")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.features: ({ "tnum": 1 })
                    color: row.index === 0 ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                }
            }
        }
    }

    // ── The foot: whatever else is on, and the page of this one ──────────────
    Item {
        x: 24
        y: card.bodyHeight + 14
        width: card.width - 48
        height: 36

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: card.others.length === 0
            x: 4
            width: parent.width - 48
            text: String(card.game?.league ?? "")
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colSubtext
        }
        ListView {
            id: chips
            width: parent.width - 36 - 8
            height: 36
            orientation: ListView.Horizontal
            spacing: 6
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            layer.enabled: chips.contentWidth > chips.width
            layer.effect: EdgeFadeMask {
                verticalAxis: false
                startClear: chips.atXBeginning ? -0.01 : 0
                startSolid: chips.atXBeginning ? 0 : 28 / chips.width
                endSolid: chips.atXEnd ? 1 : 1 - 28 / chips.width
                endClear: chips.atXEnd ? 1.01 : 1
            }
            model: ScriptModel {
                values: card.others.map(game => String(game.id))
            }
            delegate: TrayChip {
                id: chip
                required property string modelData
                readonly property var other: card.games.find(game => String(game.id) === chip.modelData) ?? null
                counting: true
                label: !chip.other ? "" : chip.other.isLeaderboard ? String(chip.other.name ?? "").slice(0, 18)
                    : String(chip.other.home?.name ?? "").slice(0, 3).toUpperCase() + " " + chip.other.home?.score
                        + "–" + chip.other.away?.score + " " + String(chip.other.away?.name ?? "").slice(0, 3).toUpperCase()
                onClicked: card.chosen = chip.modelData
                StyledToolTip {
                    text: String(chip.other?.name ?? "")
                }
            }
        }
        TrayChip {
            anchors.right: parent.right
            visible: String(card.game?.link ?? "") !== ""
            symbol: "open_in_new"
            Accessible.name: Translation.tr("Match details")
            onClicked: Qt.openUrlExternally(String(card.game.link))
            StyledToolTip {
                text: Translation.tr("Match details")
            }
        }
    }
}
