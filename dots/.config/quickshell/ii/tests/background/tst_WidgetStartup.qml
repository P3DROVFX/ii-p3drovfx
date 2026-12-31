import QtQuick
import QtTest
import WidgetTest
import qs.modules.common.functions

TestCase {
    name: "WidgetStartup"

    Component { id: manager; WidgetStateManager {} }

    function init() {
        Config.ready = false;
        Persistent.ready = false;
        Persistent.states.background.widgetsMigrated = false;
        Config.options.background.activeWidgets = [];
    }

    function test_restore_data() {
        return [{ tag: "config-first", configFirst: true }, { tag: "state-first", configFirst: false }];
    }

    function test_restore(data) {
        const state = createTemporaryObject(manager, this);
        const bg = Config.options.background;
        bg.activeWidgets = [
            { id: "clock", widgetId: "clock_expressive_card", lockBehavior: "hide",
              placementStrategy: "free", x: 2241, y: 1278, monitors: ["eDP-1"], scale: 1.3333,
              positions: { "eDP-1": { x: 2241, y: 1278, refWidth: 2560, refHeight: 1600 } } },
            { id: "lock", widgetId: "clock_cookie", lockBehavior: "lockOnly",
              placementStrategy: "free", x: 1160, y: 680 }
        ];
        const saved = JSON.stringify(bg.activeWidgets);
        if (data.configFirst)
            Config.ready = true;
        Persistent.ready = true;
        Config.ready = true;
        compare(JSON.stringify(bg.activeWidgets), saved);
        verify(Persistent.states.background.widgetsMigrated);
        compare(state.model.count, 2);
        compare(state.model.get(0).instanceId, "clock");
        compare(state.model.get(1).lockBehavior, "lockOnly");
        bg.activeWidgets = [...bg.activeWidgets, { id: "new", widgetId: "weather_card",
            placementStrategy: "free", x: 200, y: 200 }];
        compare(state.model.count, 3);
    }

    function test_legacyOnly() {
        Persistent.ready = true;
        Config.ready = true;
        const state = createTemporaryObject(manager, this);
        compare(state.model.count, 1);
        compare(state.model.get(0).widgetId, "media_circular");
    }

    function test_monitorFallback() {
        const bg = Config.options.background;
        const original = bg.widgets;
        const widget = { monitors: ["eDP-1"] };
        try {
            bg.widgets = { showOnlyOnSingleMonitor: true, targetMonitor: "unplugged" };
            compare(WidgetPlacement.singleMonitor, "test");
            verify(WidgetPlacement.showsOn(widget, "test"));
            verify(!WidgetPlacement.showsOn(widget, "eDP-1"));
            bg.widgets = { showOnlyOnSingleMonitor: true, targetMonitor: "eDP-1" };
            verify(WidgetPlacement.showsOn({ monitors: ["test"] }, "eDP-1"));
            verify(!WidgetPlacement.showsOn({ monitors: ["*"] }, "test"));
        } finally {
            bg.widgets = original;
        }
        verify(WidgetPlacement.showsOn(widget, "eDP-1"));
        verify(!WidgetPlacement.showsOn(widget, "test"));
    }

    function test_importedIds() {
        for (const [id, target] of [["end4_media_1x1", "media_cd"], ["end4_weather_1x1", "weather_card"],
                                    ["end4_resources_3x1", "resource_fill_cards"]]) {
            compare(WidgetsRegistry.getWidgetMetadata(id).widgetId, target);
            compare(WidgetsRegistry.getQmlPath(id), WidgetsRegistry.getQmlPath(target));
        }
        compare(WidgetsRegistry.getWidgetMetadata("unknown"), null);
    }

    function test_syncVersionTracksMonitorChanges() {
        Persistent.ready = true;
        Config.ready = true;
        const bg = Config.options.background;
        bg.activeWidgets = [
            { id: "clock", widgetId: "clock_cookie", lockBehavior: "hide",
              placementStrategy: "free", x: 100, y: 100, monitors: ["eDP-1"], scale: 1.0 }
        ];
        const state = createTemporaryObject(manager, this);
        const v1 = state.syncVersion;
        // Identical re-sync must not churn syncVersion.
        state.syncActiveWidgets();
        compare(state.syncVersion, v1);
        // Changing monitors (stored as a QML sequence wrapper inside list<var>) must bump syncVersion.
        bg.activeWidgets = [
            { id: "clock", widgetId: "clock_cookie", lockBehavior: "hide",
              placementStrategy: "free", x: 100, y: 100, monitors: ["test"], scale: 1.0 }
        ];
        verify(state.syncVersion > v1);
    }
}
