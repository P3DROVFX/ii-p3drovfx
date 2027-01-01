pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * The files of a FolderView under a header for each date, as tiles or as lines. A header folds its group.
 *
 * Every line has a known height, so where each one is comes from adding them up: only the lines near
 * the window exist, and the marquee and the keyboard work on lines that do not.
 */
Flickable {
    id: root
    required property var view
    property var groups: []
    property bool tiles: true
    property int columns: 1
    property real cellWidth: 160
    property real lineHeight: 200
    readonly property real headerHeight: 46

    // ── A group that folds or unfolds ───────────────────────────────────
    // Its lines stay laid out as if it was open while `part` goes to 0 or 1: they are cut where the
    // next header is by then, and what is below is moved up by what is missing. Nothing but `part`
    // changes on the way, and only the lines that fit the window take part.
    property string moving: ""
    property real part: 1
    property var _groups: []
    property var _open: ({})
    property string _loc: ""
    onGroupsChanged: root._take()
    Component.onCompleted: root._take()
    function _take(): void {
        const loc = String(root.view?.loc ?? "");
        const turned = loc === root._loc ? root.groups.filter(g => root._open[g.key] === !g.open) : [];
        const gone = loc !== root._loc || !root.groups.some(g => g.key === root.moving);
        const open = {};
        for (const g of root.groups)
            open[g.key] = g.open;
        root._open = open;
        root._loc = loc;
        if (turned.length === 1 && root.visible && !FileManagerStyle.reducedMotion) {
            const group = turned[0];
            fold.stop();
            if (root.moving !== group.key) {
                root.part = group.open ? 0 : 1;
                root.moving = group.key;
            }
            root._groups = root.groups;
            fold.to = group.open ? 1 : 0;
            fold.start();
            return;
        }
        if (turned.length > 0 || gone) {
            fold.stop();
            root.moving = "";
        }
        root._groups = root.groups;
    }
    NumberAnimation {
        id: fold
        target: root
        property: "part"
        duration: FileManagerStyle.motionDefault.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        onFinished: root.moving = ""
    }

    /// { lines: [{ key, y, h, group | items, first, inside, after }], total, edge, travel }: `first` is the
    /// index of its first item in shownItems, `inside` and `after` say where it is from the moving group.
    readonly property var layout: {
        const out = [];
        let y = 0, index = 0, edge = 0, travel = 0, after = false;
        for (const group of root._groups) {
            const inside = group.key === root.moving;
            out.push({ key: `h:${group.key}`, y: y, h: root.headerHeight, group: group, items: null, first: index, inside: false, after: after });
            y += root.headerHeight;
            if (!group.open && !inside)
                continue;
            edge = inside ? y : edge;
            for (let i = 0; i < group.items.length; i += root.columns) {
                if (inside && y - edge > root.height)
                    break;
                const items = group.items.slice(i, i + root.columns);
                out.push({ key: `i:${items[0].path}`, y: y, h: root.lineHeight, group: null, items: items, first: index + i, inside: inside, after: after });
                y += root.lineHeight;
            }
            if (group.open)
                index += group.items.length;
            y += 10;
            if (inside) {
                travel = y - edge;
                after = true;
            }
        }
        return { lines: out, total: out.length > 0 ? out[out.length - 1].y + out[out.length - 1].h : 0, edge: edge, travel: travel };
    }
    readonly property var lines: layout.lines
    /// The lines with files of shownItems: not those of a group on its way to closed.
    readonly property var fileLines: lines.filter(l => l.items && (!l.inside || root._open[root.moving]))
    readonly property real missing: root.moving === "" ? 0 : (1 - root.part) * layout.travel
    readonly property real total: layout.total - missing
    // In steps, so that scrolling one pixel does not go through all the lines again.
    readonly property int step: Math.floor(contentY / 120)
    readonly property var near: {
        const from = step * 120 - 200, to = from + height + 520;
        return lines.filter(l => l.y + l.h > from && l.y - (l.after ? layout.travel : 0) < to);
    }

    contentWidth: width
    contentHeight: total
    bottomMargin: 96
    clip: true
    interactive: false
    boundsBehavior: Flickable.StopAtBounds
    onTotalChanged: Qt.callLater(root.keepInside)
    function keepInside(): void {
        root.contentY = Math.max(0, Math.min(root.contentY, root.contentHeight + root.bottomMargin - root.height));
    }

    function stopScroll(): void {
        scroll.stop();
    }
    function lineOf(index: int): var {
        return root.fileLines.find(l => index >= l.first && index < l.first + l.items.length) ?? null;
    }
    function reveal(index: int): void {
        const line = root.lineOf(index);
        if (!line)
            return;
        // With its header when it is the first of the group.
        const i = root.lines.indexOf(line);
        const top = i > 0 && root.lines[i - 1].group ? root.lines[i - 1].y : line.y;
        if (top < root.contentY)
            root.contentY = top;
        else if (line.y + line.h > root.contentY + root.height - root.bottomMargin)
            root.contentY = line.y + line.h - root.height + root.bottomMargin;
    }
    /// The item above or below, in the same column or the last one of a shorter line.
    function lineStep(index: int, by: int): int {
        const only = root.fileLines;
        const at = only.findIndex(l => index >= l.first && index < l.first + l.items.length);
        const to = only[at + by];
        return at < 0 ? 0 : to ? to.first + Math.min(index - only[at].first, to.items.length - 1) : index;
    }
    /// -1 over a header or nothing. In the coordinates of the window on the page, as is itemsIn.
    function indexAtPoint(x: real, y: real): int {
        if (x < 0 || y < 0 || x > root.width || y > root.height)
            return -1;
        const line = root.fileLines.find(l => y + root.contentY >= l.y && y + root.contentY < l.y + l.h);
        const column = Math.floor(x / root.cellWidth);
        return line && column < line.items.length ? line.first + column : -1;
    }
    function itemsIn(x: real, y: real, w: real, h: real): var {
        const top = y + root.contentY;
        const pad = root.tiles ? 6 : 1;
        const out = [];
        for (const line of root.fileLines) {
            if (line.y + line.h - pad <= top || line.y + pad >= top + h)
                continue;
            for (let c = 0; c < line.items.length; c++)
                if ((c + 1) * root.cellWidth - pad > x && c * root.cellWidth + pad < x + w)
                    out.push(line.items[c]);
        }
        return out;
    }

    TouchpadScrollHandler {
        id: scroll
        flickable: root
        forceEnabled: true
        bounce: true
        scrollAllowed: !root.view.marqueePressed && root.visible
    }
    ScrollBar.vertical: StyledScrollBar {}

    Repeater {
        model: ScriptModel {
            values: root.near
            objectProp: "key"
        }
        delegate: Item {
            id: line
            required property var modelData
            y: modelData.y - (modelData.after ? root.missing : 0)
            width: root.width
            height: modelData.inside ? Math.max(0, Math.min(modelData.h, root.layout.edge + root.layout.travel - root.missing - modelData.y)) : modelData.h
            clip: modelData.inside
            opacity: modelData.inside ? Math.min(1, root.part * 1.4) : 1

            Loader {
                width: parent.width
                height: line.modelData.h
                sourceComponent: line.modelData.group ? header : root.tiles ? tileLine : listLine
            }
            Component {
                id: header
                Item {
                    readonly property var group: line.modelData.group ?? ({ key: "", label: "", items: [], open: true })

                    Rectangle {
                        visible: line.modelData.y > 0
                        x: 8
                        width: parent.width - 16
                        height: 1
                        color: FileManagerStyle.colOutlineVariant
                    }
                    Rectangle {
                        anchors { fill: parent; topMargin: 5; bottomMargin: 5; rightMargin: 8 }
                        radius: height / 2
                        color: Qt.alpha(FileManagerStyle.colOnSurface, hover.hovered ? 0.08 : 0)
                        Behavior on color {
                            enabled: !FileManagerStyle.reducedMotion
                            animation: FileManagerStyle.motionFast.colorAnimation.createObject(this)
                        }
                    }
                    Row {
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "expand_more"
                            iconSize: 20
                            color: FileManagerStyle.colOnSurfaceVariant
                            rotation: group.open ? 0 : -90
                            Behavior on rotation {
                                enabled: !FileManagerStyle.reducedMotion
                                animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                            }
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: group.label
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(group.items.length)
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: FileManagerStyle.colSubtext
                        }
                    }
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: root.view.store.foldGroup(root.view.loc, group.key, group.open)
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: group.label
                }
            }
            Component {
                id: tileLine
                Item {
                    Repeater {
                        model: ScriptModel { values: line.modelData.items ?? []; objectProp: "path" }
                        FolderTile {
                            required property var modelData
                            required property int index
                            view: root.view
                            item: modelData
                            itemIndex: index
                            x: index * root.cellWidth
                            width: root.cellWidth
                            height: root.lineHeight
                        }
                    }
                }
            }
            Component {
                id: listLine
                FolderRow {
                    view: root.view
                    item: line.modelData.items?.[0] ?? ({})
                }
            }
        }
    }
}
