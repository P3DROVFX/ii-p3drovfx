pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.core

/**
 * A live game: a crest either side of the score, and the minute. Behind another bubble, the
 * crest of whoever is followed; when somebody scores, theirs.
 */
Item {
    id: pill
    required property var host

    readonly property var source: IslandPolicy.sourceFor(pill.parent, "sports")
    readonly property var live: pill.source?.liveGame ?? null
    /** Kept while the bubble goes home. */
    property var game: null
    onLiveChanged: if (pill.live) pill.game = pill.live
    readonly property bool board: pill.game?.isLeaderboard === true
    readonly property bool away: !pill.board && pill.source?.followsAway === true
    /** Whoever is followed stands first, whichever ground they are on. */
    readonly property var first: pill.away ? pill.game?.away : pill.game?.home
    readonly property var second: pill.away ? pill.game?.home : pill.game?.away
    readonly property string crest: String(pill.host.news?.logo || pill.first?.logo || "")

    readonly property real inset: Math.max(3, Math.round(pill.host.diameter * 0.14))
    readonly property real crestSize: pill.host.diameter - 2 * pill.inset
    readonly property bool wide: pill.game !== null && !pill.host.compact
    readonly property real preferredWidth: !pill.game ? pill.host.diameter
        : Math.round(pill.inset + line.x + line.implicitWidth + pill.host.endPadding)
    readonly property var heroItems: pill.board ? [mark] : pill.away ? [null, score, mark] : [mark, score, other]

    component Crest: Item {
        id: crestItem
        property string source: ""
        width: pill.crestSize
        height: pill.crestSize
        Image {
            id: picture
            anchors.fill: parent
            source: crestItem.source
            sourceSize: Qt.size(64, 64)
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
            iconSize: Math.round(parent.width * 0.86)
            color: Appearance.colors.colPrimary
        }
    }

    Crest {
        id: mark
        x: pill.inset
        anchors.verticalCenter: parent.verticalCenter
        source: pill.crest
    }
    Row {
        id: line
        x: mark.x + mark.width + 7
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7
        opacity: pill.wide ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(line)
        }
        RecordTimerText {
            id: score
            anchors.verticalCenter: parent.verticalCenter
            value: pill.board ? String(pill.game?.leaders?.[0]?.name ?? "").split(" ").pop()
                : String(pill.first?.score ?? "") + "–" + String(pill.second?.score ?? "")
            pixelSize: Appearance.font.pixelSize.normal
            weight: 760
            colText: pill.host.colText
            animate: !Appearance.reducedMotion && pill.wide
        }
        Crest {
            id: other
            visible: !pill.board
            anchors.verticalCenter: parent.verticalCenter
            source: String(pill.second?.logo ?? "")
        }
        StyledText {
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: String(pill.game?.status ?? "")
            width: Math.min(implicitWidth, pill.host.diameter * 1.6)
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.features: ({ "tnum": 1 })
            color: Appearance.colors.colSubtext
        }
    }
}
