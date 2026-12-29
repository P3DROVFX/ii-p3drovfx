pragma ComponentBehavior: Bound

import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle
import qs.modules.common.quickToggles.androidStyle.neural

TestCase {
    id: test
    name: "NeuralDashboard"
    width: 960
    height: 610
    visible: true
    when: windowShown

    readonly property var designs: ["Clock", "Media", "Weather", "Timer", "Pomodoro", "Resources", "Sports", "Calendar", "Countdown"]
    Item {
        id: host
        anchors.fill: parent
        property int currentPage: 0
        property var editController: null
    }
    Component {
        id: delegate
        AndroidToggleDelegateChooser {
            index: 0
            baseCellWidth: 96
            baseCellHeight: 56
            spacing: 6
            gridColumns: 8
            panel: host
        }
    }

    function init() {
        GlobalStates.lastOpened = "";
        host.currentPage = 0;
        Translation.languageCode = "pt_BR";
        Appearance.reducedMotion = true;
        failOnWarning(/(Binding loop|ReferenceError|TypeError|Unable to assign|Cannot assign|Cannot read|not a function|is not defined|is not a type|unavailable|Cannot anchor)/);
    }
    function create(name, w = 3, h = 2) {
        const type = "neural" + name + "Widget";
        const loader = createTemporaryObject(delegate, host, { modelData: { id: type, type, sizeW: w, sizeH: h } });
        verify(loader !== null, name);
        compare(loader.status, Loader.Ready, name);
        verify(loader.item !== null, name);
        wait(0);
        return loader;
    }
    function click(item, name) {
        const target = findChild(item, name);
        verify(target && target.visible && target.enabled, name);
        mouseClick(target, target.width / 2, target.height / 2);
        wait(0);
    }
    function checkBounds(card, node, key) {
        if (!node.visible)
            return;
        if (node instanceof TileLabel || node instanceof TileAction || node instanceof NeuralPill) {
            const at = node.mapToItem(card, 0, 0);
            const ok = node.width >= 0 && node.height >= 0 && at.x >= -1 && at.y >= -1
                && at.x + node.width <= card.width + 1 && at.y + node.height <= card.height + 1;
            if (!ok)
                fail(key + " " + (node.text || node.label || node) + " " + at + " " + node.width + "x" + node.height);
        }
        for (let child of node.children)
            checkBounds(card, child, key);
    }
    function test_resize_data() {
        return designs.map(name => ({ tag: name, name }));
    }
    function test_resize(data) {
        const loader = create(data.name);
        const tile = loader.item;
        for (const cell of [96, 67.5]) {
            loader.baseCellWidth = cell;
            for (let h = 1; h <= 8; ++h) {
                for (let w = 1; w <= 8; ++w) {
                    const key = data.name + " " + w + "x" + h + " at " + cell;
                    loader.modelData = Object.assign({}, loader.modelData, {sizeW: w, sizeH: h});
                    verify(waitForPolish(test.Window.window));
                    compare(loader.item, tile, key);
                    compare(tile.surface.width, w * (cell + 6) - 6, key);
                    compare(tile.surface.height, h * 62 - 6, key);
                    compare(tile.card.width, tile.surface.width, key);
                    compare(tile.card.height, tile.surface.height, key);
                    checkBounds(tile.card, tile.card, key);
                }
            }
        }
    }
    function test_resize_between_cells_data() {
        return test_resize_data();
    }
    function test_resize_between_cells(data) {
        const loader = create(data.name);
        loader.editMode = true;
        const tile = loader.item;
        for (let i = 0; i < 48; ++i) {
            // Both drag axes are fractional until the edit controller snaps.
            loader.width = 67.5 + (i * 47 % 344);
            loader.height = 56.25 + (i * 23 % 235);
            verify(waitForPolish(test.Window.window));
            compare(tile.surface.width, loader.width);
            compare(tile.surface.height, loader.height);
            checkBounds(tile.card, tile.card, data.name + " " + loader.width + "x" + loader.height);
        }
    }
    function test_clock_and_edit_mode() {
        const loader = create("Clock", 1, 1);
        mouseClick(loader.item, 35, 24);
        compare(GlobalStates.lastOpened, "alarms");
        GlobalStates.lastOpened = "";
        loader.editMode = true;
        wait(0);
        verify(!loader.item.card.enabled);
        mouseClick(loader.item, 35, 24);
        compare(GlobalStates.lastOpened, "");
    }
    function test_calendar() {
        const tile = create("Calendar", 4, 4).item;
        compare(tile.selectedDate.getDate(), 28);
        compare(tile.events.length, 2); // all-day, future; past meeting is over
        const week = findChild(tile, "week");
        mouseClick(week, 2.5 * week.width / 7, week.height / 2);
        compare(tile.selectedDate.getDate(), 30);
        compare(tile.events[0].content, "Revisar projeto");
        click(tile, "nextWeek");
        compare(tile.selectedDate.getFullYear(), 2027);
        compare(tile.selectedDate.getDate(), 6);
        click(tile, "previousWeek");
        mouseClick(tile, 48, 48);
        compare(GlobalStates.lastOpened, "2026-12-30");
    }
    function test_resource_subscriptions() {
        const loader = create("Resources", 4, 2);
        const held = ResourceUsage.requests;
        compare(held.disk, 1);
        compare(held.history, 1);
        compare(held.gpu, 1);
        compare(held.swap, 0);
        ResourceUsage.gpuVendor = "unknown";
        compare(held.swap, 1);
        click(loader.item, "metric1");
        compare(GlobalStates.lastOpened, "mem");
        host.currentPage = 1;
        compare(held.gpu, 0);
        compare(held.swap, 0);
        compare(held.history, 0);
        host.currentPage = 0;
        compare(held.gpu, 1);
        loader.modelData = Object.assign({}, loader.modelData, {sizeW: 1, sizeH: 1});
        verify(waitForPolish(test.Window.window));
        compare(held.disk, 0);
        compare(held.gpu, 0);
        ResourceUsage.gpuVendor = "nvidia";
    }
    function test_sports() {
        const loader = create("Sports");
        compare(SportsService.subscribers, 1);
        compare(findChild(loader.item, "score").text, "2 – 1");
        click(loader.item, "nextGame");
        compare(findChild(loader.item, "score").text, "19:45");
        loader.visible = false;
        tryCompare(SportsService, "subscribers", 0);
        loader.visible = true;
        tryCompare(SportsService, "subscribers", 1);
        SportsService.apiEnabled = false;
        tryCompare(SportsService, "subscribers", 0);
        SportsService.gameIndex = 0;
        SportsService.apiEnabled = true;
    }
    function test_cancel_by_releasing_outside() {
        const tile = create("Timer").item;
        const button = findChild(tile, "toggle");
        const running = TimerService.stopwatchRunning;
        mousePress(button, button.width / 2, button.height / 2);
        mouseMove(button, button.width + 30, 0);
        mouseRelease(button, button.width + 30, 0);
        compare(TimerService.stopwatchRunning, running);
        mousePress(tile, 55, 20);
        mouseRelease(tile, tile.width + 10, 20);
        compare(GlobalStates.lastOpened, "");
    }
    function test_media() {
        const tile = create("Media", 4, 4).item;
        click(tile, "next");
        compare(MprisController.track, 1);
        click(tile, "previous");
        compare(MprisController.track, 0);
        const button = findChild(tile, "play");
        button.forceActiveFocus();
        keyClick(Qt.Key_Space);
        verify(!MprisController.isPlaying);
        click(tile, "play");
        verify(MprisController.isPlaying);
        const slider = findChild(tile, "seek");
        mouseClick(slider, slider.width * 0.75, slider.height / 2);
        verify(MprisController.position > MprisController.length * 0.65);
        const player = MprisController.activePlayer;
        MprisController.activePlayer = null;
        wait(0);
        click(tile, "play");
        compare(GlobalStates.lastOpened, "music");
        MprisController.activePlayer = player;
    }
    function test_weather() {
        const tile = create("Weather", 4, 4).item;
        mouseClick(tile, 55, 70);
        verify(tile.card.busy);
        mouseClick(tile, 55, 70);
        compare(Weather.refreshes, 1);
        Weather.refreshFailed("test");
        Weather.manualRefreshPending = false;
        verify(tile.card.failed);
        Weather.dataRefreshed();
        verify(!tile.card.failed);
        const weekday = findChild(tile, "weekday0");
        compare(weekday.text, Qt.locale("pt_BR").toString(new Date(2026, 11, 29), "ddd").replace(".", ""));
        const forecast = Weather.forecastData;
        Weather.forecastData = [];
        verify(!tile.ready);
        verify(!tile.temperature.includes("0"));
        Weather.forecastData = forecast;
    }
    function test_countdown() {
        const tile = create("Countdown", 2, 4).item;
        compare(tile.reading, "08:50");
        TimerService.countdownTick++;
        compare(tile.reading, "08:49");
        click(tile, "toggle");
        compare(TimerService.lastAction, "togglea");
        tile.selectedId = "b";
        click(tile, "secondary");
        compare(TimerService.lastAction, "b+60");
        const list = TimerService.countdowns;
        TimerService.countdowns = [{id: "a", notified: true}];
        click(tile, "toggle");
        compare(TimerService.lastAction, "draft");
        TimerService.draft = 0;
        click(tile, "toggle");
        compare(GlobalStates.lastOpened, "timer");
        TimerService.draft = 300;
        TimerService.countdowns = list;
        TimerService.countdownTick = 0;
    }
    function test_pomodoro() {
        const tile = create("Pomodoro", 1, 1).item;
        mouseClick(tile, 41, 27);
        verify(!TimerService.pomodoroRunning);
        tile.toggle();
        verify(TimerService.pomodoroRunning);
        tile.secondary();
        verify(tile.resting);
        TimerService.pomodoroBreak = false;
    }
    function test_stopwatch() {
        const tile = create("Timer").item;
        compare(tile.reading, "02:26");
        click(tile, "secondary");
        compare(TimerService.stopwatchLaps.length, 4);
        click(tile, "toggle");
        verify(!TimerService.stopwatchRunning);
        click(tile, "secondary");
        compare(TimerService.stopwatchTime, 0);
        compare(TimerService.stopwatchLaps.length, 0);
    }
}
