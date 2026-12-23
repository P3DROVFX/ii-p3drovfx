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

    function test_foreignDesktopShrinksToFit() {
        const widget = entry();
        const desktop = WidgetPlacement.resolve(widget, "DP-2", false, 1536, 864);
        compare(desktop.x, 968);
        compare(desktop.y, 552);
        fuzzyCompare(desktop.scale, 1, 0.0001);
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
        fuzzyCompare(desktop.scale, 1, 0.0001);
    }

    function test_fitFactor_data() {
        return [
            { tag: "same", ref: [1920, 1080], screen: [1920, 1080], factor: 1 },
            { tag: "bigger never grows", ref: [1920, 1080], screen: [2560, 1600], factor: 1 },
            { tag: "tighter axis wins", ref: [2560, 1600], screen: [1920, 1080], factor: 0.675 },
            { tag: "ultrawide counts as 16:9", ref: [3440, 1440], screen: [1920, 1080], factor: 0.75 },
            { tag: "portrait", ref: [1920, 1080], screen: [1080, 1920], factor: 0.5625 }
        ];
    }

    function test_fitFactor(data) {
        fuzzyCompare(WidgetPlacement.fitFactor(data.ref[0], data.ref[1], data.screen[0], data.screen[1]), data.factor, 0.0001);
    }

    // The "Sys" store preset: made on 2560x1600, its right column fills the height.
    function test_stackedColumnDoesNotOverlap() {
        const make = (x, y, scale, w, h) => ({ size: { width: w, height: h },
            entry: { positions: { "eDP-1": { x: x, y: y, scale: scale, refWidth: 2560, refHeight: 1600 } } } });
        const column = [make(2262, 34, 1, 240, 240), make(2265.8, 366, 4 / 3, 240, 492),
                        make(2265.8, 990, 4 / 3, 240, 240), make(1986, 1320, 4 / 3, 492, 240)];
        let previous = 0;
        for (const item of column) {
            const placed = WidgetPlacement.resolve(item.entry, "eDP-1", false, 1920, 1080, item.size);
            const top = placed.y + item.size.height * (1 - placed.scale) / 2;
            verify(top >= previous - 0.5, "starts at " + top + ", previous ends at " + previous);
            previous = top + item.size.height * placed.scale;
        }
        verify(previous <= 1080.5);
    }

    // The new size belongs to this screen; another one must not shrink it again.
    function test_resizeRestampsTheEntry() {
        const widget = { id: "r", x: 100, y: 100, scale: 4 / 3, refWidth: 2560, refHeight: 1600,
            positions: { "test": { x: 100, y: 100, scale: 4 / 3, refWidth: 2560, refHeight: 1600 } } };
        WidgetPlacement.setScale(widget, "test", 1);
        compare(widget.refWidth, 1920);
        compare(widget.refHeight, 1080);
        compare(WidgetPlacement.resolve(widget, "test").scale, 1);
        compare(WidgetPlacement.resolve(widget, "DP-9", false, 1920, 1080).scale, 1);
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
                        const drawn = scale * WidgetPlacement.fitFactor(3440, 1440, screen[0], screen[1]);
                        const mapped = length => fraction * (length - 240 * drawn) - 120 * (1 - drawn);
                        fuzzyCompare(placed.scale, drawn, 0.0001);
                        fuzzyCompare(placed.x, mapped(screen[0]), 0.51);
                        fuzzyCompare(placed.y, mapped(screen[1]), 0.51);
                    }
                }
            }
        }
    }

    function test_outsideLegacyCoordinates() {
        const widget = {x: 4900, y: -400, scale: 1.5, refWidth: 1920, refHeight: 1080};
        const placed = WidgetPlacement.resolve(widget, "DP-1", false, 1536, 864, {width: 492, height: 240});
        // Clamped inside, at 1.5 * 0.8.
        fuzzyCompare(placed.x, 1536 - 492 * 1.1, 0.001);
        fuzzyCompare(placed.y, 24, 0.001);
        fuzzyCompare(placed.scale, 1.2, 0.0001);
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
            // Drawn at 0.75 since the ultrawide layout landed here, right edge kept.
            compare(placed.x, 1710);
            compare(placed.y, 870);
            compare(placed.scale, 0.75);
            compare(copy.positions.test.refWidth, undefined);
        }
        delete WidgetPlacement.widgetSizes.wide;
    }
}
