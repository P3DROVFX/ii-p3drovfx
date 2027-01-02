pragma ComponentBehavior: Bound

import QtQuick
import qs.services

/**
 * Every game, by where it comes from and by what is typed. Typing anywhere in the hub ends here.
 */
Item {
    id: root

    property real pageTop: 0
    readonly property var filters: {
        const names = ["favorites", "steam", "heroic", "lutris", "emulators", "available", "hidden"].filter(name => GameLibrary.list(name).length > 0);
        return ["all"].concat(names);
    }
    readonly property string filter: root.filters.includes(HubState.filter) ? HubState.filter : "all"
    readonly property var games: HubState.query !== "" ? GameLibrary.search(HubState.query) : GameLibrary.list(root.filter)
    readonly property int index: Math.max(0, root.games.findIndex(g => g.id === HubState.places.library))
    readonly property var game: root.games[root.index] ?? null
    readonly property int columns: 8

    function choose(index: int): void {
        HubState.zone = "grid";
        HubState.remember("library", root.games[index].id);
    }

    function pick(name: string): void {
        HubState.query = "";
        HubState.filter = name;
        grid.positionViewAtBeginning();
    }

    function act(name: string): bool {
        const inGrid = HubState.zone === "grid" && root.game !== null;
        const at = root.filters.indexOf(root.filter);
        switch (name) {
        case "up":
            if (!inGrid)
                return false;
            if (root.index >= root.columns)
                root.choose(root.index - root.columns);
            else
                HubState.zone = "filters";
            return true;
        case "down":
            if (!root.game)
                return true;
            if (!inGrid)
                HubState.zone = "grid";
            else if (Math.floor(root.index / root.columns) < Math.floor((root.games.length - 1) / root.columns))
                root.choose(Math.min(root.index + root.columns, root.games.length - 1));
            return true;
        case "left":
        case "right": {
            const step = name === "left" ? -1 : 1;
            if (!inGrid) {
                if (root.filters[at + step])
                    root.pick(root.filters[at + step]);
            } else if (root.games[root.index + step]) {
                root.choose(root.index + step);
            }
            return true;
        }
        case "previous":
        case "next": {
            const to = at + (name === "next" ? 1 : -1);
            if (root.filters[to])
                root.pick(root.filters[to]);
            return true;
        }
        case "accept":
            if (inGrid)
                HubState.play(root.game);
            else if (root.game)
                HubState.zone = "grid";
            return true;
        case "menu":
            if (root.game)
                HubState.openSheet("game", root.game.id);
            return true;
        case "back":
            if (HubState.query !== "")
                HubState.query = "";
            else
                HubState.go("home", "rows");
            return true;
        }
        return false;
    }

    onIndexChanged: grid.show()

    Row {
        id: bar
        anchors {
            top: parent.top
            topMargin: root.pageTop
            left: parent.left
            leftMargin: Math.round(56 * HubTheme.u)
        }
        height: Math.round(52 * HubTheme.u)
        spacing: Math.round(8 * HubTheme.u)

        Rectangle {
            visible: HubState.query !== ""
            width: Math.max(Math.round(360 * HubTheme.u), typed.width + Math.round(90 * HubTheme.u))
            height: parent.height
            radius: height / 2
            color: HubTheme.m3secondaryContainer

            HubIcon {
                x: Math.round(16 * HubTheme.u)
                anchors.verticalCenter: parent.verticalCenter
                text: "search"
                color: HubTheme.m3onSecondaryContainer
            }
            HubLabel {
                id: typed
                x: Math.round(52 * HubTheme.u)
                anchors.verticalCenter: parent.verticalCenter
                text: HubState.query
                color: HubTheme.m3onSecondaryContainer
                font.pixelSize: Math.round(20 * HubTheme.u)
                font.weight: Font.DemiBold
            }
            Rectangle {
                x: typed.x + typed.width + Math.round(3 * HubTheme.u)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(2 * HubTheme.u)
                height: Math.round(24 * HubTheme.u)
                color: HubTheme.m3onSecondaryContainer
            }
        }
        Repeater {
            model: HubState.query === "" ? root.filters : []

            HubButton {
                required property string modelData
                size: 52
                text: HubText.listName(modelData)
                selected: root.filter === modelData
                focused: selected && HubState.zone === "filters"
                onPressed: {
                    HubState.zone = "filters";
                    root.pick(modelData);
                }
            }
        }
        HubLabel {
            leftPadding: Math.round(8 * HubTheme.u)
            height: parent.height
            text: root.games.length
            color: HubTheme.m3onSurfaceVariant
        }
        HubLabel {
            leftPadding: Math.round(12 * HubTheme.u)
            height: parent.height
            width: Math.min(implicitWidth, root.width - x - bar.x * 2)
            text: HubState.zone === "grid" && root.game ? `${root.game.title}  ·  ${HubText.line(root.game)}` : ""
        }
    }

    HubLabel {
        visible: root.games.length === 0 && GameLibrary.ready
        anchors.centerIn: parent
        text: HubState.query !== "" ? HubText.fill("No game has “%1” in its name", HubState.query) : HubText.tr("Nothing here")
        color: HubTheme.m3onSurfaceVariant
        font.pixelSize: Math.round(24 * HubTheme.u)
    }

    GridView {
        id: grid
        anchors {
            fill: parent
            topMargin: root.pageTop + Math.round(72 * HubTheme.u)
            leftMargin: Math.round(56 * HubTheme.u)
        }
        rightMargin: Math.round(56 * HubTheme.u)
        bottomMargin: Math.round(40 * HubTheme.u)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 0
        cellWidth: Math.floor((width - rightMargin) / root.columns)
        cellHeight: Math.round(324 * HubTheme.u)
        model: root.games
        currentIndex: -1

        function show(): void {
            if (root.games.length > 0)
                grid.positionViewAtIndex(root.index, GridView.Contain);
        }
        Component.onCompleted: Qt.callLater(grid.show)

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property bool focused: HubState.zone === "grid" && cell.index === root.index
            width: grid.cellWidth
            height: grid.cellHeight

            GameCover {
                id: cover
                game: cell.modelData
                coverWidth: 180
                coverHeight: 250
                focused: cell.focused
                current: cell.index === root.index
                onClicked: {
                    const again = cell.focused;
                    root.choose(cell.index);
                    if (again)
                        HubState.play(root.game);
                }
                onMenu: {
                    root.choose(cell.index);
                    HubState.openSheet("game", root.game.id);
                }
            }
            HubLabel {
                visible: !cell.focused
                y: Math.round(258 * HubTheme.u)
                width: Math.round(180 * HubTheme.u)
                text: cell.modelData.title
                color: HubTheme.m3onSurfaceVariant
                font.pixelSize: Math.round(17 * HubTheme.u)
            }
        }
    }
}
