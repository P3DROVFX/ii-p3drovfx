pragma Singleton

import QtQuick
import Quickshell

/**
 * The programs of this machine, for the page that opens them.
 */
Singleton {
    id: root

    readonly property var all: DesktopEntries.applications.values.slice().sort((a, b) => a.name.localeCompare(b.name))

    function search(text: string): var {
        const words = GameLibrary.plain(text).split(" ").filter(w => w);
        const scored = [];
        for (const app of root.all) {
            const name = GameLibrary.plain(app.name);
            const more = GameLibrary.plain(`${app.genericName} ${app.comment} ${app.keywords.join(" ")} ${app.id}`);
            if (words.every(w => name.includes(w) || more.includes(w)))
                scored.push({ app: app, score: name.startsWith(words[0]) ? 0 : words.every(w => name.includes(w)) ? 1 : 2 });
        }
        return scored.sort((a, b) => a.score - b.score).map(s => s.app);
    }

    function open(app: var): void {
        HubSound.play("launch");
        HubState.say(HubText.fill("Opening %1", app.name));
        if (!app.runInTerminal) {
            app.execute();
            return;
        }
        // The words of the command go as arguments, and never through the shell's own syntax.
        Quickshell.execDetached(["sh", "-c", 'for t in "$0" "$TERMINAL" kitty foot ghostty alacritty konsole xterm; do command -v "$t" >/dev/null 2>&1 && exec "$t" -e "$@"; done', GamesConfig.options.terminal].concat(Array.from(app.command)));
    }
}
