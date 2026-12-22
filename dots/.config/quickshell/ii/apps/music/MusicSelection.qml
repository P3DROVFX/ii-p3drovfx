pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.services
import qs.music

// Tracks picked on the page in view, and the drag of one track or of the whole pick.
// Any MusicTrackRow takes part; MusicDropZone marks where a drag can land.
Singleton {
    id: root

    // ── Selection ───────────────────────────────────────────────────────────
    property var items: []
    property var _anchor: null
    readonly property int count: items.length
    readonly property bool active: count > 0
    readonly property var keys: {
        const out = ({});
        for (const it of items) out[keyOf(it)] = true;
        return out;
    }
    function keyOf(item): string { return String(item?.setVideoId || item?.videoId || ""); }
    function has(item): bool { return !!root.keys[root.keyOf(item)]; }
    function toggle(item): void {
        const key = root.keyOf(item);
        if (!key) return;
        root._anchor = item;
        root.items = root.keys[key] ? root.items.filter(x => root.keyOf(x) !== key) : root.items.concat([item]);
    }
    function add(list): void {
        const seen = Object.assign({}, root.keys);
        root.items = root.items.concat(Array.from(list || []).filter(x => {
            const key = root.keyOf(x);
            return x?.videoId && !seen[key] && (seen[key] = true);
        }));
    }
    // Shift: everything between the last pick and this one, in the order on screen.
    function extendTo(item, list, extra): void {
        const all = Array.from(list || []);
        const a = all.findIndex(x => root.keyOf(x) === root.keyOf(root._anchor));
        const b = all.findIndex(x => root.keyOf(x) === root.keyOf(item));
        if (a < 0 || b < 0) return root.toggle(item);
        root.add(all.slice(Math.min(a, b), Math.max(a, b) + 1).map(x => Object.assign({}, x, extra || {})));
    }
    function clear(): void {
        if (root.items.length) root.items = [];
        root._anchor = null;
    }
    Connections {
        target: MusicNav
        function onNavigated() { root.clear(); }
    }
    Connections {
        target: MusicSources
        function onCurrentChanged() { root.clear(); }
    }

    readonly property var playable: root.items.filter(t => MusicSources.isTrackPlayable(t))
    readonly property string source: {
        const kinds = new Set(root.items.map(t => MusicSources.sourceKindOf(t.videoId)));
        return kinds.size === 1 ? [...kinds][0] : "";
    }

    // ── Drag ────────────────────────────────────────────────────────────────
    property var dragItems: []
    property point dragPos: Qt.point(0, 0)      // scene coordinates
    property var zones: []
    property var zone: null
    readonly property bool dragging: dragItems.length > 0
    function startDrag(item, pos): void {
        root.dragItems = root.has(item) ? root.items : [item];
        root.moveDrag(pos);
    }
    function moveDrag(pos): void {
        root.dragPos = Qt.point(pos.x, pos.y);
        let found = null;
        for (const z of root.zones) {
            if (!z.available) continue;
            const p = z.mapFromItem(null, pos.x, pos.y);
            if (z.contains(p)) found = z;
        }
        root.zone = found;
    }
    function endDrag(drop: bool): void {
        const target = root.zone;
        const list = root.dragItems;
        root.zone = null;
        root.dragItems = [];
        if (!drop || !target || !list.length) return;
        target.dropped(list);
        root.clear();
    }
    function register(z): void { root.zones = root.zones.concat([z]); }
    function unregister(z): void {
        if (root.zone === z) root.zone = null;
        root.zones = root.zones.filter(x => x !== z);
    }
}
