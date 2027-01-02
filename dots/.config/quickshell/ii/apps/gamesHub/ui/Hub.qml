pragma ComponentBehavior: Bound

import QtQuick
import qs.services

/**
 * The hub: what is on the screen now, and who gets each command.
 *
 * There is no Qt focus inside: keys become the commands below, and each page knows which of
 * its things they are for. A controller only has to call command() with the same names.
 */
FocusScope {
    id: root

    /// What the bar takes at the top.
    property real reserved: 0
    readonly property real navTop: root.reserved + Math.round(24 * HubTheme.u)
    readonly property real pageTop: root.navTop + Math.round(76 * HubTheme.u)
    readonly property bool atHome: HubState.page === "home"

    focus: true

    /// up, down, left, right, accept, back, menu, previous, next, home.
    function command(name: string): void {
        if (name === "undo") {
            HubState.undo();
        } else if (status.item) {
            status.item.act(name);
        } else if (sheet.item) {
            sheet.item.act(name);
        } else if (HubState.zone === "nav") {
            root.navCommand(name);
        } else if (!page.item?.act(name)) {
            // The page had nowhere to go in that direction.
            if (name === "up")
                HubState.zone = "nav";
            else if (name === "back")
                HubState.openSheet("power");
            else if (name === "next" || name === "previous")
                HubState.go(root.atHome ? "library" : "home", root.atHome ? "grid" : "rows");
        }
    }

    function navCommand(name: string): void {
        if (name === "left")
            HubState.nav = Math.max(0, HubState.nav - 1);
        else if (name === "right")
            HubState.nav = Math.min(4, HubState.nav + 1);
        else if (name === "accept")
            root.navAct(HubState.nav);
        else if (name === "down" || name === "back")
            HubState.zone = !root.atHome ? "filters" : GamesConfig.options.layout === "lists" ? "rows" : "hero";
    }

    function navAct(index: int): void {
        switch (index) {
        case 0:
            HubState.go("home", "rows");
            break;
        case 1:
            HubState.go("library", "grid");
            break;
        case 2:
            HubState.go("library", "grid");
            HubState.say(HubText.tr("Type the name of the game"));
            break;
        case 3:
            HubState.openSheet("settings");
            break;
        case 4:
            HubState.openSheet("power");
            break;
        }
    }

    function type(text: string): void {
        if (status.item || sheet.item)
            return;
        if (root.atHome)
            HubState.go("library", "grid");
        HubState.query += text;
        HubState.zone = "grid";
    }

    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier;
        const names = {
            [Qt.Key_Up]: "up",
            [Qt.Key_Down]: "down",
            [Qt.Key_Left]: ctrl ? "previous" : "left",
            [Qt.Key_Right]: ctrl ? "next" : "right",
            [Qt.Key_Return]: "accept",
            [Qt.Key_Enter]: "accept",
            [Qt.Key_Escape]: "back",
            [Qt.Key_Menu]: "menu",
            [Qt.Key_F10]: "menu",
            [Qt.Key_PageUp]: "previous",
            [Qt.Key_PageDown]: "next"
        };
        event.accepted = true;
        if (names[event.key])
            root.command(names[event.key]);
        else if (ctrl && event.key === Qt.Key_Z)
            root.command("undo");
        else if (event.key === Qt.Key_Backspace)
            HubState.query = HubState.query.slice(0, -1);
        // A space by itself is not a search.
        else if (!ctrl && event.text >= " " && event.text !== "\u007f" && (event.text !== " " || HubState.query !== ""))
            root.type(event.text);
        else
            event.accepted = false;
    }

    Rectangle {
        anchors.fill: parent
        color: HubTheme.m3background
    }

    HubBackdrop {
        anchors.fill: parent
        game: status.item ? status.item.game : page.item?.game ?? null
        dim: status.item ? 0 : root.atHome ? Math.min(0.85, (page.item?.scrolled ?? 0) * 1.2) : 0.85
    }

    Loader {
        id: page
        anchors.fill: parent
        active: HubState.view === "hub" && GameLibrary.games.length > 0
        sourceComponent: root.atHome ? home : library

        Component {
            id: home
            HubHome {
                pageTop: root.pageTop
            }
        }
        Component {
            id: library
            HubLibrary {
                pageTop: root.pageTop
            }
        }
    }

    // No games: still being read for the first time, or none was found.
    Column {
        visible: HubState.view === "hub" && GameLibrary.games.length === 0
        anchors.centerIn: parent
        spacing: Math.round(20 * HubTheme.u)

        HubLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            text: HubText.tr(GameLibrary.scanning ? "Looking for your games" : "No games were found")
            font.pixelSize: Math.round(40 * HubTheme.u)
            font.weight: Font.Bold
        }
        HubLabel {
            visible: !GameLibrary.scanning
            anchors.horizontalCenter: parent.horizontalCenter
            text: HubText.tr("Steam, Heroic, Lutris, other launchers and folders of ROMs are read by themselves.")
            color: HubTheme.m3onSurfaceVariant
        }
        HubButton {
            visible: !GameLibrary.scanning
            anchors.horizontalCenter: parent.horizontalCenter
            icon: "refresh"
            text: HubText.tr("Look for games again")
            onPressed: GameLibrary.scan()
        }
    }

    HubNav {
        visible: HubState.view === "hub"
        x: Math.round(56 * HubTheme.u)
        y: root.navTop
        focused: HubState.zone === "nav" && HubState.sheet === "" ? HubState.nav : -1
        onAct: index => root.navAct(index)
    }

    Loader {
        id: status
        anchors.fill: parent
        active: HubState.view !== "hub"
        sourceComponent: HubStatus {}
    }

    Rectangle {
        anchors.fill: parent
        color: HubTheme.m3background
        opacity: sheet.item ? 0.5 : 0
        visible: opacity > 0
        Behavior on opacity {
            NumberAnimation {
                duration: HubTheme.fast
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: sheet.item !== null
            onClicked: HubState.sheet = ""
            onWheel: event => event.accepted = true
        }
    }

    Loader {
        id: sheet
        readonly property real margin: Math.round(20 * HubTheme.u)
        active: HubState.sheet !== "" && HubState.view === "hub"
        width: Math.round(600 * HubTheme.u)
        height: root.height - root.reserved - 2 * margin
        x: root.width - width - margin
        y: root.reserved + margin
        sourceComponent: HubState.sheet === "game" ? gameSheet : HubState.sheet === "settings" ? settingsSheet : powerSheet
        onLoaded: slide.restart()

        NumberAnimation {
            id: slide
            target: sheet
            property: "opacity"
            from: 0
            to: 1
            duration: HubTheme.fast
        }
        Component {
            id: gameSheet
            GameSheet {}
        }
        Component {
            id: settingsSheet
            SettingsSheet {}
        }
        Component {
            id: powerSheet
            PowerSheet {}
        }
    }

    Rectangle {
        visible: HubState.notice !== null
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: Math.round(32 * HubTheme.u)
        }
        width: notice.width + Math.round(48 * HubTheme.u)
        height: Math.round(60 * HubTheme.u)
        radius: Math.round(20 * HubTheme.u)
        color: HubTheme.m3surfaceContainerHighest

        Row {
            id: notice
            anchors.centerIn: parent
            spacing: Math.round(20 * HubTheme.u)

            HubLabel {
                anchors.verticalCenter: parent.verticalCenter
                text: HubState.notice?.text ?? ""
            }
            HubButton {
                visible: (HubState.notice?.undo ?? null) !== null
                size: 44
                text: HubText.tr("Undo (Ctrl+Z)")
                selected: true
                onPressed: HubState.undo()
            }
        }
    }
}
