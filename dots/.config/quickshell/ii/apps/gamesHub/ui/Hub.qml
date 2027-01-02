pragma ComponentBehavior: Bound

import QtQuick
import qs.services

/**
 * The hub: what is on the screen now, and who gets each command.
 *
 * There is no Qt focus inside: keys and buttons become the commands below, and each page knows
 * which of its things they are for. Everything that can be clicked has to be reached by them.
 */
FocusScope {
    id: root

    /// What the bar takes at the top.
    property real reserved: 0
    readonly property real navTop: root.reserved + Math.round(24 * HubTheme.u)
    readonly property real pageTop: root.navTop + Math.round(76 * HubTheme.u)
    readonly property bool atHome: HubState.page === "home"

    focus: true

    /// Where the focus is, for the hints.
    readonly property string place: {
        if (HubState.zone === "bar")
            return HubState.bar === HubState.barCount - 1 ? "volume" : "bar";
        if (HubState.view !== "hub")
            return "status";
        if (HubState.sheet !== "" || !page.item)
            return "";
        if (HubState.searching)
            return HubState.device === "pad" ? "letters" : "typing";
        return HubState.zone === "nav" || HubState.zone === "filters" ? HubState.zone : root.atHome ? "home" : "grid";
    }

    /// Everything that can be asked, by a key or by a controller (scripts/games/gamepad.py):
    /// up, down, left, right, accept, back, menu, favorite, search, undo, previous, next,
    /// tabPrevious, tabNext. "home" is in shell.qml, since it also has to work from a game.
    function command(name: string): void {
        if (name === "undo") {
            HubState.undo();
        } else if (HubState.zone === "bar") {
            root.barCommand(name);
        } else if (status.item) {
            if (!status.item.act(name))
                root.toBar();
        } else if (sheet.item) {
            sheet.item.act(name);
        } else if (name === "tabNext" || name === "tabPrevious") {
            HubState.go(root.atHome ? "library" : "home", root.atHome ? "grid" : "rows");
        } else if (name === "search" && !HubState.searching) {
            HubState.search();
        } else if (HubState.zone === "nav") {
            root.navCommand(name);
        } else if (!page.item) {
            if (name === "up")
                HubState.zone = "nav";
            else if (name === "accept")
                GameLibrary.scan();
            else if (name === "back")
                HubState.openSheet("power");
        } else if (!page.item.act(name)) {
            // The page had nowhere to go in that direction.
            if (name === "up")
                HubState.zone = "nav";
            else if (name === "back")
                HubState.openSheet("power");
        }
    }

    function toBar(): void {
        if (HubState.barCount > 0) {
            HubState.bar = Math.min(HubState.bar, HubState.barCount - 1);
            HubState.zone = "bar";
        }
    }

    function barCommand(name: string): void {
        switch (name) {
        case "left":
            HubState.bar = Math.max(0, HubState.bar - 1);
            break;
        case "right":
            HubState.bar = Math.min(HubState.barCount - 1, HubState.bar + 1);
            break;
        case "accept":
            HubState.barPressed();
            break;
        case "previous":
        case "next":
            if (HubState.bar === HubState.barCount - 1)
                HubAudio.change(name === "next" ? 0.05 : -0.05);
            break;
        case "down":
        case "back":
            HubState.zone = "nav";
            break;
        }
    }

    function navCommand(name: string): void {
        if (name === "left")
            HubState.nav = Math.max(0, HubState.nav - 1);
        else if (name === "right")
            HubState.nav = Math.min(4, HubState.nav + 1);
        else if (name === "accept")
            root.navAct(HubState.nav);
        else if (name === "up")
            root.toBar();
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
            HubState.search();
            break;
        case 3:
            HubState.openSheet("settings");
            break;
        case 4:
            HubState.openSheet("power");
            break;
        }
    }

    readonly property var keys: ({
            [Qt.Key_Up]: "up",
            [Qt.Key_Down]: "down",
            [Qt.Key_Left]: "left",
            [Qt.Key_Right]: "right",
            [Qt.Key_Return]: "accept",
            [Qt.Key_Enter]: "accept",
            [Qt.Key_Escape]: "back",
            [Qt.Key_Menu]: "menu",
            [Qt.Key_F10]: "menu",
            [Qt.Key_PageUp]: "previous",
            [Qt.Key_PageDown]: "next",
            [Qt.Key_Tab]: "tabNext",
            [Qt.Key_Backtab]: "tabPrevious"
        })
    /// The ones that are letters while something is typed.
    readonly property var letters: ({
            [Qt.Key_W]: "up",
            [Qt.Key_S]: "down",
            [Qt.Key_A]: "left",
            [Qt.Key_D]: "right",
            [Qt.Key_Space]: "accept",
            [Qt.Key_Backspace]: "back",
            [Qt.Key_Q]: "tabPrevious",
            [Qt.Key_E]: "tabNext",
            [Qt.Key_F]: "favorite",
            [Qt.Key_M]: "menu",
            [Qt.Key_Slash]: "search"
        })

    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier;
        const typing = HubState.searching && HubState.view === "hub" && HubState.sheet === "" && HubState.zone !== "bar";
        let name = "";
        if (ctrl)
            name = ({ [Qt.Key_F]: "search", [Qt.Key_Z]: "undo", [Qt.Key_Left]: "tabPrevious", [Qt.Key_Right]: "tabNext" })[event.key] ?? "";
        else
            name = root.keys[event.key] ?? (typing ? "" : root.letters[event.key] ?? "");
        HubState.device = "keys";
        event.accepted = true;
        if (name !== "") {
            // Holding Enter is not pressing it again: it would turn the computer off.
            if (!event.isAutoRepeat || ["up", "down", "left", "right"].includes(name))
                root.command(name);
        } else if (typing && event.key === Qt.Key_Backspace) {
            HubState.query = HubState.query.slice(0, -1);
        } else if (typing && !ctrl && event.text >= " " && event.text !== "\u007f") {
            // A space by itself is not a search.
            if (event.text !== " " || HubState.query !== "")
                HubState.query += event.text;
        } else {
            event.accepted = false;
        }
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
            focused: !["nav", "bar"].includes(HubState.zone)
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

    HubHints {
        anchors {
            right: parent.right
            rightMargin: Math.round(56 * HubTheme.u)
        }
        y: root.navTop + Math.round(6 * HubTheme.u)
        place: root.place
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
                text: HubText.tr("Undo")
                selected: true
                onPressed: HubState.undo()
            }
            HubKey {
                visible: (HubState.notice?.undo ?? null) !== null
                anchors.verticalCenter: parent.verticalCenter
                name: "undo"
            }
        }
    }

    // While the keyboard or a controller is used the pointer is not there, nor what it would
    // light up. Clicks go through, and moving it brings it back.
    MouseArea {
        property point last: Qt.point(-1, -1)
        anchors.fill: parent
        visible: HubState.device !== "mouse"
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
        cursorShape: Qt.BlankCursor
        onVisibleChanged: last = Qt.point(-1, -1)
        onPositionChanged: event => {
            // Things that move under a pointer that is still say so here too.
            if (last.x >= 0 && Math.abs(event.x - last.x) + Math.abs(event.y - last.y) > 4)
                HubState.device = "mouse";
            else if (last.x < 0)
                last = Qt.point(event.x, event.y);
        }
    }
}
