"""Contracts for the dashboard/service memory lifecycle optimizations."""

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class MemoryLifecycleContractTests(unittest.TestCase):
    def read(self, relative):
        return (ROOT / relative).read_text(encoding="utf-8")

    def test_resting_face_releases_glances_after_exit(self):
        source = self.read("modules/ii/dynamicIsland/styles/notch/NotchRestingFace.qml")
        for activity, slot in (("recording", "recordingSlot"), ("timer", "timerSlot"),
                               ("phoneMirror", "phoneMirrorSlot"), ("phoneLink", "phoneLinkSlot")):
            with self.subTest(activity=activity):
                self.assertNotIn(f'activityId: "{activity}"', source)
                slot_source = self.read(f"modules/ii/dynamicIsland/styles/notch/resting/Resting{activity[0].upper() + activity[1:]}Slot.qml")
                self.assertIn(
                    f'activityId: {slot}.present || {slot}.width > 0.5 ? {slot}.sideId : ""',
                    slot_source,
                )
        self.assertIn('model: face.slotModel', source)
        self.assertIn('resting/Resting', source)

    def test_notch_lazily_loads_overview_and_drops_idle_mask(self):
        source = self.read("modules/ii/dynamicIsland/styles/notch/NotchIsland.qml")
        self.assertNotIn("import qs.modules.ii.overview", source)
        self.assertNotIn("BarThemes {", source)
        for component in ("RealGnomeWindowPicker", "RealGnomeWorkspaceIndicator", "OverviewWidget"):
            self.assertIn(f'modules/ii/overview/{component}.qml', source)
        self.assertIn("root.restingFace && !root.expanded && notchContent.morphBlur <= 0.001", source)

    def test_bubble_delegates_follow_occupied_and_exiting_slots(self):
        source = self.read("modules/ii/dynamicIsland/styles/notch/NotchIsland.qml")
        self.assertNotIn("model: root.bubbleSlotCount", source)
        self.assertIn("model: root.bubbleDelegateModel", source)
        self.assertIn("(!bubble || bubble.progress <= 0.001)", source)
        self.assertIn("&& !hasOuterBubble", source)
        self.assertIn("root.bubbleAtSlot(slotNumber - 2)", source)

    def test_bubble_glances_are_loaded_by_url(self):
        source = self.read("modules/ii/dynamicIsland/bubble/AuxiliaryBubbleContent.qml")
        self.assertIn('glance.setSource(Qt.resolvedUrl("glances/" + file)', source)
        self.assertNotIn("sourceComponent:", source)
        self.assertNotIn("import qs.modules.ii.bar.widgets.media", source)
        self.assertEqual(len(list((ROOT / "modules/ii/dynamicIsland/bubble/glances").glob("*Glance.qml"))), 17)

    def test_media_art_decoding_is_bounded_and_quantizer_is_gated(self):
        source = self.read("modules/ii/dynamicIsland/widgets/FloatingNotchMedia.qml")
        self.assertIn("active: root.useDynamicColors", source)
        self.assertEqual(source.count("sourceSize: Qt.size(root.artDecodeSize, root.artDecodeSize)"), 1)
        art = self.read("modules/ii/dynamicIsland/widgets/NotchMediaArt.qml")
        self.assertEqual(art.count("sourceSize: Qt.size(host.artDecodeSize, host.artDecodeSize)"), 4)
        self.assertEqual(art.count("maskEnabled: true"), 1)
        self.assertIn('ctx.globalCompositeOperation = "destination-in"', art)
        self.assertEqual(source.count('Qt.resolvedUrl("NotchMediaArt.qml")'), 2)
        self.assertNotIn("Qt5Compat.GraphicalEffects", source)
        self.assertNotIn("OpacityMask", source)

    def test_optional_island_sources_respect_integration_configuration(self):
        source = self.read("modules/ii/dynamicIsland/core/sources/IslandSources.qml")
        self.assertIn("active: available && IslandPolicy.widgetEnabled(policyId)", source)
        self.assertIn("available: sources.phoneIntegrationEnabled", source)
        self.assertIn('String(Config.options?.bar?.sports?.teamFilter ?? "").trim() !== ""', source)
        self.assertIn("Config.options?.dictation?.enabled ?? false", source)
        self.assertIn("teleprompterLoader.item", source)
        core = self.read("modules/ii/dynamicIsland/core/sources/CoreSurfaceSources.qml")
        for activity in ("windowSwitcher", "askpass", "search", "wallpaper", "session", "colorPicker", "displayModes", "osd"):
            self.assertIn(f'{{id: "{activity}", condition:', core)
            self.assertIn(f"coreSources.states.{activity}", source)

    def test_search_uses_clipping_without_graphical_effects(self):
        source = self.read("modules/ii/overview/SearchWidget.qml")
        self.assertNotIn("Qt5Compat.GraphicalEffects", source)
        self.assertNotIn("OpacityMask", source)
        self.assertNotIn("import qs.services.ai.blocks", source)
        self.assertNotIn("import qs.services.ai\n", source)
        self.assertIn('Qt.resolvedUrl("SearchAiBridge.qml")', source)
        self.assertIn('resultRows/" + resultDelegate.rowFile', source)
        row = self.read("modules/ii/overview/resultRows/SettingResultCard.qml")
        self.assertIn("services/ai/blocks/AiSettingResultCard.qml", row)
        self.assertEqual(len(list((ROOT / "modules/ii/overview/resultRows").glob("*.qml"))), 6)

    def test_notifications_release_wrappers_and_pending_entries(self):
        source = self.read("services/Notifications.qml")
        self.assertIn("property bool _releasing: false", source)
        self.assertIn("function releaseNotificationObject(notifObject)", source)
        self.assertIn("notifObject.destroy();", source)
        self.assertIn("root._pendingNotifications = root._pendingNotifications.filter", source)
        self.assertIn("maximumHistoryEntries: 200", source)

    def test_sound_pool_unloads_after_playback_stops(self):
        source = self.read("services/SoundService.qml")
        self.assertIn("onPlaybackStateChanged: root._handlePlayerStateChanged(eventPlayer)", source)
        self.assertIn("MediaPlayer.PlayingState", source)
        self.assertIn("playersUnloadTimer.stop();", source)
        self.assertIn("playersLoader.active = false;", source)

    def test_todo_only_loads_selected_task_list(self):
        source = self.read("modules/common/dashboardWidgets/todo/TodoWidget.qml")
        swipe = source.split("SwipeView {", 1)[1].split("// + FAB", 1)[0]
        self.assertEqual(swipe.count("Loader {"), 2)
        self.assertEqual(swipe.count("active: root.selectedTab ==="), 2)
        self.assertNotIn("TaskList {\n                dense:", swipe)

    def test_ticktick_has_one_selected_provider_refresh_owner(self):
        ticktick = self.read("services/TickTickService.qml")
        todo = self.read("services/Todo.qml")
        self.assertIn('selectedProvider: Config.options?.todo?.provider === "ticktick"', ticktick)
        self.assertIn("running: root.available && root.selectedProvider", ticktick)
        self.assertIn('running: root.provider === "googleTasks" && root.connected', todo)
        self.assertIn("hasDatedOpenTasks", todo)
        self.assertIn("running: root.hasDatedOpenTasks", todo)

    def test_calendar_reuses_shared_day_index_and_bounds_details(self):
        widget = self.read("modules/common/dashboardWidgets/calendar/CalendarWidget.qml")
        service = self.read("services/CalendarService.qml")
        self.assertIn("CalendarService.eventsByDay", widget)
        self.assertIn("CalendarService.eventsForDay", widget)
        self.assertIn("maximumEventDetailsEntries: 8", service)
        self.assertIn("eventDetailsTtlMs: 15 * 60 * 1000", service)
        self.assertIn("function pruneEventDetails", service)

    def test_sports_has_idle_gate_empty_selection_and_byte_cap(self):
        source = self.read("services/SportsService.qml")
        self.assertIn("GlobalStates?.lockLookActive", source)
        self.assertIn("dock?.enableSportsWidget ?? false", source)
        self.assertIn('monitored !== undefined && monitored !== null', source)
        self.assertIn("maximumDetailsCacheBytes: 2 * 1024 * 1024", source)
        self.assertIn("function prunedDetailsCache(values)", source)
        self.assertIn("delete nextCache[id];", source)


if __name__ == "__main__":
    unittest.main()
