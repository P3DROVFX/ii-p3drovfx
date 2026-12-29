pragma ComponentBehavior: Bound

import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets
import qs.modules.settings.configs.widgets

TestCase {
    id: test
    name: "NeuralDesktop"
    width: 960
    height: 840
    visible: true
    when: windowShown

    readonly property var entries: WidgetsRegistry.allWidgets.filter(w => w.configPage === "widgets/DesktopNeuralWidgetConfig.qml")
    readonly property var backgroundScope: ({})

    Item {
        id: canvas
        anchors.fill: parent
        property bool isWidgetCanvas: true
        property bool editMode: false
        property bool draggingActive: false
        property real snapLineX: -1
        property real snapLineY: -1
        property real alignmentGridStep: 10
    }
    Component { id: loader; Loader {} }
    Component {
        id: settings
        DesktopNeuralWidgetConfig { width: 420 }
    }

    function init() {
        failOnWarning(/(Binding loop|Error|Unable to assign|Cannot assign|Cannot read|not a function|is not defined|is not a type|unavailable|Cannot anchor)/);
        GlobalStates.lastOpened = "";
        Translation.languageCode = "pt_BR";
    }

    function cleanup() {
        canvas.editMode = false;
        GlobalStates.screenLocked = false;
        Appearance.reducedMotion = true;
    }

    function load(id, preview = false) {
        const meta = WidgetsRegistry.getWidgetMetadata(id);
        verify(meta !== null, id);
        const host = createTemporaryObject(loader, canvas);
        // The canvas passes widgetInstance after loading. The settings grid
        // instead assigns isPreview and styleOverride, with no instance.
        host.source = meta.qmlPath;
        compare(host.status, Loader.Ready, id);
        if (preview) {
            host.item.isPreview = true;
            host.item.styleOverride = meta.styleOverride || "";
        } else {
            host.item.widgetInstance = { id: id + "_test", widgetId: id, x: 0, y: 0, scale: 1 };
        }
        wait(0);
        return host.item;
    }

    function press(item, name) {
        const button = findChild(item, name);
        verify(button && button.visible && button.enabled, name);
        mouseClick(button, button.width / 2, button.height / 2);
        wait(0);
    }

    function test_registry() {
        compare(entries.length, 18);
        compare(new Set(entries.map(w => w.widgetId)).size, 18);
        for (const name of ["clock", "media", "weather", "timer", "pomodoro", "resources", "sports", "calendar", "countdown"]) {
            const id = "neural_dashboard_" + name;
            compare(WidgetsRegistry.getStyleOverride(id), id);
        }
    }

    function test_layout_data() {
        const rows = [];
        for (const entry of entries) {
            const layouts = entry.tileType ? ["1x1", "2x1", "1x2"] : [entry.name];
            for (const layout of layouts)
                rows.push({tag: entry.widgetId + "_" + layout, entry, layout});
        }
        return rows;
    }
    function test_layout(data) {
        const id = data.entry.widgetId;
        const widget = load(id);
        const preview = load(id, true);
        const options = Config.options.background.widgets[id];
        if (data.entry.tileType)
            options.layout = data.layout;
        const width = data.layout.includes("2x1") ? 492 : 240;
        const height = data.layout.includes("1x2") ? 492 : 240;
        verify(options.showBackground);
        for (const item of [widget, preview]) {
            compare(item.configEntryName, id);
            verify(item._usesWidgetSizeKey);
            compare(item.implicitWidth, width);
            compare(item.implicitHeight, height);
            if (data.entry.tileType) {
                verify(item.tile !== null);
                compare(item.tile.buttonData.type, data.entry.tileType);
                compare(item.tile.polling, !item.isPreview);
                compare(item.tile.surfaceColor.a, 0);
                compare(item.tile.card.width, width);
                compare(item.tile.card.height, height);
            }
        }
        const card = data.entry.tileType ? widget.tile.card : widget.neuralCard;
        verify(card.colSurface.a > 0);
        options.showBackground = false;
        compare(card.colSurface.a, 0);
        verify(card.visible);
        options.showBackground = true;
        verify(card.colSurface.a > 0);
        for (const percent of [50, 130, 200, 100]) {
            options.widgetSize = percent;
            fuzzyCompare(widget.implicitWidth, width * percent / 100, 0.01);
            fuzzyCompare(widget.implicitHeight, height * percent / 100, 0.01);
        }
        widget.paused = true;
        if (data.entry.tileType) {
            verify(!widget.tile.polling);
            options.layout = "1x1";
        }
        mouseClick(preview, 60, 40);
        compare(GlobalStates.lastOpened, "");
    }
    function test_settings_switches() {
        const page = createTemporaryObject(settings, test, { desktopWidgetId: "neural_water_tide" });
        verify(page !== null);
        const toggle = findChild(page, "showBackground");
        const preview = findChild(page, "neuralPreview");
        const ids = entries.map(entry => entry.widgetId);
        for (const id of ids) {
            page.desktopWidgetId = id;
            wait(0);
            compare(page.metadata.widgetId, id);
            compare(preview.item.configEntryName, id);
            verify(preview.item.isPreview);
            verify(toggle.checked);
            toggle.clicked();
            compare(Config.widgets[id].showBackground, false);
        }
        for (const id of ids) {
            page.desktopWidgetId = id;
            wait(0);
            verify(!toggle.checked);
            toggle.clicked();
            compare(Config.widgets[id].showBackground, true);
        }
    }
    function test_almanac() {
        const calendar = load("neural_calendar_month");
        compare(calendar.events.length, 3);
        press(calendar, "nextMonth");
        compare(calendar.selectedDate.getFullYear(), 2027);
        compare(calendar.selectedDate.getMonth(), 0);
        calendar.selection = new Date(2028, 0, 31);
        press(calendar, "nextMonth");
        compare(calendar.selectedDate.getDate(), 29);
        compare(calendar.selectedDate.getMonth(), 1);
        press(calendar, "today");
        compare(calendar.selectedDate.getDate(), 28);
        // Monday first. Dec 30 is in the third column of the fifth row.
        mouseClick(calendar, 90, 306);
        compare(calendar.selectedDate.getDate(), 30);
        compare(calendar.events.length, 1);
        mouseClick(calendar, 100, 405);
        compare(GlobalStates.lastOpened, "2026-12-30");
    }

    function test_year() {
        const year = load("neural_date_year");
        mouseClick(year, 26, 175);
        compare(GlobalStates.lastOpened, "2026-01-01");
        mouseClick(year, 213, 174);
        compare(GlobalStates.lastOpened, "2026-12-28");
    }

    function test_water() {
        const tide = load("neural_water_tide");
        const petals = load("neural_water_petals");
        petals.parent.x = 300;
        const initial = WaterReminderService.glassesDrunk;
        press(tide, "addGlass");
        compare(petals.glasses, initial + 1);
        compare(petals.week[6].glasses, initial + 1);
        press(petals, "removeGlass");
        compare(tide.glasses, initial);
        for (const goal of [1, 8, 12]) {
            Config.widgets.water_reminder.dailyGoal = goal;
            WaterReminderService.glassesDrunk = goal;
            press(petals, "addGlass");
            compare(tide.glasses, goal + 1);
            compare(tide.progress, 1);
            WaterReminderService.glassesDrunk = 0;
            compare(tide.progress, 0);
            verify(!findChild(petals, "removeGlass").enabled);
        }
        Config.widgets.water_reminder.dailyGoal = 8;
        WaterReminderService.glassesDrunk = initial;
    }

    function test_devices() {
        const levels = load("neural_devices_levels");
        const radio = load("neural_bluetooth_wave");
        radio.parent.x = 280;
        compare(levels.device.level, 74);
        press(levels, "cycleBattery");
        compare(levels.device.level, 65);
        compare(radio.parts.length, 3);
        press(radio, "cycleBluetooth");
        compare(radio.battery.aggregate, 42);
        press(radio, "cycleBluetooth");
        compare(radio.battery.aggregate, null);
        Battery.available = false;
        const phone = KdeConnectService.activeDevice;
        KdeConnectService.activeDevice = null;
        BluetoothStatus.enabled = false;
        compare(levels.device, null);
        compare(radio.device, null);
        compare(radio.status, Translation.tr("Bluetooth is off"));
        press(radio, "connectDevices");
        verify(BluetoothStatus.enabled);
        BluetoothStatus.available = false;
        compare(radio.status, Translation.tr("No Bluetooth adapter"));
        BluetoothStatus.available = true;
        Battery.available = true;
        KdeConnectService.activeDevice = phone;
    }

    function test_search() {
        const search = load("neural_search");
        mouseClick(search, 205, 49);
        compare(GlobalStates.lastOpened, "search");
        press(search, "shortcut1");
        compare(GlobalStates.lastOpened, "clipboard");
        search.options.shortcut1 = "files";
        press(search, "shortcut1");
        compare(GlobalStates.lastOpened, "fileBrowser");
        search.options.shortcut1 = "clipboard";
    }

    function test_drag_and_edit() {
        const clock = load("neural_dashboard_clock");
        clock.options.layout = "2x1";
        tryCompare(clock, "entryDone", true);
        mouseDrag(clock, 115, 100, 65, 30, Qt.LeftButton);
        verify(clock.x > 40);
        compare(GlobalStates.lastOpened, "");
        wait(0);
        mouseClick(clock, 115, 100);
        compare(GlobalStates.lastOpened, "alarms");
        GlobalStates.lastOpened = "";
        canvas.editMode = true;
        mouseClick(clock, 115, 100);
        compare(GlobalStates.lastOpened, "");
        canvas.editMode = false;
        clock.lockBehavior = "keep";
        GlobalStates.screenLocked = true;
        mouseClick(clock, 115, 100);
        compare(GlobalStates.lastOpened, "");
    }

    function test_dashboard_controls() {
        const media = load("neural_dashboard_media");
        media.options.layout = "2x1";
        const playing = MprisController.isPlaying;
        press(media, "play");
        compare(MprisController.isPlaying, !playing);
        press(media, "play");
        compare(MprisController.isPlaying, playing);
        canvas.editMode = true;
        verify(!findChild(media, "play").enabled);
        canvas.editMode = false;
        media.options.layout = "1x1";
        const preview = load("neural_dashboard_media", true);
        press(preview, "play");
        compare(MprisController.isPlaying, playing);
    }

    function test_pause() {
        const resources = load("neural_dashboard_resources");
        resources.options.layout = "2x1";
        const sports = load("neural_dashboard_sports");
        sports.options.layout = "1x2";
        load("neural_dashboard_sports", true);
        load("neural_dashboard_resources", true);
        compare(ResourceUsage.requests.history, 1);
        compare(SportsService.subscribers, 1);
        resources.paused = true;
        sports.paused = true;
        tryCompare(SportsService, "subscribers", 0);
        compare(ResourceUsage.requests.history, 0);
    }
}
