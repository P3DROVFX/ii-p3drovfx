import QtQuick
import QtTest
import qs.modules.common.functions

TestCase {
    name: "WidgetPlacement"

    function entry() {
        return {
            id: "cookie", lockBehavior: "custom", x: 1210, y: 690, scale: 1.25,
            refWidth: 1920, refHeight: 1080,
            positions: { "eDP-1": { x: 1210, y: 690, scale: 1.25 } }
        };
    }

    function test_lockInheritsLocalDesktop_data() {
        return [
            { tag: "reference", width: 1920, height: 1080 },
            { tag: "larger", width: 2560, height: 1600 },
            { tag: "fractional-scale", width: 1707, height: 1067 }
        ];
    }

    function test_lockInheritsLocalDesktop(data) {
        const widget = entry();
        const before = JSON.stringify(widget);
        const desktop = WidgetPlacement.resolveIn([widget], "cookie", "eDP-1", false, data.width, data.height);
        const locked = WidgetPlacement.resolveIn([widget], "cookie", "eDP-1", true, data.width, data.height);
        compare(locked.x, desktop.x);
        compare(locked.y, desktop.y);
        compare(locked.scale, desktop.scale);
        // Inheriting the desktop must not create an independent lock placement.
        compare(locked.forked, false);
        compare(JSON.stringify(widget), before);
    }

    function test_explicitLockRemainsIndependent() {
        const widget = entry();
        widget.lockPositions = { "eDP-1": { x: 500, y: 300, scale: 0.75 } };
        const locked = WidgetPlacement.resolve(widget, "eDP-1", true, 2560, 1600);
        compare(locked.x, 500);
        compare(locked.y, 300);
        compare(locked.scale, 0.75);
        WidgetPlacement.clearFork(widget, "eDP-1", true);
        const inherited = WidgetPlacement.resolve(widget, "eDP-1", true, 2560, 1600);
        compare(inherited.x, 1210);
        compare(inherited.y, 690);
    }

    function test_foreignDesktopStillAdapts() {
        const widget = entry();
        const desktop = WidgetPlacement.resolve(widget, "DP-2", false, 2560, 1600);
        const locked = WidgetPlacement.resolve(widget, "DP-2", true, 2560, 1600);
        fuzzyCompare(desktop.x, 1613, 0.5);
        fuzzyCompare(desktop.y, 1022, 0.5);
        compare(locked.x, desktop.x);
        compare(locked.y, desktop.y);
    }

    function test_foreignLockStillAdaptsOverLocalDesktop() {
        const widget = entry();
        widget.lockPositions = { "DP-2": { x: 600, y: 540 } };
        const locked = WidgetPlacement.resolve(widget, "eDP-1", true, 2560, 1600);
        compare(locked.x, 800);
        compare(locked.y, 800);
    }

    function test_foreignDesktopPreservesSize() {
        const widget = entry();
        const desktop = WidgetPlacement.resolve(widget, "DP-2", false, 1536, 864);
        compare(desktop.x, 968);
        compare(desktop.y, 552);
        fuzzyCompare(desktop.scale, 1.25, 0.0001);
    }

    // A local fork is this screen's own layout and is never adapted...
    function test_localForkIsNotAdapted() {
        const widget = entry();
        const desktop = WidgetPlacement.resolve(widget, "eDP-1", false, 1536, 864);
        compare(desktop.x, 1210);
        fuzzyCompare(desktop.scale, 1.25, 0.0001);
    }

    // ...unless a preset stamped it with its author's screen.
    function test_stampedForkAdapts() {
        const widget = entry();
        widget.positions["eDP-1"].refWidth = 1920;
        widget.positions["eDP-1"].refHeight = 1080;
        const desktop = WidgetPlacement.resolve(widget, "eDP-1", false, 1536, 864);
        compare(desktop.x, 968);
        compare(desktop.y, 552);
        fuzzyCompare(desktop.scale, 1.25, 0.0001);
    }

    function test_visualEdgesAndCenter() {
        const size = {width: 240, height: 240};
        for (const scale of [0.5, 1, 1.25, 2]) {
            for (const fraction of [0, 0.5, 1]) {
                const offset = 120 * (1 - scale);
                const position = length => fraction * (length - 240 * scale) - offset;
                const fork = {refWidth: 3440, refHeight: 1440, scale: scale,
                              x: position(3440), y: position(1440)};
                const widget = {positions: {"DP-1": fork}};
                for (const monitor of ["DP-1", "HDMI-A-1"]) {
                    for (const screen of [[1920, 1080], [1080, 1920], [5120, 1440], [1366, 768]]) {
                        const placed = WidgetPlacement.resolve(widget, monitor, false, screen[0], screen[1], size);
                        compare(placed.scale, scale);
                        fuzzyCompare(placed.x, position(screen[0]), 0.51);
                        fuzzyCompare(placed.y, position(screen[1]), 0.51);
                    }
                }
            }
        }
    }

    function test_outsideLegacyCoordinates() {
        const widget = {x: 4900, y: -400, scale: 1.5, refWidth: 1920, refHeight: 1080};
        const placed = WidgetPlacement.resolve(widget, "DP-1", false, 1536, 864, {width: 492, height: 240});
        compare(placed.x, 1536 - 492 * 1.25);
        compare(placed.y, 60);
        compare(placed.scale, 1.5);
    }

    function test_firstResizeKeepsMappedOrigin() {
        const widget = {id: "wide", x: 3200, y: 1200, refWidth: 3440, refHeight: 1440};
        WidgetPlacement.widgetSizes.wide = {width: 240, height: 240};
        for (const matching of [false, true]) {
            const copy = JSON.parse(JSON.stringify(widget));
            if (matching)
                copy.positions = {test: JSON.parse(JSON.stringify(widget))};
            WidgetPlacement.setScale(copy, "test", 0.75);
            const placed = WidgetPlacement.resolve(copy, "test");
            compare(placed.x, 1680);
            compare(placed.y, 840);
            compare(placed.scale, 0.75);
            compare(copy.positions.test.refWidth, undefined);
        }
        delete WidgetPlacement.widgetSizes.wide;
    }
}
