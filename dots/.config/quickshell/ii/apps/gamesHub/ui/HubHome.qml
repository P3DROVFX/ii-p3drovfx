pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.services

/**
 * The chosen game, and the lists under it. Going down the lists, the hero gives its place to them.
 */
Item {
    id: root

    /// Above it there is the navigation.
    property real pageTop: 0
    /// The lists that have something, with at most what somebody would go through sideways.
    /// Under the first one: what was chosen there does not move when a download begins.
    readonly property var lists: Array.from(GamesConfig.options.lists).map((name, i) => i === 0 ? [name, "downloads"] : [name]).reduce((all, some) => all.concat(some), []).map(name => {
        const games = GameLibrary.list(name);
        return { name: name, total: games.length, games: games.slice(0, 40) };
    }).filter(list => list.total > 0)
    readonly property int row: Math.max(0, Math.min(HubState.row, root.lists.length - 1))
    readonly property int column: root.columnOf(root.lists[root.row])
    readonly property var game: root.lists[root.row]?.games[root.column] ?? null

    readonly property real rowHeight: Math.round(288 * HubTheme.u)
    readonly property real heroHeight: Math.round(({
            banner: 384,
            lists: 108,
            hero: 636
        })[GamesConfig.options.layout] * HubTheme.u) || Math.round(384 * HubTheme.u)
    readonly property real scrolled: page.contentY / root.heroHeight

    function columnOf(list: var): int {
        return list ? Math.max(0, list.games.findIndex(g => g.id === HubState.places[list.name])) : 0;
    }

    function choose(row: int, column: int): void {
        const list = root.lists[row];
        HubState.summary = null;
        HubState.zone = "rows";
        HubState.row = row;
        HubState.remember(list.name, list.games[column].id);
        root.follow();
    }

    function follow(): void {
        const first = HubState.zone !== "rows" || root.row === 0;
        glide.to = first ? 0 : Math.min(root.heroHeight + root.row * root.rowHeight, page.contentHeight - page.height);
        glide.restart();
    }

    function heroAct(index: int): void {
        HubState.summary = null;
        switch (HubState.actions(root.game)[index]) {
        case "play":
            HubState.play(root.game);
            break;
        case "favorite":
            HubState.toggleFavorite(root.game);
            break;
        case "details":
            HubState.openDetails(root.game.id);
            break;
        case "more":
            HubState.openSheet("game", root.game.id);
            break;
        }
    }

    function act(name: string): bool {
        if (!root.game)
            return false;
        const inRows = HubState.zone === "rows";
        const compact = GamesConfig.options.layout === "lists";
        switch (name) {
        case "up":
            if (!inRows)
                return false;
            if (root.row > 0) {
                HubState.row = root.row - 1;
            } else if (compact) {
                return false;
            } else {
                HubState.zone = "hero";
                HubState.action = 0;
            }
            root.follow();
            return true;
        case "down":
            if (!inRows) {
                HubState.zone = "rows";
                HubState.row = 0;
            } else if (root.row < root.lists.length - 1) {
                HubState.row = root.row + 1;
            }
            root.follow();
            return true;
        case "left":
        case "right": {
            const step = name === "left" ? -1 : 1;
            if (!inRows)
                HubState.action = Math.max(0, Math.min(HubState.action + step, HubState.actions(root.game).length - 1));
            else if (root.lists[root.row].games[root.column + step])
                root.choose(root.row, root.column + step);
            // Also after the wheel took the page somewhere else.
            root.follow();
            return true;
        }
        case "previous":
        case "next":
            HubState.zone = "rows";
            root.choose(root.row, Math.max(0, Math.min(root.column + (name === "next" ? 6 : -6), root.lists[root.row].games.length - 1)));
            return true;
        case "favorite":
            HubState.toggleFavorite(root.game);
            return true;
        case "details":
            HubState.openDetails(root.game.id);
            return true;
        case "accept":
            if (inRows)
                HubState.play(root.game);
            else
                root.heroAct(HubState.action);
            return true;
        case "menu":
            if (root.game.state !== "launcher")
                HubState.openSheet("game", root.game.id);
            return true;
        case "back":
            if (inRows && root.row === 0)
                return false;
            HubState.zone = "rows";
            HubState.row = 0;
            root.follow();
            return true;
        }
        return false;
    }

    onRowChanged: {
        root.keepName();
        root.follow();
    }
    onListsChanged: {
        // It left the list where it was asked for, and what took its place there is another game.
        if (HubDownloads.ids.includes(HubDownloads.wanted)) {
            if (HubState.rowName === "available" && HubState.zone === "rows") {
                HubState.rowName = "downloads";
                HubState.remember("downloads", HubDownloads.wanted);
            }
            HubDownloads.wanted = "";
        }
        const at = root.lists.findIndex(list => list.name === HubState.rowName);
        if (at >= 0)
            HubState.row = at;
        root.keepName();
    }

    function keepName(): void {
        HubState.rowName = root.lists[root.row]?.name ?? "";
    }

    // Built again after a game or the library, it is where it was, with no movement.
    Component.onCompleted: root.settle()

    function settle(): void {
        root.follow();
        glide.complete();
    }

    Flickable {
        id: page
        anchors.fill: parent
        anchors.topMargin: root.pageTop
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // The end leaves a whole list at the top, and not the lower half of one.
        contentHeight: root.heroHeight + root.lists.length * root.rowHeight + height % root.rowHeight
        onMovementStarted: glide.stop()

        HubMove {
            id: glide
            target: page
            property: "contentY"
            motion: Appearance.animation.elementMoveEnter
        }

        HubHero {
            width: page.width
            height: root.heroHeight
            opacity: Math.max(0, 1 - root.scrolled * 1.5)
            compact: GamesConfig.options.layout === "lists"
            game: root.game
            summary: HubState.summary?.id === root.game?.id ? HubState.summary : null
            focused: HubState.zone === "hero" ? HubState.action : -1
            onAct: index => {
                HubState.zone = "hero";
                HubState.action = index;
                root.heroAct(index);
            }
        }

        Repeater {
            model: root.lists.length

            Loader {
                id: slot
                required property int index
                readonly property var list: root.lists[index] ?? null
                y: root.heroHeight + index * root.rowHeight
                transform: Translate {
                    id: place
                }
                // One after the other, when the page is opened.
                SequentialAnimation {
                    running: slot.index < 3
                    PropertyAction {
                        target: slot
                        property: "opacity"
                        value: 0
                    }
                    PauseAnimation {
                        duration: 60 * slot.index
                    }
                    ParallelAnimation {
                        HubMove {
                            target: slot
                            property: "opacity"
                            to: 1
                            motion: Appearance.animation.elementMoveEnter
                        }
                        HubMove {
                            target: place
                            property: "y"
                            from: Math.round(40 * HubTheme.u)
                            to: 0
                            motion: Appearance.animation.elementMoveEnter
                        }
                    }
                }
                width: page.width
                height: root.rowHeight
                // The covers of a list that is out of sight are not kept.
                active: slot.list !== null && y < page.contentY + page.height && y + height > page.contentY

                sourceComponent: CoverRail {
                    name: slot.list.name
                    games: slot.list.games
                    total: slot.list.total
                    // With the hero out of sight, somebody has to say which game this is.
                    caption: focused && slot.index > 0 && root.game ? `${root.game.title}  ·  ${HubText.line(root.game)}` : ""
                    index: root.columnOf(slot.list)
                    focused: HubState.zone === "rows" && root.row === slot.index
                    onClicked: index => {
                        const again = focused && index === root.column;
                        root.choose(slot.index, index);
                        if (again)
                            HubState.play(root.game);
                    }
                    onMenu: index => {
                        root.choose(slot.index, index);
                        root.act("menu");
                    }
                }
            }
        }
    }
}
