pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.dynamicIsland.core

// These eight continuous surfaces need no individual timer or event watcher.
// A single snapshot publishes immutable records, so bindings observe a fresh
// array whenever a condition, payload or policy changes.
Item {
    id: root
    visible: false
    property var states: ({})
    signal activityChanged(string activityId, bool active)

    readonly property var snapshot: [
        {id: "windowSwitcher", condition: WindowSwitcher.shown && WindowSwitcher.presenter === "island", allowed: IslandPolicy.widgetEnabled("windowSwitcher")},
        {id: "askpass", condition: AskpassService.current !== null, allowed: IslandPolicy.widgetEnabled("askpass"), payload: AskpassService.current, extraRevision: AskpassService.revision},
        {id: "search", condition: GlobalStates.floatingNotchOwnsSearch, allowed: IslandPolicy.widgetEnabled("search")},
        {id: "wallpaper", condition: GlobalStates.islandOwnsWallpaper && GlobalStates.wallpaperSelectorOpen, allowed: IslandPolicy.widgetEnabled("wallpaper")},
        {id: "session", condition: GlobalStates.islandOwnsSession && GlobalStates.sessionOpen, allowed: IslandPolicy.widgetEnabled("session")},
        {id: "colorPicker", condition: GlobalStates.islandOwnsColorPicker && GlobalStates.colorPickerPopupOpen, allowed: IslandPolicy.widgetEnabled("colorPicker")},
        {id: "displayModes", condition: GlobalStates.islandOwnsDisplayModes && GlobalStates.displayModesPopupOpen, allowed: IslandPolicy.widgetEnabled("displayModes")},
        {id: "osd", condition: GlobalStates.osdVolumeOpen && !(Config.ready && (Config.options.osd.style === "minimalist" || Config.options.osd.style === "material")), allowed: IslandPolicy.widgetEnabled("osd"), payload: GlobalStates.osdCurrentIndicator}
    ]

    function refresh() {
        const previous = root.states;
        const next = {};
        const changed = [];
        for (const entry of root.snapshot) {
            const old = previous[entry.id];
            const condition = entry.condition === true;
            const active = condition && entry.allowed;
            const began = condition && (!old || !old._condition);
            let revision = old?.revision ?? 0;
            if (began)
                revision++;
            if (old && active && ((entry.id === "osd" && old.payload !== entry.payload)
                    || (entry.id === "askpass" && old._extraRevision !== entry.extraRevision)))
                revision++;
            next[entry.id] = {
                activityId: entry.id, active: active, payload: entry.payload ?? null,
                arrivedAt: began ? Date.now() : (old?.arrivedAt ?? 0), revision: revision,
                hovered: old?.hovered ?? false, _condition: condition,
                _extraRevision: entry.extraRevision
            };
            if (old && old.active !== active)
                changed.push({id: entry.id, active: active});
        }
        root.states = next;
        for (const change of changed)
            root.activityChanged(change.id, change.active);
    }

    onSnapshotChanged: root.refresh()
    Component.onCompleted: root.refresh()
}
