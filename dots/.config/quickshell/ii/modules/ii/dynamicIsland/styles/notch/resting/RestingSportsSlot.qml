pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: sportsSlot
sideId: "sports"
contentWidth: sportsGlance.implicitWidth

Row {
    id: sportsGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 5
    readonly property var game: face.isPresent("sports") ? face.sportsGame : null
    readonly property bool isLeaderboard: Boolean(sportsGlance.game?.isLeaderboard)
    readonly property var leader: (sportsGlance.game?.leaders && sportsGlance.game.leaders.length > 0)
        ? sportsGlance.game.leaders[0] : null
    readonly property int crestSize: Math.round(face.glanceSize * 0.62)
    readonly property string leaderboardText: {
        const l = sportsGlance.leader;
        if (l && l.shortName) {
            if (l.score && l.score.length > 0)
                return l.shortName + " " + l.score;
            return "P" + (l.pos || 1) + " " + l.shortName;
        }
        return String(sportsGlance.game?.league || sportsGlance.game?.name || "");
    }

    Image {
        visible: String(source).length > 0
        anchors.verticalCenter: parent.verticalCenter
        width: sportsGlance.crestSize
        height: sportsGlance.crestSize
        source: sportsGlance.isLeaderboard
            ? (sportsGlance.game?.leagueLogo || sportsGlance.leader?.logo || "")
            : (sportsGlance.game?.home?.logo ?? "")
        sourceSize: Qt.size(sportsGlance.crestSize * 2, sportsGlance.crestSize * 2)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: sportsGlance.isLeaderboard
            ? sportsGlance.leaderboardText
            : ((sportsGlance.game?.home?.score ?? "") + "–" + (sportsGlance.game?.away?.score ?? ""))
        color: Appearance.colors.colOnLayer0
        font.family: face.clockFamily
        font.pixelSize: sportsGlance.isLeaderboard ? (face.clockSize - 1) : face.clockSize
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }

    Image {
        visible: !sportsGlance.isLeaderboard && String(source).length > 0
        anchors.verticalCenter: parent.verticalCenter
        width: sportsGlance.crestSize
        height: sportsGlance.crestSize
        source: sportsGlance.game?.away?.logo ?? ""
        sourceSize: Qt.size(sportsGlance.crestSize * 2, sportsGlance.crestSize * 2)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
    }

    Text {
        visible: text.length > 0
        anchors.verticalCenter: parent.verticalCenter
        text: sportsGlance.game?.status ?? ""
        color: Appearance.colors.colSubtext
        font.family: face.clockFamily
        font.pixelSize: face.clockSize - 3
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }
}
}
