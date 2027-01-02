#!/usr/bin/env python3
"""Contract tests for notifications and quick toggles widgets in game mode overlay."""

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


def read(rel_path: str) -> str:
    return (ROOT / rel_path).read_text(encoding="utf-8")


class GameModeOverlayWidgetsContractTests(unittest.TestCase):
    def setUp(self):
        self.config_qml = read("modules/common/Config.qml")
        self.persistent_qml = read("modules/common/Persistent.qml")
        self.context_qml = read("modules/ii/overlay/OverlayContext.qml")
        self.chooser_qml = read("modules/ii/overlay/OverlayWidgetDelegateChooser.qml")
        self.game_mode_qml = read("gameMode.qml")
        self.notif_overlay_qml = read("modules/ii/overlay/notifications/NotificationsOverlay.qml")
        self.notif_content_qml = read("modules/ii/overlay/notifications/NotificationsContent.qml")
        self.toggles_overlay_qml = read("modules/ii/overlay/quickToggles/QuickTogglesOverlay.qml")
        self.toggles_content_qml = read("modules/ii/overlay/quickToggles/QuickTogglesContent.qml")

    def test_widgets_are_registered_in_overlay_context_and_delegate_chooser(self):
        self.assertIn('"notifications": "notifications"', self.context_qml)
        self.assertIn('"quickToggles": "tune"', self.context_qml)
        self.assertIn("import qs.modules.ii.overlay.notifications", self.chooser_qml)
        self.assertIn("import qs.modules.ii.overlay.quickToggles", self.chooser_qml)
        self.assertIn('DelegateChoice { roleValue: "notifications"; NotificationsOverlay {} }', self.chooser_qml)
        self.assertIn('DelegateChoice { roleValue: "quickToggles"; QuickTogglesOverlay {} }', self.chooser_qml)

    def test_widgets_are_disabled_by_default(self):
        overlay_section = self.config_qml.split("property JsonObject overlay: JsonObject {", 1)[1]
        buttons_match = re.search(r"property list<string> buttons:\s*\[([^\]]*)\]", overlay_section)
        self.assertIsNotNone(buttons_match)
        default_buttons = buttons_match.group(1)
        self.assertNotIn('"notifications"', default_buttons)
        self.assertNotIn('"quickToggles"', default_buttons)

        persistent_overlay = self.persistent_qml.split("property JsonObject overlay: JsonObject {", 1)[1]
        open_match = re.search(r"property list<string> open:\s*\[([^\]]*)\]", persistent_overlay)
        self.assertIsNotNone(open_match)
        default_open = open_match.group(1)
        self.assertNotIn('"notifications"', default_open)
        self.assertNotIn('"quickToggles"', default_open)

    def test_persistent_states_exist_and_start_unpinned(self):
        for widget_id in ("notifications", "quickToggles"):
            match = re.search(
                rf"property JsonObject {widget_id}: JsonObject \{{([^}}]*)\}}",
                self.persistent_qml,
                re.S,
            )
            self.assertIsNotNone(match, f"Missing Persistent.states.overlay.{widget_id}")
            block = match.group(1)
            self.assertIn("property bool pinned: false", block)
            self.assertIn("property bool clickthrough: false", block)
            self.assertIn("property real width:", block)
            self.assertIn("property real height:", block)

    def test_notifications_widget_reuses_dashboard_notification_list_lazily(self):
        self.assertIn("StyledOverlayWidget", self.notif_overlay_qml)
        self.assertIn('Qt.resolvedUrl("NotificationsContent.qml")', self.notif_overlay_qml)
        self.assertIn("dragLocked: !root.dragging && contentHover.hovered", self.notif_overlay_qml)
        self.assertIn("import qs.modules.common.notifications", self.notif_content_qml)
        self.assertIn("NotificationList {", self.notif_content_qml)

    def test_quick_toggles_widget_reuses_user_dashboard_toggles_without_edit_mode(self):
        self.assertIn("StyledOverlayWidget", self.toggles_overlay_qml)
        self.assertIn('Qt.resolvedUrl("QuickTogglesContent.qml")', self.toggles_overlay_qml)
        self.assertIn("dragLocked: !root.dragging && contentHover.hovered", self.toggles_overlay_qml)

        self.assertIn("import qs.modules.common.quickToggles", self.toggles_content_qml)
        self.assertIn("ClassicQuickPanel {", self.toggles_content_qml)
        self.assertIn("AndroidQuickPanel {", self.toggles_content_qml)
        # Both panel styles must render only the user's already-configured dashboard toggles.
        self.assertEqual(self.toggles_content_qml.count("editMode: false"), 2)
        self.assertNotIn("layoutOverride", self.toggles_content_qml)

    def test_quick_toggles_widget_hosts_dialogs_in_page_mode_and_tracks_scan_counts(self):
        self.assertIn("pageMode: true", self.toggles_content_qml)
        self.assertIn("closeOwningSidebarOnDetails = false", self.toggles_content_qml)
        self.assertIn("GlobalStates.adjustDashboardWifiDialogOpenCount", self.toggles_content_qml)
        self.assertIn("GlobalStates.adjustDashboardBluetoothDialogOpenCount", self.toggles_content_qml)
        for signal_handler in (
            "onOpenWifiDialog",
            "onOpenBluetoothDialog",
            "onOpenAudioOutputDialog",
            "onOpenAudioInputDialog",
            "onOpenNightLightDialog",
            "onOpenDarkModeDialog",
            "onOpenVpnDialog",
            "onOpenTailscaleDialog",
            "onOpenEasyEffectsDialog",
            "onOpenSmartDevicesDialog",
            "onOpenTrayDialog",
        ):
            self.assertIn(signal_handler, self.toggles_content_qml)

    def test_game_mode_only_starts_notifications_service_when_enabled(self):
        self.assertIn('(Config.options.overlay.buttons ?? []).includes("notifications")', self.game_mode_qml)
        self.assertIn("if (root.notificationsOverlayEnabled)", self.game_mode_qml)
        self.assertIn("Notifications.list;", self.game_mode_qml)


if __name__ == "__main__":
    unittest.main()
