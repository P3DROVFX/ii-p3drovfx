import QtQuick
import QtTest
import "dock/widgets"
import "dock"
import qs.modules.common

TestCase {
    id: testCase
    name: "DockPopups"
    when: windowShown
    visible: true
    width: 900
    height: 700

    Component { id: popupComponent; DockContextMenuBase { showHeader: false; contentComponent: Item { implicitWidth: 240; implicitHeight: 150 } } }
    Component { id: appComponent; DockAppButton {} }
    Component { id: tileComponent; DockAppGroupButton {} }
    Component { id: menuComponent; DockContextMenu {} }
    Component { id: groupComponent; DockGroupPopup {} }
    Component { id: faceComponent; Item { property alias face: drawing; width: 48; height: 48; Rectangle { id: drawing; anchors.fill: parent; color: "red" } } }
    Component { id: panelComponent; DockMorphPopup { scalesContent: true; contentComponent: Item { implicitWidth: 240; implicitHeight: 150 } } }
    QtObject {
        id: fakeDock
        property string dockPos: "bottom"
        property bool isVertical: false
        property real buttonSlotSize: 72
        property real buttonSlotHeight: 72
        property int groupAnimationDuration: 120
        property string groupTransitionKind: ""
        property int openMenus: 0
        property bool buttonHovered: false
        property bool suppressHover: false
        property var lastHoveredButton: null
        property int dragStarts: 0
        function onButtonEntered(item) {}
        function onButtonExited(item) {}
        function startItemDrag(index, item, x, y) { dragStarts++; }
        function moveItemDrag(item, x, y) {}
        function endItemDrag() {}
        function cancelDrag() {}
        function isGroupExiting(id) { return false; }
        function isGroupEntryTransition(id) { return false; }
        function registerContextMenuOpen() { openMenus++; }
        function registerContextMenuClose() { openMenus--; }
        property var removed: []
        property var group: null
        function removeAppFromGroup(groupId, appId) {
            removed = removed.concat([appId]);
            group.apps = group.apps.filter(app => app.appId !== appId);
            return true;
        }
    }

    QtObject {
        id: appWindow
        property bool activated: true
        property int activations: 0
        function activate() { activations++; }
    }
    NumberAnimation { id: magnifyAnimation; property: "dockMagnificationScale"; to: 1.8; duration: 240 }

    function init() {
        fakeDock.removed = [];
        fakeDock.group = null;
        fakeDock.dragStarts = 0;
        appWindow.activations = 0;
    }
    function settle(popup) { tryCompare(popup, "popupProgress", 1); }
    function group() {
        const popup = createTemporaryObject(groupComponent, testCase, {
            dockContent: fakeDock, groupId: "test",
            apps: [{appId:"a",toplevels:[]},{appId:"b",toplevels:[]},{appId:"c",toplevels:[]}]
        });
        verify(popup);
        fakeDock.group = popup;
        popup.open();
        settle(popup);
        return popup;
    }
    function findApp(item, id) {
        if (item.appData?.appId === id && typeof item.removeMember === "function")
            return item;
        for (let child of item.children ?? []) {
            const found = findApp(child, id);
            if (found)
                return found;
        }
        return null;
    }
    function test_closeAtFirstFrame() {
        const popup = createTemporaryObject(popupComponent, testCase);
        popup.open();
        popup.close();
        tryCompare(popup, "active", false);
        compare(popup.item, null);
        compare(popup.isClosing, false);
    }
    function test_reverseClosingPreservesLoader() {
        const popup = createTemporaryObject(popupComponent, testCase);
        popup.open();
        settle(popup);
        const item = popup.item;
        popup.close();
        wait(40);
        const p = popup.popupProgress;
        verify(p > 0 && p < 1);
        popup.open();
        compare(popup.item, item);
        compare(popup.popupProgress, p);
        settle(popup);
        popup.close();
        tryCompare(popup, "active", false);
        popup.open();
        verify(popup.item !== null);
        verify(popup.popupProgress < 1);
        settle(popup);
    }
    function test_direction_data() {
        return [{tag:"bottom",x:0,y:1},{tag:"top",x:0,y:-1},{tag:"left",x:-1,y:0},{tag:"right",x:1,y:0}];
    }
    function test_direction(data) {
        const popup = createTemporaryObject(popupComponent, testCase, {dockPos:data.tag});
        compare(popup.motionX, data.x);
        compare(popup.motionY, data.y);
    }
    function test_folderKeepsMembersAndOpenPopup() {
        const popup = group();
        const a = findApp(popup.item, "a");
        const b = findApp(popup.item, "b");
        const c = findApp(popup.item, "c");
        verify(a && b && c);
        popup.apps = [popup.apps[2], popup.apps[0], popup.apps[1]];
        compare(findApp(popup.item, "a"), a);
        compare(findApp(popup.item, "c"), c);
        b.removeMember();
        compare(fakeDock.removed.length, 0);
        verify(b.removing);
        tryCompare(fakeDock, "removed", ["b"]);
        verify(popup.active);
        compare(findApp(popup.item, "a"), a);
        compare(findApp(popup.item, "c"), c);
    }
    function test_folderDragCancelDoesNotRemoveOrLaunch() {
        const popup = group();
        const app = findApp(popup.item, "a");
        app.pressedAction({x:20,y:20});
        app.down = true;
        app.positionChangedAction({x:57.25,y:41.5});
        verify(app.dragActive);
        compare(app.dragX, 37.25);
        compare(app.dragY, 21.5);
        app.down = false;
        popup.pointerInsidePopup = true;
        app.releaseAction();
        compare(app.dragActive, false);
        verify(app.suppressClick);
        tryCompare(app, "dragX", 0);
        tryCompare(app, "dragY", 0);
        compare(fakeDock.removed.length, 0);
    }
    function test_folderReleaseOutsideCommitsOnce() {
        const popup = group();
        const app = findApp(popup.item, "a");
        app.pressedAction({x:20,y:20});
        app.down = true;
        app.positionChangedAction({x:180,y:100});
        app.down = false;
        popup.pointerInsidePopup = false;
        app.releaseAction();
        verify(app.removing);
        compare(fakeDock.removed.length, 0);
        tryCompare(fakeDock, "removed", ["a"]);
    }
    function test_closeWhileRemovingCompletesRequest() {
        const popup = group();
        const app = findApp(popup.item, "a");
        popup.close();
        wait(30);
        app.removeMember();
        tryCompare(popup, "active", false);
        compare(fakeDock.removed.length, 1);
        compare(fakeDock.removed[0], "a");
    }
    function findMember(item, id) {
        if (item.entryKey === id && item.entry !== undefined)
            return item;
        for (let child of item.children ?? []) {
            const found = findMember(child, id);
            if (found)
                return found;
        }
        return null;
    }
    function test_folderTileRetainsLeavingMember() {
        const tile = createTemporaryObject(tileComponent, testCase, {
            dockContent: fakeDock, groupId: "test",
            apps: [{appId:"a",toplevels:[]},{appId:"b",toplevels:[]},{appId:"c",toplevels:[]}]
        });
        verify(tile);
        wait(140);
        const a = findMember(tile, "a");
        const b = findMember(tile, "b");
        const c = findMember(tile, "c");
        verify(a && b && c);
        tile.apps = [tile.apps[0], tile.apps[2]];
        compare(findMember(tile, "b"), b);
        verify(b.leaving);
        compare(findMember(tile, "a"), a);
        wait(180);
        compare(findMember(tile, "b"), null);
        compare(findMember(tile, "c"), c);
        tryCompare(c, "x", tile.cellSize + tile.gridGap);
        tryCompare(c, "y", 0);
        const surface = tile.children.find(child => child.width === tile.buttonSize * 0.92);
        verify(surface);
        compare(surface.color, Appearance.colors.colLayer0);
    }
    function morphOf(item) {
        const items = item.data;
        for (let i = 0; i < items.length; i++) {
            if (items[i]?.homeRect !== undefined && items[i].covering !== undefined)
                return items[i];
        }
        return null;
    }
    function groupTile() {
        const tile = createTemporaryObject(tileComponent, testCase, {
            x: 300, y: 500, dockContent: fakeDock, groupId: "test",
            apps: [{appId:"a",toplevels:[]},{appId:"b",toplevels:[]},{appId:"c",toplevels:[]}]
        });
        verify(tile);
        wait(140);
        return tile;
    }
    // The card starts as the tile, icon over icon, ends as the grid, and comes
    // back to the same place.
    function test_tileBecomesTheFolder() {
        const tile = groupTile();
        const popup = morphOf(tile);
        popup.open();
        const home = popup.homeRect;
        compare(popup.liveRect, home);
        fuzzyCompare(home.width, tile.buttonSize * 0.92, 0.01);
        const icon = findApp(popup.item, "b");
        const picture = popup.sourceRects[1];
        fuzzyCompare(icon.mapToItem(popup.item, 0, 0).x, picture.x, 0.01);
        fuzzyCompare(icon.mapToItem(popup.item, icon.width, 0).x, picture.x + picture.width, 0.01);
        settle(popup);
        compare(popup.liveRect.width, popup.cardWidth);
        compare(popup.covering, true);
        // Flush with the tile's dock-side edge.
        verify(Math.abs(popup.liveRect.y + popup.liveRect.height - home.y - home.height) <= 1);
        compare(fakeDock.openMenus, 1);
        popup.close();
        tryCompare(popup, "active", false);
        compare(popup.liveRect, home);
        compare(popup.covering, false);
        compare(fakeDock.openMenus, 0);
    }
    function test_folderReversesMidFlight() {
        const popup = morphOf(groupTile());
        popup.open();
        settle(popup);
        popup.close();
        tryVerify(() => popup.popupProgress < 0.8);
        const at = popup.popupProgress;
        verify(at > 0);
        popup.open();
        compare(popup.popupProgress, at);
        verify(!popup.isClosing);
        settle(popup);
        popup.close();
        tryCompare(popup, "active", false);
    }
    // A widget's panel: its drawing goes along, and the content is the card's
    // size from the first frame to the last.
    function test_widgetBecomesItsPanel() {
        const tile = createTemporaryObject(faceComponent, testCase, { x: 300, y: 500 });
        const popup = createTemporaryObject(panelComponent, tile, { originItem: tile, faceItem: tile.face, dockPos: "bottom" });
        popup.open();
        tryVerify(() => popup.covering);
        verify(popup.faceUrl !== "");
        settle(popup);
        compare(popup.liveRect.width, 240 + popup.cardPadding * 2);
        popup.close();
        tryCompare(popup, "active", false);
        compare(popup.covering, false);
    }
    function test_hoverPopupLeavesTheTileAlone() {
        const tile = createTemporaryObject(faceComponent, testCase, { x: 300, y: 500 });
        const popup = createTemporaryObject(panelComponent, tile, { originItem: tile, dockPos: "bottom", detached: true, passive: true });
        popup.open();
        settle(popup);
        compare(popup.covering, false);
        verify(popup.liveRect.y + popup.liveRect.height < popup.homeRect.y);
        popup.close();
        tryCompare(popup, "active", false);
    }
    function test_warmingDoesNotOpen() {
        const popup = morphOf(groupTile());
        const menus = fakeDock.openMenus;
        popup.warm();
        tryVerify(() => popup.item !== null);
        wait(60);
        compare(popup.active, false);
        compare(popup.covering, false);
        compare(fakeDock.openMenus, menus);
        popup.cool();
        tryVerify(() => popup.item === null);
    }
    function menuRows(item, result) {
        if (item.title !== undefined && item.trailingKind !== undefined && item.first !== undefined)
            result.push(item);
        for (let child of item.children ?? [])
            menuRows(child, result);
        return result;
    }
    function findByProperty(item, name) {
        if (item[name] !== undefined)
            return item;
        for (let child of item.children ?? []) {
            const found = findByProperty(child, name);
            if (found)
                return found;
        }
        return null;
    }
    // The rows arrive together with the surface (no cascade), and the popup
    // has its final size on the first frame: a Layout's implicit height only
    // settles after a polish, which mapped the surface at the wrong size and
    // re-anchored it a frame later.
    function test_contextMenuSizedOnFirstFrame() {
        const popup = createTemporaryObject(menuComponent, testCase, {
            appToplevel: {appId: "browser", toplevels: [appWindow]}
        });
        verify(popup);
        popup.open();
        const groups = findByProperty(popup.item, "visibleGroups");
        verify(groups);
        const firstHeight = popup.item.implicitHeight;
        verify(groups.implicitHeight > 0);
        wait(35);
        verify(popup.popupProgress > 0 && popup.popupProgress < 1);
        const rows = menuRows(popup.item, []);
        verify(rows.length > 1);
        verify(rows[0].first);
        compare(popup.item.implicitHeight, firstHeight);
        settle(popup);
        compare(popup.item.implicitHeight, firstHeight);
    }
    function test_clickDuringMagnificationDoesNotStartDrag() {
        const app = createTemporaryObject(appComponent, testCase, {
            x: 180, y: 180, dockContent: fakeDock, delegateIndex: 0,
            dockMagnificationScale: 1,
            appToplevel: {appId: "browser", pinned: true, toplevels: [appWindow]}
        });
        verify(app);
        const cursor = app.mapToItem(testCase, app.width - 7, 10);
        mouseMove(testCase, cursor.x, cursor.y);
        mousePress(testCase, cursor.x, cursor.y);
        verify(app._pressed);
        const pressedScale = app.scale;
        magnifyAnimation.target = app;
        magnifyAnimation.start();
        for (let frame = 0; frame < 10; frame++) {
            wait(18);
            // Same physical pointer while the underlying hit area grows.
            mouseMove(testCase, cursor.x, cursor.y);
            compare(fakeDock.dragStarts, 0);
        }
        verify(app.scale > pressedScale);
        mouseRelease(testCase, cursor.x, cursor.y);
        compare(appWindow.activations, 1);
        compare(fakeDock.dragStarts, 0);
        tryCompare(app, "pressProgress", 0);
        tryCompare(app, "dockMagnificationScale", 1.8);
    }
}
