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
    /// `small` is for under a cover, when the whole does not fit there.
    function action(game: var): var {
        // One that is being updated can be asked to open, and does when the update ends.
        if (root.downloading(game))
            return { icon: "downloading", text: root.tr("See the download"), small: root.tr("Download") };
        switch (game?.state) {
        case "installed":
            // Steam does not open an old one: it updates it before, by itself.
            return game.needsUpdate ? { icon: "update", text: root.tr("Update and play"), small: root.tr("Update") } : { icon: "play_arrow", text: root.tr("Play") };
        case "updating":
            return { icon: "play_arrow", text: root.tr("Play") };
        case "available":
            return { icon: "download", text: root.tr("Install") };
        case "launcher":
            return { icon: "open_in_new", text: root.tr("Open") };
        default:
            return { icon: "info", text: root.tr("See why") };
        }
    }

    /// Not all of it is here, and it is on its way.
    function downloading(game: var): bool {
        return game?.state === "downloading" || game?.state === "available" && HubDownloads.of(game.id) !== null;
    }

    /// How a download goes, or "" when nothing is known of it now.
    function transfer(row: var): string {
        if (!row)
            return "";
        if (row.phase === "waiting")
            return root.tr("Download paused or in the queue");
        const part = row.total > 0 ? Math.floor(100 * row.done / row.total) : 0;
        const parts = [root.fill({ downloading: "Downloading, %1%", installing: "Installing, %1%", checking: "Checking the files, %1%" }[row.phase] ?? "Downloading, %1%", part)];
        if (row.speed > 0)
            parts.push(`${Number(row.speed / 1048576).toLocaleString(Qt.locale(root.language), "f", 1)} MB/s`);
        if (row.left > 0)
            parts.push(row.left < 60 ? root.tr("less than a minute left") : root.fill("%1 left", root.duration(row.left / 60)));
        return parts.join("  ·  ");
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
            return root.tr("To install");
        case "downloads":
            return root.tr("Downloads");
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

    /// Why there is no game to install.
    function why(code: string): string {
        switch (code) {
        case "noAccount":
            return root.tr("No account was found in the Steam of this computer. Sign in there, and its games come here");
        case "allHere":
            return root.tr("Every game of the Steam account is installed");
        default:
            return GameLibrary.fetchingArt ? root.tr("Asking Steam's shop for the names of your games") : root.tr("Steam's files could not be read. “games.py doctor” says what is in them");
        }
    }

    /// What is under the title: the time played and when, or why it cannot be opened.
    function line(game: var): string {
        const parts = [];
        if (game.why)
            return root.why(game.why);
        if (game.state === "launcher")
            return game.count > 0 ? root.fill(game.count === 1 ? "%1 game here" : "%1 games here", game.count) : root.tr("No games of it here");
        const transfer = root.transfer(HubDownloads.of(game.id));
        if (transfer !== "")
            return transfer;
        if (game.state === "available")
            parts.push(root.tr("Not installed"));
        else if (game.state === "offline")
            parts.push(root.tr("On a drive that is not connected"));
        else if (game.state === "missing")
            parts.push(root.tr("Its files are not there any more"));
        else if (game.state === "downloading")
            parts.push(root.tr("Not all of it is here yet"));
        else if (game.state === "updating")
            parts.push(root.tr("Updating"));
        else if (game.needsUpdate)
            parts.push(root.tr("There is an update"));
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
