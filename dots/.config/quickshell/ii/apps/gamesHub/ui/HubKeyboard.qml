pragma ComponentBehavior: Bound

import QtQuick
import qs.services

/**
 * Letters for a search with the controller.
 */
Rectangle {
    id: root

    readonly property var rows: [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l", "-"],
        ["z", "x", "c", "v", "b", "n", "m", "space", "erase", "done"]
    ]
    property int row: 1
    property int column: 0

    width: keys.width + Math.round(40 * HubTheme.u)
    height: keys.height + Math.round(40 * HubTheme.u)
    radius: Math.round(28 * HubTheme.u)
    color: HubTheme.m3surfaceContainerHigh

    function act(name: string): void {
        switch (name) {
        case "up":
            root.row = Math.max(0, root.row - 1);
            break;
        case "down":
            root.row = Math.min(root.rows.length - 1, root.row + 1);
            break;
        case "left":
            root.column = (root.column + 9) % 10;
            break;
        case "right":
            root.column = (root.column + 1) % 10;
            break;
        case "accept":
            root.press(root.rows[root.row][root.column]);
            break;
        case "favorite":
            root.press("erase");
            break;
        case "search":
            root.press("space");
            break;
        }
    }

    function press(key: string): void {
        if (key === "done")
            HubState.searching = false;
        else if (key === "erase")
            HubState.query = HubState.query.slice(0, -1);
        else if (key !== "space")
            HubState.query += key;
        else if (HubState.query !== "" && !HubState.query.endsWith(" "))
            HubState.query += " ";
    }

    // So that a click between two keys is not one on the game behind.
    MouseArea {
        anchors.fill: parent
    }

    Column {
        id: keys
        anchors.centerIn: parent
        spacing: Math.round(6 * HubTheme.u)

        Repeater {
            model: root.rows

            Row {
                id: line
                required property var modelData
                required property int index
                spacing: Math.round(6 * HubTheme.u)

                Repeater {
                    model: line.modelData

                    HubButton {
                        required property string modelData
                        required property int index
                        readonly property string symbol: ({
                                space: "space_bar",
                                erase: "backspace",
                                done: "check"
                            })[modelData] ?? ""
                        size: 56
                        width: Math.round(64 * HubTheme.u)
                        face: symbol
                        label: symbol === "" ? modelData.toUpperCase() : ""
                        focused: root.row === line.index && root.column === index
                        onActivated: {
                            root.row = line.index;
                            root.column = index;
                            root.press(modelData);
                        }
                    }
                }
            }
        }
    }
}
