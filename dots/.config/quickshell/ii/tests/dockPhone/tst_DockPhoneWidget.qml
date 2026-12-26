import QtQuick
import QtTest
import qs.modules.common
import qs.services
import "dock"

/**
 * The dock's phone shortcut: a Pixel on a pill, in the shell's colours, that
 * says whether a phone is there and whether its screen is open.
 */
TestCase {
    id: testCase
    name: "DockPhoneWidget"
    when: windowShown
    width: 200
    height: 200

    Component {
        id: widgetComponent
        DockPhoneWidget {
            dockContent: null
        }
    }

    function init() {
        Config.options = { dock: { height: 60, enableAppTooltip: false, launchAnimation: "bounce" } };
        KdeConnectService.activeDeviceId = "kde-s23";
        KdeConnectService.activeReachable = true;
        KdeConnectService.activeDevice = { name: "Galaxy S23", charge: 64 };
        KdeConnectService.activeDeviceDisplayName = "S23";
        PhoneScrcpyService.mirrorRunning = false;
    }

    function find(item, test) {
        if (test(item))
            return item;
        for (const child of item.children ?? []) {
            const found = find(child, test);
            if (found)
                return found;
        }
        return null;
    }
    function make(properties) {
        const widget = createTemporaryObject(widgetComponent, testCase, properties ?? {});
        verify(widget);
        return widget;
    }
    function phoneOf(widget) {
        return find(widget, item => item.bodyColor !== undefined);
    }

    function test_thePillIsLongerThanItIsTall() {
        const pill = phoneOf(make()).parent;
        verify(pill.width > pill.height);
        compare(pill.radius, pill.height / 2);
        const side = phoneOf(make({ isVertical: true })).parent;
        compare(side.height, Appearance.sizes.dockButtonSize);
        verify(side.width <= side.height);
    }

    function test_shapeReleasesExtraWidth() {
        const widget = make();
        compare(widget.width, widget.slotWidth * 1.4);
        Config.options = {dock: {height: 60, widgetShapes: {phone: "Circle"}}};
        compare(widget.width, widget.slotWidth);
        Config.options = {dock: {height: 60, squareWidgetBackgrounds: false}};
        compare(widget.width, widget.slotWidth * 1.4, "the pill does not follow the square widgets' switch");
    }

    function test_thePhoneFitsInThePill() {
        const phone = phoneOf(make());
        verify(phone.height < phone.parent.height);
        verify(phone.width < phone.height);
        const lenses = find(phone, item => item.fillMode !== undefined);
        tryCompare(lenses, "status", Image.Ready);
    }

    function test_dimsWithoutAPhone() {
        const phone = phoneOf(make());
        compare(phone.opacity, 1);
        KdeConnectService.activeReachable = false;
        tryCompare(phone, "opacity", 0.4);
    }

    function test_lightsUpWhileMirroring() {
        const phone = phoneOf(make());
        const idle = String(phone.parent.color);
        PhoneScrcpyService.mirrorRunning = true;
        tryVerify(() => Qt.colorEqual(phone.parent.color, Appearance.colors.colPrimaryContainer));
        verify(String(phone.parent.color) !== idle);
        compare(phone.bodyColor, Appearance.colors.colPrimary);
    }

    // Also when the widget is made with the mirror already open.
    function test_theDotSitsOnTheDockEdge() {
        PhoneScrcpyService.mirrorRunning = true;
        const widget = make();
        const dot = find(widget, item => String(item.color) === String(Appearance.colors.colPrimary) && item.width < 8);
        fuzzyCompare(dot.x + dot.width / 2, widget.width / 2, 0.6);
        verify(dot.y > widget.height / 2);
    }
}
