pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.overview

/** Dashboard › Overview: the "Up next" hero and the bento of cards. */
Item {
    id: page

    property var host: null
    property var params: ({})
    readonly property var dash: page.host.dash

    readonly property string pageTitle: Translation.tr("Dashboard")
    readonly property string pageSubtitle: DashboardFormat.capitalize(DashboardFormat.longDay(page.dash.today)) + " · "
        + Translation.tr("%1 and %2 today").arg(DashboardFormat.plural(page.dash.todayEvents.length, "%1 event", "%1 events"))
            .arg(DashboardFormat.plural(page.dash.todayOpenCount, "%1 task", "%1 tasks"))

    function handleKey(event): bool {
        return false;
    }

    function createDefault(fromButton): bool {
        return false;
    }

    BentoLayout {
        id: bento
        windowWidth: page.host.width
        width: page.host.sheetOpen ? page.host.settledWidth : page.width
        height: page.height
        sheetOpen: page.host.sheetOpen
    }

    // In the two-column layouts the hero stays put and only the cards scroll.
    NextUpHero {
        id: fixedHero
        visible: !bento.scrollHero
        host: page.host
        x: bento.hero.x
        y: bento.hero.y
        width: bento.hero.w
        height: bento.hero.h
    }

    StyledFlickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: bento.contentHeight
        interactive: bento.mode !== "wide"
        clip: bento.mode !== "wide"

        NextUpHero {
            visible: bento.scrollHero
            host: page.host
            band: bento.heroBand
            x: bento.hero.x
            y: bento.hero.y
            width: bento.hero.w
            height: bento.hero.h
        }

        TasksCard {
            host: page.host
            x: bento.cards.tasks.x
            y: bento.cards.tasks.y
            width: bento.cards.tasks.w
            height: bento.cards.tasks.h
        }

        BoardCard {
            id: boardCard
            host: page.host
            x: bento.cards.board.x
            y: bento.cards.board.y
            width: bento.cards.board.w
            height: bento.cards.board.h
        }

        SpacesCard {
            host: page.host
            x: bento.cards.spaces.x
            y: bento.cards.spaces.y
            width: bento.cards.spaces.w
            height: bento.cards.spaces.h
        }

        HabitsCard {
            host: page.host
            x: bento.cards.habits.x
            y: bento.cards.habits.y
            width: bento.cards.habits.w
            height: bento.cards.habits.h
        }
    }

    // "Board below": the board is out of sight in the scrolling layouts.
    Pill {
        anchors.horizontalCenter: flick.horizontalCenter
        anchors.horizontalCenterOffset: bento.scrollHero ? 0 : (bento.ax / 2)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        visible: bento.mode !== "wide" && flick.contentY + flick.height < boardCard.y + 60
        symbol: "arrow_downward"
        label: Translation.tr("Board below")
        bg: DashboardStyle.sc
        fg: DashboardStyle.onsc
        interactive: true
        onClicked: flick.contentY = Math.min(flick.contentHeight - flick.height, boardCard.y)
    }
}
