pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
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
    property var behind: null

    /// Where the focus is, for the hints.
    readonly property string place: {
        if (HubState.zone === "bar")
            return HubState.barPlace === "workspace" ? "bar" : HubState.barPlace;
        if (HubState.view !== "hub")
            return "status";
        if (HubState.sheet !== "")
            return "";
        if (HubState.details !== "")
            return "details";
        if (!page.item)
            return "";
        if (HubState.page === "programs" && !HubState.searching && HubState.zone !== "nav")
            return "programs";
        if (HubState.searching)
            return HubState.device === "pad" ? "letters" : "typing";
        return HubState.zone === "nav" || HubState.zone === "filters" ? HubState.zone : root.atHome ? "home" : "grid";
    }

    /// Everything that can be asked, by a key or by a controller (scripts/games/gamepad.py):
    /// up, down, left, right, accept, back, menu, details, favorite, search, undo, previous, next,
    /// tabPrevious, tabNext. "home" is in shell.qml, since it also has to work from a game.
    /// The keys are in services/HubKeys.qml.
    function command(name: string): void {
        if (name === "undo") {
            HubState.undo();
        } else if (HubState.zone === "bar") {
            root.barCommand(name);
        } else if (status.item) {
            if (!status.item.act(name))
                root.toBar();
        } else if (HubState.sheet !== "" && sheet.item) {
            sheet.item.act(name);
        } else if (details.item) {
            details.item.act(name);
        } else if (name === "tabNext" || name === "tabPrevious") {
            HubState.turnPage(name === "tabNext" ? 1 : -1);
        } else if (name === "search" && !HubState.searching) {
            HubState.search();
        } else if (HubState.searching && page.item) {
            if (!root.searchCommand(name))
                HubState.zone = "nav";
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

    /// While something is typed. With a controller the letters are on the screen.
    function searchCommand(name: string): bool {
        if (HubState.device === "pad" && keyboard.item) {
            if (name === "back" || name === "menu")
                HubState.searching = false;
            else
                keyboard.item.act(name);
            return true;
        }
        if (name === "back")
            HubState.query = "";
        if (["back", "accept", "down", "up"].includes(name))
            HubState.searching = false;
        return name !== "up";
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
        case "menu":
            HubState.barPressed(name);
            break;
        case "previous":
        case "next":
            if (HubState.barPlace === "volume")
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
            HubState.nav = Math.min(HubState.entries.length - 1, HubState.nav + 1);
        else if (name === "accept")
            root.navAct(HubState.nav);
        else if (name === "up")
            root.toBar();
        else if (name === "down" || name === "back")
            HubState.zone = HubState.page === "programs" ? "grid" : !root.atHome ? "filters" : GamesConfig.options.layout === "lists" ? "rows" : "hero";
    }

    function navAct(index: int): void {
        const name = HubState.entries[index];
        if (HubState.pages.includes(name))
            HubState.go(name, name === "home" ? "rows" : "grid");
        else if (name === "search")
            HubState.search();
        else
            HubState.openSheet(name);
    }

    Keys.onPressed: event => {
        const typing = HubState.searching && HubState.view === "hub" && HubState.sheet === "" && HubState.zone !== "bar";
        const name = HubKeys.nameOf(event, typing);
        HubState.device = "keys";
        event.accepted = true;
        if (name !== "")
            root.command(name);
        else if (typing && event.key === Qt.Key_Backspace)
            HubState.query = HubState.query.slice(0, -1);
        // A space by itself is not a search.
        else if (typing && !(event.modifiers & Qt.ControlModifier) && event.text >= " " && event.text !== "\u007f" && (event.text !== " " || HubState.query !== ""))
            HubState.query += event.text;
        else
            event.accepted = false;
    }

    Rectangle {
        anchors.fill: parent
        color: HubTheme.m3background
    }

    HubBackdrop {
        anchors.fill: parent
        // The programs have no art: what was behind stays.
        game: status.item ? status.item.game : details.item ? details.item.game : HubState.page === "programs" ? root.behind : page.item?.game ?? null
        onGameChanged: root.behind = game
        dim: status.item ? 0 : details.item ? 0.55 : root.atHome ? 0 : 0.45
    }

    Binding {
        target: HubVideo
        property: "game"
        value: root.atHome && page.item ? page.item.game : null
    }

    Loader {
        id: page
        anchors.fill: parent
        active: HubState.view === "hub" && HubState.details === "" && (GameLibrary.games.length > 0 || HubState.page === "programs")
        sourceComponent: root.atHome ? home : HubState.page === "library" ? library : programs
        // The new page comes from the side it is on in the navigation. The old one is gone by
        // then: two at a time would be the covers of both in memory.
        property int shown: HubState.pages.indexOf(HubState.page)
        onLoaded: {
            const now = HubState.pages.indexOf(HubState.page);
            turn.from = Math.round((now === shown ? 0 : now > shown ? 90 : -90) * HubTheme.u);
            shown = now;
            arrive.restart();
        }
        transform: Translate {
            id: place
        }
        ParallelAnimation {
            id: arrive
            HubMove {
                id: turn
                target: place
                property: "x"
                to: 0
                motion: Appearance.animation.elementMoveEnter
            }
            HubMove {
                target: page
                property: "opacity"
                from: 0
                to: 1
                motion: Appearance.animation.elementMoveEnter
            }
        }

        Component {
            id: home
            HubHome {
                pageTop: root.pageTop
            }
        }
        Component {
            id: programs
            HubProgramsPage {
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
        visible: HubState.view === "hub" && HubState.details === "" && GameLibrary.games.length === 0 && HubState.page !== "programs"
        anchors.centerIn: parent
        spacing: Math.round(20 * HubTheme.u)

        HubLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            text: HubText.tr(GameLibrary.scanning ? "Looking for your games" : "No games were found")
            font.pixelSize: Math.round(40 * HubTheme.u)
            weight: Font.Bold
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
            face: "refresh"
            label: HubText.tr("Look for games again")
            onActivated: GameLibrary.scan()
        }
    }

    Loader {
        id: keyboard
        active: HubState.searching && HubState.device === "pad" && HubState.view === "hub"
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: Math.round(40 * HubTheme.u)
        }
        sourceComponent: HubKeyboard {}
        onLoaded: lift.restart()
        transform: Translate {
            id: under
        }
        HubMove {
            id: lift
            target: under
            property: "y"
            from: keyboard.height + keyboard.anchors.bottomMargin
            to: 0
            motion: Appearance.animation.elementMoveEnter
        }
    }

    Loader {
        id: details
        anchors.fill: parent
        active: HubState.view === "hub" && HubState.details !== ""
        sourceComponent: HubDetails {
            pageTop: root.pageTop
        }
        onLoaded: appear.restart()
        onActiveChanged: if (!details.active)
            Qt.callLater(gc)
        transform: Translate {
            id: below
        }
        ParallelAnimation {
            id: appear
            HubMove {
                target: below
                property: "y"
                from: Math.round(60 * HubTheme.u)
                to: 0
                motion: Appearance.animation.elementMoveEnter
            }
            HubMove {
                target: details
                property: "opacity"
                from: 0
                to: 1
                motion: Appearance.animation.elementMoveEnter
            }
        }
    }

    HubNav {
        visible: HubState.view === "hub" && HubState.details === ""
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
        onLoaded: rise.restart()
        transform: Translate {
            id: floor
        }
        ParallelAnimation {
            id: rise
            HubMove {
                target: floor
                property: "y"
                from: Math.round(60 * HubTheme.u)
                to: 0
                motion: Appearance.animation.elementMoveEnter
            }
            HubMove {
                target: status
                property: "opacity"
                from: 0
                to: 1
                motion: Appearance.animation.elementMoveEnter
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: HubTheme.m3background
        opacity: sheet.open ? 0.5 : 0
        visible: opacity > 0
        Behavior on opacity {
            HubMove {}
        }
        MouseArea {
            anchors.fill: parent
            enabled: sheet.open
            onClicked: HubState.sheet = ""
            onWheel: event => event.accepted = true
        }
    }

    Loader {
        id: sheet
        readonly property real margin: Math.round(20 * HubTheme.u)
        readonly property bool open: HubState.sheet !== "" && HubState.view === "hub"
        /// The one that is drawn: it stays until it is out of the screen.
        property string shown: ""
        /// From 1, out of the screen, to 0.
        property real away: 1
        active: sheet.shown !== ""
        enabled: sheet.open
        width: Math.round(600 * HubTheme.u)
        height: root.height - root.reserved - 2 * margin
        x: root.width - (width + margin) * (1 - sheet.away)
        y: root.reserved + margin
        sourceComponent: sheet.shown === "game" ? gameSheet : sheet.shown === "program" ? programSheet : sheet.shown === "settings" ? settingsSheet : powerSheet

        function move(): void {
            if (HubState.sheet !== "")
                sheet.shown = HubState.sheet;
            slide.stop();
            slide.to = sheet.open ? 0 : 1;
            slide.motion = sheet.open ? Appearance.animation.elementMoveEnter : Appearance.animation.elementMoveExit;
            slide.start();
        }
        onOpenChanged: sheet.move()
        Connections {
            target: HubState
            function onSheetChanged(): void {
                if (sheet.open)
                    sheet.shown = HubState.sheet;
            }
        }
        Component.onCompleted: if (sheet.open)
            sheet.move()

        HubMove {
            id: slide
            target: sheet
            property: "away"
            onFinished: if (!sheet.open)
                sheet.shown = ""
        }
        Component {
            id: gameSheet
            GameSheet {}
        }
        Component {
            id: programSheet
            ProgramSheet {}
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
        id: plate
        readonly property bool open: HubState.notice !== null
        /// What it says, also while it leaves.
        property var said: null
        property real shown: plate.open ? 1 : 0
        readonly property bool canUndo: (plate.said?.undo ?? null) !== null

        Connections {
            target: HubState
            function onNoticeChanged(): void {
                if (HubState.notice)
                    plate.said = HubState.notice;
            }
        }
        Behavior on shown {
            HubMove {
                motion: plate.open ? Appearance.animation.elementMoveSmall : Appearance.animation.elementMoveExit
            }
        }
        Behavior on width {
            enabled: plate.shown === 1
            HubMove {}
        }
        visible: plate.shown > 0
        opacity: Math.min(1, plate.shown)
        enabled: plate.open
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: Math.round((92 * plate.shown - 60) * HubTheme.u)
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
                text: plate.said?.text ?? ""
            }
            HubButton {
                visible: plate.canUndo
                size: 44
                label: HubText.tr("Undo")
                selected: true
                onActivated: HubState.undo()
            }
            HubKey {
                visible: plate.canUndo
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
