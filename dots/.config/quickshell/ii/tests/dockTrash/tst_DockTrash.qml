import QtQuick
import QtTest
import qs.services
import qs.modules.common
import "dock"
import "dock/widgets"

Item {
    id: scene
    width: 300
    height: 200

    Item {
        id: dock
        property bool isVertical: false
        property real buttonSlotSize: 66
        property real buttonSlotHeight: 68
        property real dotMargin: 9
        property real dotMarginV: 10
        property int fileDropAppIndex: -1
        function _getSlotMagScale() { return 1; }
        function onButtonEntered() {}
        function onButtonExited() {}
    }
    DockTrashButton { id: button; dockContent: dock; delegateIndex: 3 }
    DockTrashIcon { id: icon; y: 80; height: 48 }
    DockTrashContextMenu { id: menu; trashCount: 3 }

    TestCase {
        name: "DockTrash"
        when: windowShown

        function init() {
            Config.options = {dock: {}};
            Appearance.reducedMotion = false;
            TrashService.count = 0;
            TrashService.calls = [];
            dock.fileDropAppIndex = -1;
            icon.level = 0;
            menu.menuOpen = false;
        }
        function ids() { return menu.menuGroups.map(group => group.filter(e => e.visible !== false).map(e => e.id).join()).join("|"); }

        function test_shape_releases_extra_width() {
            compare(button.width, dock.buttonSlotSize * 1.4);
            Config.options = {dock: {widgetShapes: {trash: "Circle"}}};
            compare(button.width, dock.buttonSlotSize);
            Config.options = {dock: {squareWidgetBackgrounds: false}};
            compare(button.width, dock.buttonSlotSize * 1.4, "the pill does not follow the square widgets' switch");
        }
        function test_click_feedback() {
            Config.options = {dock: {launchAnimation: "bounce"}};
            mousePress(button, 24, 24, Qt.LeftButton);
            compare(button.pressProgress, 1);
            mouseRelease(button, 24, 24, Qt.LeftButton);
            compare(button.pressProgress, 0);
            compare(TrashService.calls.join(), "open");
            tryVerify(() => button.transform[0].y < 0);
        }
        function test_level_follows_the_trash() {
            compare(button.level, 0);
            TrashService.count = 1;
            verify(button.level > 0.45 && button.level < 0.6, "one item reaches the mouth but makes no heap");
            TrashService.count = 500;
            compare(button.level, 1);
        }
        function test_only_a_file_over_the_trash_is_offered() {
            dock.fileDropAppIndex = 2;
            verify(!button.offered);
            dock.fileDropAppIndex = 3;
            verify(button.offered);
        }
        function test_emptying_ends_at_rest() {
            icon.level = 1;
            tryCompare(icon, "_shown", 1);
            icon.clear();
            verify(icon._empty > 0);
            icon.level = 0;
            compare(icon._emptyFrom, 1);
            tryCompare(icon, "_empty", 0, 4000);
            tryCompare(icon, "_shown", 0);
        }
        function test_reduced_motion_does_not_animate() {
            Appearance.reducedMotion = true;
            icon.level = 1;
            compare(icon._shown, 1);
            icon.clear();
            icon.receive();
            compare(icon._empty, 0);
            compare(icon._drop, 0);
        }
        function test_emptying_asks_first() {
            menu.menuOpen = true;
            compare(ids(), "open|empty");
            menu.actionTriggered("empty");
            compare(TrashService.calls.length, 0);
            compare(ids(), "confirm,cancel");
            compare(menu.menuId, "", "the question is not filtered by the saved arrangement");
            menu.actionTriggered("cancel");
            compare(TrashService.calls.length, 0);
            menu.menuOpen = false;
            menu.menuOpen = true;
            compare(ids(), "open|empty", "it does not reopen on the question");
            menu.actionTriggered("empty");
            menu.actionTriggered("confirm");
            compare(TrashService.calls.join(), "empty");
        }
    }
}
