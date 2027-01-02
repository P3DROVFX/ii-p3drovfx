pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The gaming mode's words. The shell's Translation holds all the words of all its settings.
 * English is in the code, and each other language is a file in ui/translations.
 */
Singleton {
    id: root

    property var words: ({})
    readonly property string language: GamesConfig.options.language || Qt.locale().name

    readonly property var sources: ({
            steam: "Steam",
            heroic: "Heroic",
            lutris: "Lutris",
            bottles: "Bottles",
            itch: "itch",
            minecraft: "Minecraft",
            omikuji: "Omikuji"
        })

    function tr(text: string): string {
        return root.words[text] ?? text;
    }

    /// %1 is replaced by `value`.
    function fill(text: string, value: var): string {
        return root.tr(text).split("%1").join(value);
    }

    function source(game: var): string {
        if (!game)
            return "";
        if (game.source === "emu")
            return game.platform;
        if (game.source === "launcher")
            return root.tr(game.platform || "Launcher");
        return root.sources[game.source] ?? root.tr(game.source === "custom" ? "Added by you" : "On this computer");
    }

    /// What pressing a game does, and it is always something: one that cannot be opened says why.
    function action(game: var): var {
        switch (game?.state) {
        case "installed":
        case "updating":
            return { icon: "play_arrow", text: root.tr("Play") };
        case "available":
            return { icon: "download", text: root.tr("Install") };
        case "launcher":
            return { icon: "open_in_new", text: root.tr("Open") };
        case "downloading":
            return { icon: "downloading", text: root.tr("Downloading") };
        default:
            return { icon: "info", text: root.tr("See why") };
        }
    }

    /// The button that closes the game. `whole` says what is lost too, where there is room for it.
    function closing(whole: bool): string {
        switch (HubState.closing) {
        case "armed":
            return root.tr(whole ? "Press again: what was not saved is lost" : "Press again");
        case "asked":
            return root.tr("Closing…");
        case "stuck":
            return root.tr("It did not close. Force it");
        default:
            return root.tr("Close the game");
        }
    }

    function listName(name: string): string {
        switch (name) {
        case "continue":
            return root.tr("Continue");
        case "favorites":
            return root.tr("Favorites");
        case "new":
            return root.tr("New");
        case "launchers":
            return root.tr("Launchers");
        case "stores":
            return root.tr("Other games");
        case "emulators":
            return root.tr("Emulators");
        case "available":
            return root.tr("Not installed");
        case "all":
            return root.tr("All");
        case "hidden":
            return root.tr("Hidden");
        default:
            return root.sources[name] ?? name;
        }
    }

    function duration(minutes: real): string {
        if (minutes < 1)
            return root.tr("less than a minute");
        if (minutes < 60)
            return `${Math.floor(minutes)} min`;
        const hours = Math.floor(minutes / 60), rest = Math.floor(minutes % 60);
        return hours >= 10 || rest === 0 ? `${hours} h` : `${hours} h ${rest} min`;
    }

    function ago(ms: real): string {
        const day = time => new Date(time).setHours(0, 0, 0, 0);
        const days = Math.round((day(Date.now()) - day(ms)) / 86400000);
        if (days <= 0)
            return root.tr("today");
        if (days === 1)
            return root.tr("yesterday");
        if (days < 30)
            return root.fill("%1 days ago", days);
        return new Date(ms).toLocaleDateString(Qt.locale(root.language), Locale.ShortFormat);
    }

    function size(bytes: real): string {
        if (bytes < 1048576)
            return "";
        const big = bytes >= 1073741824, value = bytes / (big ? 1073741824 : 1048576);
        return `${Number(value).toLocaleString(Qt.locale(root.language), "f", big && value < 10 ? 1 : 0)} ${big ? "GB" : "MB"}`;
    }

    /// What is under the title: the time played and when, or why it cannot be opened.
    function line(game: var): string {
        const parts = [];
        if (game.state === "launcher")
            return game.count > 0 ? root.fill(game.count === 1 ? "%1 game here" : "%1 games here", game.count) : root.tr("No games of it here");
        if (game.state === "available")
            parts.push(root.tr("Not installed"));
        else if (game.state === "offline")
            parts.push(root.tr("On a drive that is not connected"));
        else if (game.state === "missing")
            parts.push(root.tr("Its files are not there any more"));
        else if (game.state === "downloading")
            parts.push(game.progress?.total > 0 ? root.fill("Downloading, %1%", Math.round(100 * game.progress.done / game.progress.total)) : root.tr("Downloading"));
        else if (game.state === "updating")
            parts.push(root.tr("Updating"));
        if (game.last > 0)
            parts.push(root.fill("Played %1", root.ago(game.last)));
        if (game.playtime > 0)
            parts.push(root.fill("%1 in total", root.duration(game.playtime)));
        if (parts.length === 0)
            parts.push(root.tr("Not played yet"));
        return parts.join("  ·  ");
    }

    FileView {
        id: file
        path: root.language.startsWith("en") ? "" : Quickshell.shellPath(`ui/translations/${root.language}.json`)
        printErrors: false
        onLoaded: {
            try {
                root.words = JSON.parse(file.text());
            } catch (e) {
                console.warn("[HubText]", e);
            }
        }
    }
}
