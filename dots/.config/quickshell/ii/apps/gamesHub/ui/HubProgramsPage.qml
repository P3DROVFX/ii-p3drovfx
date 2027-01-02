pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.services

/**
 * Every program of this machine, by name and by what is typed.
 */
Item {
    id: root

    property real pageTop: 0
    /// There is no art here: see Hub.qml.
    readonly property var game: null
    readonly property var programs: HubState.query !== "" ? HubPrograms.search(HubState.query) : HubPrograms.all
    readonly property int index: Math.max(0, root.programs.findIndex(p => p.id === HubState.places.programs))
    readonly property var program: root.programs[root.index] ?? null
    readonly property int columns: 8

    function choose(index: int): void {
        HubState.zone = "grid";
        HubState.remember("programs", root.programs[index].id);
    }

    function act(name: string): bool {
        switch (name) {
        case "up":
            if (root.index < root.columns)
                return false;
            root.choose(root.index - root.columns);
            return true;
        case "down":
            if (Math.floor(root.index / root.columns) < Math.floor((root.programs.length - 1) / root.columns))
                root.choose(Math.min(root.index + root.columns, root.programs.length - 1));
            return true;
        case "left":
        case "right": {
            const to = root.index + (name === "left" ? -1 : 1);
            if (root.programs[to])
                root.choose(to);
            return true;
        }
        case "previous":
        case "next":
            if (root.program)
                root.choose(Math.max(0, Math.min(root.index + (name === "next" ? 1 : -1) * root.columns * 4, root.programs.length - 1)));
            return true;
        case "accept":
            if (root.program)
                HubPrograms.open(root.program);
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
        spacing: Math.round(16 * HubTheme.u)

        HubSearchField {
            hint: HubText.tr("Name of the program")
        }
        HubLabel {
            height: bar.height
            text: root.programs.length
            color: HubTheme.m3onSurfaceVariant
        }
        HubLabel {
            height: bar.height
            width: Math.min(implicitWidth, root.width - x - bar.x * 2)
            text: HubState.zone === "grid" && root.program ? root.program.comment || root.program.genericName : ""
        }
    }

    HubLabel {
        visible: root.programs.length === 0
        anchors.centerIn: parent
        text: HubState.query === "" ? HubText.tr("No programs were found") : HubText.fill("No program has “%1” in its name", HubState.query)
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
        cellHeight: Math.round(196 * HubTheme.u)
        model: root.programs
        currentIndex: -1

        function show(): void {
            if (root.programs.length === 0)
                return;
            const from = grid.contentY;
            grid.positionViewAtIndex(root.index, GridView.Contain);
            const to = grid.contentY;
            if (from !== to && glide.ready) {
                grid.contentY = from;
                glide.to = to;
                glide.restart();
            }
        }
        function start(): void {
            grid.show();
            glide.ready = true;
        }
        Component.onCompleted: Qt.callLater(grid.start)
        onMovementStarted: glide.stop()

        HubMove {
            id: glide
            property bool ready: false
            target: grid
            property: "contentY"
            motion: Appearance.animation.elementMoveEnter
        }

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property bool focused: HubState.zone === "grid" && !HubState.searching && cell.index === root.index
            property real lit: cell.focused ? 1 : 0
            width: grid.cellWidth
            height: grid.cellHeight

            Behavior on lit {
                HubMove {
                    motion: cell.focused ? Appearance.animation.elementMoveSmall : Appearance.animation.elementMoveFast
                }
            }

            Rectangle {
                width: parent.width - Math.round(16 * HubTheme.u)
                height: parent.height - Math.round(16 * HubTheme.u)
                radius: Math.round(28 * HubTheme.u)
                color: cell.focused ? HubTheme.m3primary : HubTheme.alpha(mouse.containsMouse ? HubTheme.m3surfaceContainerHighest : HubTheme.m3surfaceContainerHigh, 0.85)
                Behavior on color {
                    HubTint {}
                }

                Image {
                    id: picture
                    readonly property string path: Quickshell.iconPath(cell.modelData.icon, true)
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.round(26 * HubTheme.u)
                    width: Math.round(80 * HubTheme.u)
                    height: width
                    source: path
                    sourceSize: Qt.size(width, height)
                    asynchronous: true
                    scale: 1 + 0.12 * cell.lit
                }
                HubIcon {
                    visible: picture.path === ""
                    anchors.centerIn: picture
                    text: "apps"
                    size: 56
                    color: cell.focused ? HubTheme.m3onPrimary : HubTheme.m3onSurfaceVariant
                }
                HubLabel {
                    y: Math.round(124 * HubTheme.u)
                    x: Math.round(12 * HubTheme.u)
                    width: parent.width - 2 * x
                    horizontalAlignment: Text.AlignHCenter
                    text: cell.modelData.name
                    color: cell.focused ? HubTheme.m3onPrimary : HubTheme.m3onSurface
                    weight: Font.DemiBold
                }
                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        HubState.searching = false;
                        root.choose(cell.index);
                        HubPrograms.open(cell.modelData);
                    }
                }
            }
        }
    }
}
