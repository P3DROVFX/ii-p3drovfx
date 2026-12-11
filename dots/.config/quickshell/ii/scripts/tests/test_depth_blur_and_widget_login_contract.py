#!/usr/bin/env python3
"""Contract tests for depth-cutout widget blur preservation and login/unlock widget animations."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
DEPTH_CUTOUT = (ROOT / "modules/ii/background/depth/DepthCutoutLayer.qml").read_text(encoding="utf-8")
DEPTH_COPY = (ROOT / "modules/ii/background/depth/DepthWallpaperCopy.qml").read_text(encoding="utf-8")
DEPTH_COPY_SHADER = (ROOT / "modules/ii/background/shaders/depthWallpaperCopyMask.frag").read_text(encoding="utf-8")
DEPTH_COPY_QSB = ROOT / "modules/ii/background/shaders/depthWallpaperCopyMask.frag.qsb"
BG_WIDGETS_WINDOW = (ROOT / "modules/ii/background/BackgroundWidgetsWindow.qml").read_text(encoding="utf-8")
WIDGET_DELEGATE = (ROOT / "modules/ii/background/widgets/WidgetDelegate.qml").read_text(encoding="utf-8")
ABSTRACT_WIDGET = (ROOT / "modules/ii/background/widgets/AbstractBackgroundWidget.qml").read_text(encoding="utf-8")
WIDGET_STATE_MANAGER = (ROOT / "modules/ii/background/widgets/WidgetStateManager.qml").read_text(encoding="utf-8")


class DepthBlurAndWidgetLoginContractTests(unittest.TestCase):
    def test_depth_cutout_keeps_copy_motion_fade_overview_fade_and_zero_visibility(self):
        # Must NOT remove DepthWallpaperCopy, motionFade, or (1 - root.overviewProgress).
        self.assertIn("sourceComponent: DepthWallpaperCopy {", BG_WIDGETS_WINDOW)
        self.assertIn("property real motionFade:", DEPTH_CUTOUT)
        self.assertIn("* (1 - root.overviewProgress)", DEPTH_CUTOUT)
        self.assertIn("* (1 - root.motionFade)", DEPTH_CUTOUT)
        # Must NOT clamp DepthCutoutLayer opacity to >= 0.004 (which leaves it permanently visible).
        self.assertNotIn("0.004", DEPTH_CUTOUT)
        self.assertIn("visible: opacity > 0.001 && root.shownCutout !== null && root.plane !== null", DEPTH_CUTOUT)

    def test_depth_copy_masks_translucent_widgets_while_keeping_subject_in_front_on_parallax(self):
        # Parallax workspace switch keeps copyAllowed true (so subject stays in front)
        # while punching transparent holes in DepthWallpaperCopy behind blurred widgets.
        self.assertNotIn("!root.compositorBlurOnWidgets", DEPTH_CUTOUT)
        self.assertIn("readonly property bool compositorBlurOnWidgets:", DEPTH_CUTOUT)
        self.assertIn("readonly property real copyHoleThreshold:", DEPTH_CUTOUT)
        self.assertIn("readonly property ShaderEffectSource widgetMaskTexture: maskTexture", DEPTH_CUTOUT)
        self.assertIn("maskSource: depthCutoutLoader.item?.widgetMaskTexture ?? null", BG_WIDGETS_WINDOW)
        self.assertIn("holeThreshold: depthCutoutLoader.item?.copyHoleThreshold ?? 0.02", BG_WIDGETS_WINDOW)
        self.assertIn("holeMaskActive: (depthCutoutLoader.item?.compositorBlurOnWidgets ?? false)", BG_WIDGETS_WINDOW)
        self.assertIn("depthWallpaperCopyMask.frag.qsb", DEPTH_COPY)
        self.assertIn("1.0 - step(holeThreshold, maskAlpha)", DEPTH_COPY_SHADER)
        self.assertTrue(DEPTH_COPY_QSB.exists() and DEPTH_COPY_QSB.stat().st_size > 0)

    def test_depth_cutout_forbids_copy_during_overview_and_settle_tail(self):
        self.assertIn("root.scrollingOverviewProgress", DEPTH_CUTOUT)
        self.assertIn("root.overviewActive", DEPTH_CUTOUT)
        self.assertIn("property bool motionCopyEligible: false", DEPTH_CUTOUT)
        self.assertIn("&& !root.overviewActive", DEPTH_CUTOUT)

    def test_widget_delegate_preserves_lock_layout_and_animates_shown_separately(self):
        # Must NOT replace lockLayout with lockLookHere (breaks lockOnly/hide unlock choreography).
        self.assertIn("readonly property bool lockLayout: delegateRoot.lockAnimationActive || delegateRoot.editLockHere", WIDGET_DELEGATE)
        # Must animate `shown` independently so `hide`/`lockOnly` fade smoothly without double-animating lifecycleOpacity.
        self.assertIn("property real _shownOpacity: widgetLoader.shown ? 1 : 0", WIDGET_DELEGATE)
        self.assertIn("Behavior on _shownOpacity {", WIDGET_DELEGATE)
        self.assertIn("return widgetLoader._shownOpacity", WIDGET_DELEGATE)
        self.assertIn("widgetLoader.item.lifecycleOpacity", WIDGET_DELEGATE)

    def test_login_entry_waits_for_first_frame_settled_panels_and_shown(self):
        self.assertIn("property bool widgetsEntryReady: false", BG_WIDGETS_WINDOW)
        self.assertIn("surfaceReady: bgWidgetsWindow.widgetsEntryReady", BG_WIDGETS_WINDOW)
        self.assertIn('"entryReady": Qt.binding(() => delegateRoot.surfaceReady && widgetLoader.shown)', WIDGET_DELEGATE)
        self.assertIn("property bool entryReady: true", ABSTRACT_WIDGET)
        self.assertIn("running: !root.isPreview && !root.entryDone && root.entryReady && !GlobalStates.presetHoldMotion", ABSTRACT_WIDGET)
        self.assertIn("if (GlobalStates.presetHoldMotion || !PanelSchedule.idle)", WIDGET_STATE_MANAGER)


if __name__ == "__main__":
    unittest.main()
