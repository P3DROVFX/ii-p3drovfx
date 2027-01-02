import QtQuick
import qs.services

HubSheet {
    id: root

    readonly property var options: GamesConfig.options
    readonly property var layouts: ["banner", "lists", "hero"]
    readonly property var everyList: GamesConfig.everyList

    title: HubText.tr("Settings")
    subtitle: HubText.fill("%1 games", GameLibrary.games.length)

    function nextLayout(way: int): void {
        root.options.layout = root.layouts[(root.layouts.indexOf(root.options.layout) + way + 3) % 3];
    }

    function louder(way: int): void {
        root.options.soundVolume = Math.round(Math.max(0.05, Math.min(1, root.options.soundVolume + way * 0.05)) * 100) / 100;
        HubSound.play("accept");
    }

    function toggleList(name: string): void {
        const now = Array.from(root.options.lists);
        if (!now.includes(name)) {
            // Back to its usual place among the others.
            const order = root.everyList;
            const at = now.findIndex(n => order.indexOf(n) > order.indexOf(name));
            now.splice(at < 0 ? now.length : at, 0, name);
            root.options.lists = now;
        } else if (now.length > 1) {
            root.options.lists = now.filter(n => n !== name);
        }
    }

    rows: [
        {
            icon: "view_quilt",
            text: HubText.tr("Home"),
            value: HubText.tr({ banner: "Banner and lists", lists: "Lists first", hero: "Large banner" }[root.options.layout] ?? ""),
            act: () => root.nextLayout(1),
            step: way => root.nextLayout(way)
        },
        { icon: "toolbar", text: HubText.tr("Show the bar"), on: root.options.showBar, act: () => root.options.showBar = !root.options.showBar },
        { icon: "music_note", text: HubText.tr("Sounds"), on: root.options.sounds, act: () => root.options.sounds = !root.options.sounds },
        {
            icon: "graphic_eq",
            text: HubText.tr("Volume of the sounds"),
            value: `${Math.round(root.options.soundVolume * 100)}%`,
            act: () => root.louder(1),
            step: way => root.louder(way)
        },
        { icon: "pause_circle", text: HubText.tr("Pause the game with its menu open"), on: root.options.pauseInMenu, act: () => root.options.pauseInMenu = !root.options.pauseInMenu },
        { icon: "stadia_controller", text: HubText.tr("Use controllers"), on: root.options.controller, act: () => root.options.controller = !root.options.controller }
    ].concat(root.everyList.map(name => ({
                icon: "view_list",
                text: HubText.fill("List: %1", HubText.listName(name)),
                on: root.options.lists.includes(name),
                act: () => root.toggleList(name)
            })), [
        { icon: "speed", text: "GameMode", on: root.options.gamemode, act: () => root.options.gamemode = !root.options.gamemode },
        { icon: "monitoring", text: "MangoHud", on: root.options.mangohud, act: () => root.options.mangohud = !root.options.mangohud },
        { icon: "image", text: HubText.tr("Download missing covers"), on: root.options.downloadArt, act: () => root.options.downloadArt = !root.options.downloadArt },
        { icon: "movie", text: HubText.tr("Videos of Steam's games in the home"), on: root.options.videos, act: () => root.options.videos = !root.options.videos },
        { icon: "refresh", text: HubText.tr("Look for games again"), value: GameLibrary.scanning ? HubText.tr("Looking…") : "", act: () => GameLibrary.scan() }
    ])
}
