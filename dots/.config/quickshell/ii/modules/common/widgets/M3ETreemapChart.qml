pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Nested squarified treemap (the tile counterpart of M3ESunburstChart), three levels
 * deep. Takes the same node shape, plus per-node colour pairs:
 * { id, name, size, isDir, container, onContainer, children: [...] }.
 * Space a folder's children leave uncovered stays in the folder's own tone: those are
 * the files directly inside it.
 */
Item {
    id: root

    property var focusNode: null
    property string externalHoverId: ""
    property int maxDepth: 3

    signal nodeHovered(var node)
    signal drillDown(var node)

    implicitWidth: 520
    implicitHeight: 400

    readonly property real gap: 3
    readonly property real headerH: 22
    readonly property real innerPad: 4
    property var hoveredTile: null

    // Bruls, Huizing & van Wijk squarified layout: rows are filled along the short side
    // while the worst aspect ratio in the row keeps improving.
    function squarify(values: var, x: real, y: real, w: real, h: real): var {
        const out = [];
        const total = values.reduce((a, v) => a + v, 0);
        if (total <= 0 || w <= 0 || h <= 0)
            return out;
        const scale = (w * h) / total;
        const areas = values.map(v => v * scale);
        let rx = x, ry = y, rw = w, rh = h;
        let row = [];
        const worst = (r, side) => {
            const s = r.reduce((a, v) => a + v, 0);
            const mx = Math.max(...r), mn = Math.min(...r);
            return Math.max(side * side * mx / (s * s), (s * s) / (side * side * mn));
        };
        const lay = r => {
            const s = r.reduce((a, v) => a + v, 0);
            if (rw >= rh) {
                const cw = s / rh;
                let cy = ry;
                for (const a of r) {
                    out.push({ x: rx, y: cy, w: cw, h: a / cw });
                    cy += a / cw;
                }
                rx += cw;
                rw -= cw;
            } else {
                const ch = s / rw;
                let cx = rx;
                for (const a of r) {
                    out.push({ x: cx, y: ry, w: a / ch, h: ch });
                    cx += a / ch;
                }
                ry += ch;
                rh -= ch;
            }
        };
        let i = 0;
        while (i < areas.length) {
            const side = Math.min(rw, rh);
            const a = areas[i];
            if (row.length === 0 || worst(row.concat([a]), side) <= worst(row, side)) {
                row.push(a);
                i++;
            } else {
                lay(row);
                row = [];
            }
        }
        if (row.length > 0)
            lay(row);
        return out;
    }

    readonly property var tiles: {
        const fn = root.focusNode;
        const out = [];
        if (!fn || root.width <= 0 || root.height <= 0)
            return out;
        const place = (node, x, y, w, h, depth, parentIdx) => {
            const kids = [];
            const all = node.children ?? [];
            for (let i = 0; i < (all.length ?? 0); i++) {
                if (Number(all[i]?.size || 0) > 0)
                    kids.push(all[i]);
            }
            if (kids.length === 0)
                return;
            const values = kids.map(c => Number(c.size));
            const covered = values.reduce((a, v) => a + v, 0);
            // A filler for the folder's own files keeps child tiles at their true share.
            const rest = Number(node.size || 0) - covered;
            if (rest > 0)
                values.push(rest);
            const rects = root.squarify(values, x, y, w, h);
            for (let i = 0; i < kids.length; i++) {
                const r = rects[i];
                const tw = r.w - root.gap, th = r.h - root.gap;
                if (tw < 2 || th < 2)
                    continue;
                const c = kids[i];
                const idx = out.length;
                const nested = depth + 1 < root.maxDepth && c.isDir && (c.children?.length ?? 0) > 0
                    && tw >= 56 && th >= root.headerH + 26;
                out.push({
                    node: c,
                    parent: parentIdx,
                    depth: depth,
                    x: r.x + root.gap / 2,
                    y: r.y + root.gap / 2,
                    w: tw,
                    h: th,
                    nested: nested
                });
                if (nested)
                    place(c, r.x + root.gap / 2 + root.innerPad, r.y + root.gap / 2 + root.headerH,
                          tw - 2 * root.innerPad, th - root.headerH - root.innerPad, depth + 1, idx);
            }
        };
        place(fn, 0, 0, root.width, root.height, 0, -1);
        return out;
    }

    function _hit(px: real, py: real): var {
        // Children come after their parent in `tiles`, so the last hit is the deepest.
        // Half a gap of slack makes neighbours meet, so crossing a gap never drops the
        // hover (the readout would flicker back to the folder between tiles).
        const k = root.gap / 2;
        let found = null;
        const list = root.tiles;
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            if (px >= t.x - k && px <= t.x + t.w + k && py >= t.y - k && py <= t.y + t.h + k)
                found = t;
        }
        return found;
    }

    function _drillTarget(t): var {
        // A file or an unscanned leaf drills into the folder that holds it.
        let cur = t;
        while (cur && !cur.node.isDir)
            cur = cur.parent >= 0 ? root.tiles[cur.parent] : null;
        return cur ? cur.node : null;
    }

    property real reveal: 1
    onFocusNodeChanged: {
        root.hoveredTile = null;
        revealAnim.stop();
        if (Appearance.reducedMotion) {
            root.reveal = 1;
        } else {
            root.reveal = 0;
            revealAnim.start();
        }
    }
    NumberAnimation {
        id: revealAnim
        target: root
        property: "reveal"
        to: 1
        duration: Appearance.animation.elementMoveFast.duration
        easing.type: Easing.OutCubic
    }

    Item {
        anchors.fill: parent
        opacity: root.reveal

        Repeater {
            model: root.tiles

            delegate: Rectangle {
                id: tile
                required property var modelData

                readonly property var node: modelData.node
                readonly property string activeId: root.hoveredTile ? String(root.hoveredTile.node.id) : root.externalHoverId
                readonly property bool hovered: activeId.length > 0 && String(node.id) === activeId
                // Deeper levels step toward the content colour (the guide's container-variant
                // mix), so the label pair never changes.
                readonly property color base: modelData.depth === 0
                    ? node.container
                    : ColorUtils.mix(node.container, node.onContainer, modelData.depth === 1 ? 0.88 : 0.78)

                x: modelData.x
                y: modelData.y
                width: modelData.w
                height: modelData.h
                radius: Math.min(modelData.depth === 0 ? Appearance.rounding.small : Appearance.rounding.verysmall,
                                 width / 2, height / 2)
                color: tile.hovered ? ColorUtils.mix(tile.base, node.onContainer, 0.9) : tile.base
                Behavior on color {
                    enabled: !Appearance.reducedMotion
                    ColorAnimation { duration: Appearance.animation.elementMoveFast.duration }
                }

                StyledText {
                    readonly property bool fits: tile.width >= 48 && tile.height >= 20
                    visible: fits
                    x: 7
                    y: tile.modelData.nested ? 3 : 5
                    width: tile.width - 14
                    elide: Text.ElideRight
                    text: String(tile.node.name ?? "")
                    font.pixelSize: tile.modelData.depth === 0 ? 12 : 11
                    font.weight: Font.Bold
                    color: tile.node.onContainer
                }

                StyledText {
                    visible: !tile.modelData.nested && tile.width >= 56 && tile.height >= 40
                    x: 7
                    y: 21
                    width: tile.width - 14
                    elide: Text.ElideRight
                    text: root._fmtSize(tile.node.size)
                    font.pixelSize: 11
                    color: tile.node.onContainer
                    opacity: 0.8
                }
            }
        }
    }

    function _fmtSize(bytes: real): string {
        const b = Number(bytes || 0);
        if (b < 1024)
            return Math.round(b) + " B";
        const units = ["KB", "MB", "GB", "TB"];
        let v = b / 1024;
        let i = 0;
        while (v >= 1024 && i < units.length - 1) {
            v /= 1024;
            i++;
        }
        return (v >= 100 ? v.toFixed(0) : v.toFixed(1).replace(/\.0$/, "")) + " " + units[i];
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.hoveredTile && root._drillTarget(root.hoveredTile) ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPositionChanged: mouse => {
            const hit = root._hit(mouse.x, mouse.y);
            if (hit !== root.hoveredTile) {
                root.hoveredTile = hit;
                root.nodeHovered(hit ? hit.node : null);
            }
        }
        onExited: {
            root.hoveredTile = null;
            root.nodeHovered(null);
        }
        onClicked: mouse => {
            const target = root._drillTarget(root._hit(mouse.x, mouse.y));
            if (target)
                root.drillDown(target);
        }
    }
}
