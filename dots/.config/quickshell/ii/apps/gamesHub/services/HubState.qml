pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland

/**
 * Where the person is in the hub. The interface is destroyed while a game or a window covers
 * it, and this is what it is built again from.
 */
Singleton {
    id: root

    readonly property var pages: ["home", "library", "programs"]
    /// What is at the top, in order.
    readonly property var entries: root.pages.concat(["search", "settings", "power"])
    /// One of `pages`.
    property string page: "home"
    /// What has the focus: "bar" or "nav" anywhere, "hero" or "rows" at home, "filters" or "grid" in the others.
    property string zone: "rows"
    property int nav: 0
    /// The bar is another window: it says how many things it has, and hears when one is pressed.
    property int bar: 0
    property int barCount: 0
    /// What is focused there: "workspace", "tray" or "volume".
    property string barPlace: "workspace"
    property int action: 0
    property int row: 0
    /// Its list, for when one appears or goes above it.
    property string rowName: ""
    /// The last game focused in each list, by the list's name.
    property var places: ({})

    property string filter: "all"
    property string query: ""
    /// Letters are written in the search, instead of moving.
    property bool searching: false
    /// What was last used: "mouse", "keys" or "pad". The hints and the keyboard on the screen go by it.
    property string device: "mouse"
    /// The workspace the hub was called from, to go back to the game in it.
    property int cameFrom: 0

    /// "", "game", "program", "settings" or "power".
    property string sheet: ""
    property string sheetGame: ""
    /// The game that did not open, and is opened once its program is chosen.
    property string retry: ""

    /// The game whose page is open, or "".
    property string details: ""

    /// { id, code, error, log } of a game that did not open.
    property var failure: null
    /// The session that has just ended, until the person goes on to something else.
    property var summary: null
    /// The game goes on, and the person wants to see the hub.
    property bool browsing: false
    property var notice: null

    /// The menu over the game.
    property bool menu: false
    /// Closing a game takes two presses, and a third one when it does not go: "", "armed", "asked" or "stuck".
    property string closing: ""

    /// "accept" or "menu".
    signal barPressed(name: string)

    readonly property string view: {
        if (root.failure)
            return "failed";
        if (root.browsing)
            return "hub";
        if (GameSession.launching)
            return "launching";
        const open = GameSession.current;
        return !open ? "hub" : open.state === "running" ? "playing" : "launching";
    }
    /// The game the status screen is about.
    readonly property string subject: root.failure?.id ?? GameSession.current?.id ?? GameSession.launchingId

    function remember(list: string, id: string): void {
        if (root.places[list] === id)
            return;
        root.places = Object.assign({}, root.places, { [list]: id });
    }

    function go(page: string, zone: string): void {
        root.summary = null;
        root.searching = false;
        root.closeDetails();
        if (root.page !== page)
            root.query = "";
        root.page = page;
        root.nav = root.entries.indexOf(page);
        root.zone = zone;
    }

    function turnPage(way: int): void {
        const page = root.pages[(root.pages.indexOf(root.page) + way + root.pages.length) % root.pages.length];
        root.go(page, page === "home" ? "rows" : "grid");
    }

    function search(): void {
        root.sheet = "";
        // Among the programs it is a program that is looked for.
        if (root.page === "home")
            root.go("library", "grid");
        root.nav = root.entries.indexOf("search");
        root.zone = "grid";
        root.searching = true;
    }

    function toggleFavorite(game: var): void {
        if (!game || game.state === "launcher")
            return;
        HubSound.play("favorite");
        GameLibrary.setFavorite(game.id, !game.fav);
        root.say(HubText.fill(game.fav ? "%1 is not a favorite any more" : "%1 is a favorite now", game.title));
    }

    /// What the buttons of the chosen game do, in order.
    function actions(game: var): var {
        return game?.state === "launcher" ? ["play"] : ["play", "favorite", "details", "more"];
    }

    /// Opens a game, or whatever can be done about one that does not open.
    function play(game: var): void {
        root.summary = null;
        root.failure = null;
        root.sheet = "";
        if (game.state === "launcher") {
            HubSound.play("launch");
            root.say(HubText.fill("Opening %1", game.title));
            GameLibrary.openLauncher(game.id.replace("launcher:", ""));
            return;
        }
        // A second game over the first would be two games fighting for the same memory.
        const open = GameSession.current;
        if (open && open.id !== game.id) {
            root.failure = { id: open.id, code: "busy", error: "", log: "" };
            return;
        }
        root.browsing = false;
        if (open)
            return;
        if (HubText.downloading(game))
            root.seeDownload(game);
        else if (game.state === "available")
            GameSession.install(game.id);
        else
            GameSession.launch(game.id);
    }

    /// Only the launcher can pause it, put it first or take it away.
    function seeDownload(game: var): void {
        root.say(HubText.fill("Opening %1", HubText.source(game)));
        GameLibrary.openLauncher(game.source, "downloads");
    }

    function openDetails(id: string): void {
        if (GameLibrary.find(id)?.source === "launcher")
            return;
        root.summary = null;
        root.sheet = "";
        root.details = id;
        GameLibrary.open(id);
        HubAbout.open(id);
    }

    function closeDetails(): void {
        root.details = "";
        HubAbout.close();
    }

    function openMenu(): void {
        if (GameSession.current?.state !== "running")
            return;
        root.disarm();
        root.menu = true;
        if (GamesConfig.options.pauseInMenu)
            GameSession.pause();
    }

    /// In the game nothing says that it is paused, so it is not.
    function closeMenu(): void {
        if (GameSession.current?.paused || GameSession.pauseAsked)
            GameSession.resume();
        root.menu = false;
    }

    function closeGame(): void {
        if (root.closing === "stuck") {
            GameSession.stop(true);
        } else if (root.closing === "armed") {
            GameSession.stop();
            root.closing = "asked";
            patience.restart();
        } else if (root.closing === "") {
            root.closing = "armed";
        }
    }

    function disarm(): void {
        if (root.closing === "armed")
            root.closing = "";
    }

    function returnToGame(): void {
        if (GameSession.current?.paused)
            GameSession.resume();
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${root.cameFrom > 0 ? root.cameFrom : "'previous'"} })`);
    }

    function openSheet(name: string, id = ""): void {
        root.retry = "";
        root.sheetGame = id;
        root.sheet = name;
        if (id)
            GameLibrary.open(id);
    }

    function say(text: string, undo = null): void {
        root.notice = { text: text, undo: undo };
        forget.restart();
    }

    function undo(): void {
        const back = root.notice?.undo;
        root.notice = null;
        if (back)
            back();
    }

    Timer {
        id: patience
        interval: 5000
        onTriggered: if (root.closing === "asked")
            root.closing = "stuck"
    }

    Timer {
        id: forget
        interval: 8000
        onTriggered: root.notice = null
    }

    Connections {
        target: GamesConfig
        function onEmulatorChosen(): void {
            const game = GameLibrary.find(root.retry);
            root.retry = "";
            if (game)
                root.play(game);
        }
    }

    Connections {
        target: GameLibrary
        function onNotSaved(error: string): void {
            root.say(HubText.fill("It could not be saved: %1", error));
        }
    }

    Connections {
        target: GameSession
        function onCurrentChanged(): void {
            if (GameSession.current)
                return;
            root.menu = false;
            root.closing = "";
        }
        function onEnded(session: var): void {
            root.browsing = false;
            root.failure = null;
            root.closeDetails();
            root.summary = session;
            root.page = "home";
            root.zone = "hero";
            root.action = 0;
            root.row = 0;
            root.remember("continue", session.id);
        }
        function onFailed(id: string, code: string, error: string): void {
            root.failure = { id: id, code: code, error: error, log: GameSession.last?.id === id ? GameSession.last.log : "" };
            root.action = 0;
        }
        function onInstalling(id: string): void {
            HubDownloads.expect(id);
            root.say(HubText.fill("%1 opens its own window to install", HubText.source(GameLibrary.find(id))));
        }
    }
}
