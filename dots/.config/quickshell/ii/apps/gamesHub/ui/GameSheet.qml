import QtQuick
import qs.services

HubSheet {
    id: root

    readonly property var row: GameLibrary.find(HubState.sheetGame)
    /// Comes a moment later, from the script.
    readonly property var details: GameLibrary.current?.id === HubState.sheetGame ? GameLibrary.current : null
    /// The options of the others belong to their launchers.
    readonly property bool ownRun: ["emu", "custom", "desktop"].includes(root.row?.source ?? "")
    /// What was changed here, over what the script said before.
    property var changed: ({})

    title: root.row?.title ?? ""
    subtitle: root.row ? HubText.line(root.row) : ""

    function option(key: string): bool {
        const mine = root.changed[key] ?? root.details?.[key];
        return mine === undefined ? GamesConfig.options[key] : mine === "on" || mine === true;
    }

    function setOption(key: string, on: bool): void {
        root.changed = Object.assign({}, root.changed, { [key]: on });
        GameLibrary.change(root.row.id, key, on ? "true" : "false");
    }

    function nextEmulator(way: int): void {
        const all = root.details.emulators;
        const next = all[(all.findIndex(e => root.emulatorKey(e) === root.emulator) + way + all.length) % all.length];
        root.changed = Object.assign({}, root.changed, { emulator: root.emulatorKey(next) });
        GameLibrary.change(root.row.id, "emulator", root.emulatorKey(next));
    }

    function emulatorKey(choice: var): string {
        return choice.core ? `${choice.key}:${choice.core}` : choice.key;
    }

    readonly property string emulator: {
        const all = root.details?.emulators ?? [];
        const mine = root.changed.emulator ?? root.details?.emulator ?? GamesConfig.options.emulators[root.details?.system ?? ""];
        return mine ?? (all.length > 0 ? root.emulatorKey(all[0]) : "");
    }

    rows: {
        const game = root.row;
        if (!game)
            return [];
        const out = [
            { icon: HubText.action(game).icon, text: HubText.action(game).text, act: () => HubState.play(game) },
            { icon: "info", text: HubText.tr("Details"), act: () => HubState.openDetails(game.id) },
            { icon: "favorite", text: HubText.tr("Favorite"), on: game.fav ?? false, act: () => GameLibrary.setFavorite(game.id, !game.fav) },
            {
                icon: game.hidden ? "visibility" : "visibility_off",
                text: HubText.tr(game.hidden ? "Show in the lists again" : "Hide from the lists"),
                close: true,
                act: () => {
                    const hide = !game.hidden;
                    GameLibrary.setHidden(game.id, hide);
                    if (hide)
                        HubState.say(HubText.fill("%1 was hidden", game.title), () => GameLibrary.setHidden(game.id, false));
                }
            }
        ];
        if (HubState.details === game.id)
            out.splice(1, 1);
        // What is done with an update is done there: when it begins, stopping it, and which goes first.
        if (game.source === "steam" && (game.needsUpdate || HubDownloads.of(game.id)) && !HubText.downloading(game))
            out.splice(1, 0, { icon: "download", text: HubText.tr("See the update in Steam"), close: true, act: () => HubState.seeDownload(game) });
        const emulators = root.details?.emulators ?? [];
        if (emulators.length > 1) {
            const now = emulators.find(e => root.emulatorKey(e) === root.emulator);
            out.push({ icon: "memory", text: HubText.tr("Emulator"), value: now ? now.label : root.emulator, act: () => root.nextEmulator(1), step: way => root.nextEmulator(way) });
        }
        if (game.source === "emu")
            out.push({ icon: "folder_open", text: HubText.tr("Choose the program"), value: emulators.length > 1 ? "" : root.details?.runner ?? "", act: () => HubState.openSheet("program", game.id) });
        if (root.ownRun) {
            out.push({ icon: "speed", text: "GameMode", on: root.option("gamemode"), act: () => root.setOption("gamemode", !root.option("gamemode")) });
            out.push({ icon: "monitoring", text: "MangoHud", on: root.option("mangohud"), act: () => root.setOption("mangohud", !root.option("mangohud")) });
        }
        return out;
    }

    facts: {
        const d = root.details;
        if (!d)
            return [];
        return [
            [HubText.tr("From"), HubText.source(root.row)],
            [HubText.tr("Runs with"), d.runner],
            [HubText.tr("Size"), HubText.size(d.size)],
            [HubText.tr("Folder"), d.folder || d.file]
        ].filter(fact => fact[1]);
    }
}
