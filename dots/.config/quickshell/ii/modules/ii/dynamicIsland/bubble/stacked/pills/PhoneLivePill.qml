pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A live notification on the phone: for generic apps (delivery, ride) a MarkerPill with
 * the app icon, rim progress and ETA; for live sports cards (e.g. Sports from Google),
 * both club crests flanking the score (or kickoff time) and status, like SportsPill.
 */
Item {
    id: way
    required property var host

    readonly property var live: KdeConnectService.activeLive ?? null
    readonly property var view: way.live ? KdeConnectService.liveView(way.live) : null
    readonly property var match: way.view?.match ?? null
    readonly property bool hasCrests: way.match !== null
        && String(way.match.homeLogo ?? "") !== ""
        && String(way.match.awayLogo ?? "") !== ""
    readonly property bool hasScore: way.match !== null
        && String(way.match.homeScore ?? "") !== ""
        && String(way.match.awayScore ?? "") !== ""

    property double now: Date.now()
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: way.visible && (way.live?.chrono ?? 0) > 0 && !way.view?.chipValue && !way.hasCrests
        onTriggered: way.now = Date.now()
    }

    function shortMatchStatus(s): string {
        const raw = String(s ?? "").trim();
        if (/^full[\s-]*time$/i.test(raw)) return "FT";
        if (/^half[\s-]*time$/i.test(raw)) return "HT";
        return raw;
    }

    readonly property string matchCenterText: way.hasScore
        ? `${way.match.homeScore}–${way.match.awayScore}`
        : "vs"
    readonly property string matchTailText: way.hasScore
        ? way.shortMatchStatus(way.match.status)
        : String(way.match?.kickoff || way.view?.chipValue || "")

    readonly property string fallbackText: {
        if (way.match) {
            if (way.hasScore)
                return `${way.match.home} ${way.match.homeScore}–${way.match.awayScore} ${way.match.away}`;
            const time = String(way.match.kickoff || way.view?.chipValue || "");
            return time !== "" ? `${way.match.home} vs ${way.match.away} · ${time}` : `${way.match.home} vs ${way.match.away}`;
        }
        return way.view?.chipValue || KdeConnectService.liveClock(way.live, way.now) || way.view?.status || "";
    }

    readonly property real inset: Math.max(3, Math.round(way.host.diameter * 0.14))
    readonly property real crestSize: way.host.diameter - 2 * way.inset
    readonly property bool wide: !way.host.compact
    readonly property real sportsPreferredWidth: Math.round(way.inset + sportsRow.x + sportsRow.implicitWidth + way.host.endPadding)
    readonly property real preferredWidth: way.hasCrests ? way.sportsPreferredWidth : markerPill.preferredWidth
    readonly property var heroItems: way.hasCrests ? [homeCrest, centerLabel, awayCrest] : markerPill.heroItems

    component Crest: Item {
        id: crestItem
        property string source: ""
        width: way.crestSize
        height: way.crestSize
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

    // ── Sports mode (with club crests) ───────────────────────────────────────
    Crest {
        id: homeCrest
        visible: way.hasCrests
        x: way.inset
        anchors.verticalCenter: parent.verticalCenter
        source: String(way.match?.homeLogo ?? "")
    }
    Row {
        id: sportsRow
        visible: way.hasCrests && opacity > 0
        x: homeCrest.x + homeCrest.width + 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        opacity: way.wide ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(sportsRow)
        }
        StyledText {
            id: centerLabel
            anchors.verticalCenter: parent.verticalCenter
            text: way.matchCenterText
            textFormat: Text.PlainText
            font.pixelSize: way.hasScore ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.smaller
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: way.hasScore ? 760 : 620 })
            font.features: ({ "tnum": 1 })
            color: way.hasScore ? way.host.colText : Appearance.colors.colSubtext
        }
        Crest {
            id: awayCrest
            anchors.verticalCenter: parent.verticalCenter
            source: String(way.match?.awayLogo ?? "")
        }
        StyledText {
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: way.matchTailText
            textFormat: Text.PlainText
            width: Math.min(implicitWidth, way.host.diameter * 2)
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 680 })
            font.features: ({ "tnum": 1 })
            color: way.hasScore ? Appearance.colors.colSubtext : way.host.colText
        }
    }

    // ── Generic live notification mode (and crestless fallback) ──────────────
    MarkerPill {
        id: markerPill
        anchors.fill: parent
        visible: !way.hasCrests
        host: way.host
        picture: way.view?.iconPath ?? ""
        symbol: "electric_moped"
        shape: MaterialShape.Shape.Circle
        text: way.fallbackText
        tabular: true
        progress: way.view && !way.view.indeterminate ? way.view.progress : -1
    }
}
