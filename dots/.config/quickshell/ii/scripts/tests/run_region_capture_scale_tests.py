#!/usr/bin/env python3
"""Regression suite for RegionSelection capture scaling across scale < 1, = 1 and > 1.

Runs:
  1. Offscreen Qt6 QML tests (tests/regionSelector/tst_RegionCaptureScale.qml) against
     the real RegionFunctions.qml, ScreenshotAction.qml and ScreenshotOverlayContent.qml
     with synthetic PPM captures matching DP-1 (2560x1440), DP-2 (2049x1152 @ scale 0.6666667)
     and rotated DP-2 (1152x2049).
  2. Contract checks on RegionSelection.qml covering quick capture (snip), inline editor
     (finalizeScreenshot, grabAnnotated, blurCanvas pixelate), content region detection
     (find-regions-venv.sh) and global-logical recording geometry.
  3. End-to-end ImageMagick crop verification ensuring the cropped PNG pixels match the
     exact quadrant selected on DP-2 (scale < 1), DP-1 (scale = 1.0) and HiDPI (scale = 1.25).
"""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
REGION_SELECTION_PATH = ROOT / "modules/ii/regionSelector/RegionSelection.qml"
REGION_FUNCTIONS_PATH = ROOT / "modules/ii/regionSelector/RegionFunctions.qml"
SCREENSHOT_ACTION_PATH = ROOT / "modules/common/utils/ScreenshotAction.qml"
OVERLAY_CONTENT_PATH = ROOT / "modules/ii/screenshotOverlay/ScreenshotOverlayContent.qml"
QML_TEST_PATH = ROOT / "tests/regionSelector/tst_RegionCaptureScale.qml"


def write_quadrant_ppm(path: Path, width: int, height: int) -> None:
    """Write a fast raw PPM with 4 distinct quadrant colors:
    TL = red (255,0,0), TR = green (0,255,0), BL = blue (0,0,255), BR = yellow (255,255,0).
    """
    half_w = width // 2
    half_h = height // 2
    right_w = width - half_w
    bottom_h = height - half_h
    top_row = bytes([255, 0, 0]) * half_w + bytes([0, 255, 0]) * right_w
    bot_row = bytes([0, 0, 255]) * half_w + bytes([255, 255, 0]) * right_w
    with path.open("wb") as fh:
        fh.write(f"P6\n{width} {height}\n255\n".encode("ascii"))
        fh.write(top_row * half_h)
        fh.write(bot_row * bottom_h)


def find_qmltestrunner() -> str:
    runner = (
        shutil.which("qmltestrunner6")
        or next(
            (
                str(p)
                for p in (
                    Path("/usr/lib64/qt6/bin/qmltestrunner"),
                    Path("/usr/lib/qt6/bin/qmltestrunner"),
                )
                if p.exists()
            ),
            None,
        )
        or shutil.which("qmltestrunner")
    )
    if not runner:
        raise RuntimeError("Qt 6 qmltestrunner is required")
    return runner


class RegionCaptureScaleTests(unittest.TestCase):
    def test_region_selection_contracts(self):
        src = REGION_SELECTION_PATH.read_text()

        # captureScale must come from freezeFrame (always loaded before mapping),
        # never from an inlineEditorActive-gated captureProbe.
        self.assertNotIn("id: captureProbe", src)
        self.assertIn("RegionFunctions.computeCaptureScale(freezeFrame.implicitWidth, root.screen.width, root.monitorScale)", src)
        self.assertIn("RegionFunctions.computeCaptureScale(freezeFrame.implicitHeight, root.screen.height, root.monitorScale)", src)

        # Quick capture (snip) and unannotated inline-editor copy/save must both
        # map through mapToCaptureRect rather than multiplying by root.monitorScale.
        self.assertNotIn("* root.monitorScale", src)

        snip_body = src.split("function snip()", 1)[1].split("Process {\n        id: snipProc", 1)[0]
        self.assertIn("const captureRect = root.mapToCaptureRect(rx, ry, rw, rh);", snip_body)
        self.assertIn("ScreenshotAction.getCommand(captureRect.x", snip_body)
        self.assertIn("GlobalStates.screenshotOverlayRegionX = captureRect.x;", snip_body)
        self.assertIn("GlobalStates.screenshotOverlayRegionW = captureRect.width;", snip_body)
        # Recording stays in global logical coordinates.
        self.assertIn("x: rx + root.monitorOffsetX", snip_body)
        self.assertIn("y: ry + root.monitorOffsetY", snip_body)

        finalize_body = src.split("function finalizeScreenshot(saveToFile)", 1)[1].split("function finalizeScreenshotAs()", 1)[0]
        self.assertIn("const captureRect = root.mapToCaptureRect(root.editorRegionX, root.editorRegionY, root.editorRegionW, root.editorRegionH);", finalize_body)
        self.assertIn("ScreenshotAction.getCommand(captureRect.x", finalize_body)
        self.assertIn("GlobalStates.screenshotOverlayRegionX = captureRect.x;", finalize_body)

        # Inline editor pixelate tool samples native pixels from editorImage.
        self.assertIn("var captureRect = root.mapToCaptureRect(root.editorRegionX, root.editorRegionY, width, height);", src)
        self.assertIn("smallCtx.drawImage(editorImage, captureRect.x, captureRect.y, captureRect.width, captureRect.height", src)

        # freezeFrame must load before imageDetectionProcess starts so captureScaleX/Y are ready,
        # and find-regions output must be mapped back to logical coordinates.
        prep_body = src.split("function tryFinishPreparation()", 1)[1].split("onCaptureReadyChanged:", 1)[0]
        self.assertLess(prep_body.index("freezeFrame.source ="), prep_body.index("imageDetectionProcess.running = true"))
        self.assertIn("root.screen.width * root.captureScaleX * root.falsePositivePreventionRatio", src)
        self.assertIn("RegionFunctions.mapCaptureRegionsToLogical(JSON.parse(imageDimensionCollector.text), root.captureScaleX, root.captureScaleY)", src)

    def test_qml_region_capture_scale_suite(self):
        runner = find_qmltestrunner()
        with tempfile.TemporaryDirectory(prefix="ii-region-capture-scale-") as directory:
            tmp = Path(directory)
            dp1_ppm = tmp / "dp1.ppm"
            dp2_ppm = tmp / "dp2.ppm"
            rot_ppm = tmp / "rot.ppm"
            write_quadrant_ppm(dp1_ppm, 2560, 1440)
            write_quadrant_ppm(dp2_ppm, 2049, 1152)
            write_quadrant_ppm(rot_ppm, 1152, 2049)

            def module(name, files):
                path = tmp / name.replace(".", "/")
                path.mkdir(parents=True, exist_ok=True)
                entries = ["module " + name]
                for filename, body in files.items():
                    (path / (filename + ".qml")).write_text(body)
                    entries.append(("singleton " if "pragma Singleton" in body else "") + filename + " 1.0 " + filename + ".qml")
                (path / "qmldir").write_text("\n".join(entries) + "\n")

            def singleton(body, imports=("QtQuick",)):
                lines = ["pragma Singleton"] + ["import " + imp for imp in imports]
                return "\n".join(lines) + "\nQtObject {\n" + body + "\n}\n"

            module(
                "Harness",
                {
                    "Harness": singleton(
                        f"""property var execs: []
property var started: []
property var shares: []
property var sounds: []
readonly property string dp1ImagePath: "{dp1_ppm}"
readonly property string dp2ImagePath: "{dp2_ppm}"
readonly property string rotatedImagePath: "{rot_ppm}"
function reset() {{
    execs = []
    started = []
    shares = []
    sounds = []
}}"""
                    )
                },
            )

            module(
                "Quickshell",
                {
                    "Quickshell": singleton("function execDetached(command) { Harness.execs.push(command) }", ("QtQuick", "Harness")),
                    "Singleton": "import QtQuick\nQtObject {}\n",
                    "Region": "import QtQuick\nQtObject {\n    property real x: 0\n    property real y: 0\n    property real width: 0\n    property real height: 0\n    default property list<QtObject> regions\n}\n",
                },
            )
            module(
                "Quickshell.Io",
                {
                    "Process": """import QtQuick
import Harness
QtObject {
    id: proc
    property var command: []
    property bool running: false
    signal exited(int exitCode, int exitStatus)
    onRunningChanged: { if (running) Harness.started.push(proc) }
    function finish(code) { running = false; exited(code, 0) }
}"""
                },
            )
            module("Quickshell.Widgets", {"ClippingRectangle": "import QtQuick\nRectangle {}\n"})

            module(
                "qs",
                {
                    "GlobalStates": singleton(
                        """property bool screenshotOverlayOpen: true
property string screenshotOverlayImagePath: ""
property string screenshotOverlayMonitor: ""
property real screenshotOverlayRegionX: 0
property real screenshotOverlayRegionY: 0
property real screenshotOverlayRegionW: 0
property real screenshotOverlayRegionH: 0"""
                    )
                },
            )

            timing = "({duration: 1, type: Easing.OutCubic, bezierCurve: [0.2, 0, 0, 1, 1, 1]})"
            module(
                "qs.modules.common",
                {
                    "Appearance": singleton(
                        f"""property var colors: ({{colLayer0: "#1e1e1e", colPrimary: "#b0a0ff", colPrimaryContainer: "#3d3560", colPrimaryContainerHover: "#4a4170", colPrimaryContainerActive: "#2f2950", colOnPrimaryContainer: "#eeeaff", colErrorContainer: "#5c1d1d", colErrorContainerHover: "#6e2a2a", colErrorContainerActive: "#4a1515", colOnErrorContainer: "#ffdad6"}})
property var rounding: ({{scale: 1, small: 8, normal: 17, large: 24, full: 9999}})
property var font: ({{pixelSize: ({{normal: 14}})}})
property real animMultiplier: 1
readonly property var timing: {timing}
property var animation: ({{
    elementMove: timing,
    elementMoveEnter: timing,
    elementMoveExit: timing,
    elementMoveFast: ({{numberAnimation: numberAnim, colorAnimation: colorAnim}})
}})
property Component numberAnim: Component {{ NumberAnimation {{ duration: 1 }} }}
property Component colorAnim: Component {{ ColorAnimation {{ duration: 1 }} }}"""
                    ),
                    "Config": singleton(
                        """property var options: ({
    search: ({ imageSearch: ({ imageSearchEngineBaseUrl: "https://lens.google.com/uploadbyurl?url=" }) }),
    regionSelector: ({ enableOverlay: true, copyNotification: false, annotation: ({ useSatty: false }) }),
    screenSnip: ({ savePath: "" })
})"""
                    ),
                    "Directories": singleton(
                        f"""property string home: "/home/test"
property string phoneShare: "/home/test/.cache/quickshell/phone-share"
property string scriptPath: "{ROOT}/scripts"
property string recordScriptPath: "{ROOT}/scripts/videos/record.sh" """
                    ),
                },
            )
            module(
                "qs.modules.common.functions",
                {
                    "ColorUtils": singleton("function transparentize(color, amount) { return color }"),
                    "FileUtils": singleton('function trimFileProtocol(s) { return String(s).replace(/^file:\\/\\//, "") }'),
                    "StringUtils": singleton("function shellSingleQuoteEscape(s) { return String(s).replace(/'/g, \"'\\\\''\") }"),
                },
            )
            module(
                "qs.modules.common.widgets",
                {
                    "MaterialSymbol": "import QtQuick\nText {\n    property real iconSize: 16\n    property real fill: 0\n}\n",
                    "StyledText": "import QtQuick\nText {}\n",
                },
            )
            module(
                "qs.services",
                {
                    "KdeConnectService": singleton(
                        """property bool serviceEnabled: true
property bool activeReachable: true
property var activeDevice: ({})
property string activeDeviceId: ""
property string activeDeviceDisplayName: ""
function shareUrl(devId, url) { Harness.shares.push({devId: devId, url: url}) }""",
                        ("QtQuick", "Harness"),
                    ),
                    "IiLinkService": singleton(
                        """property bool canSaveShotToPhone: false
property string shotPhoneName: ""
function saveShotToPhone(path, region) {}"""
                    ),
                    "SoundService": singleton(
                        "function playEvent(ev, list) { Harness.sounds.push(ev) }",
                        ("QtQuick", "Harness"),
                    ),
                    "Translation": singleton("function tr(text) { return text }"),
                    "Cliphist": singleton("property var entries: []\nfunction deleteEntry(entry) {}"),
                },
            )

            # Real RegionFunctions and ScreenshotAction modules.
            module("qs.modules.ii.regionSelector", {"RegionFunctions": REGION_FUNCTIONS_PATH.read_text()})
            module("qs.modules.common.utils", {"ScreenshotAction": SCREENSHOT_ACTION_PATH.read_text()})

            # Real ScreenshotOverlayContent copied untouched.
            overlay = tmp / "overlay"
            overlay.mkdir()
            shutil.copy(OVERLAY_CONTENT_PATH, overlay / "ScreenshotOverlayContent.qml")

            test_file = tmp / "tst_RegionCaptureScale.qml"
            shutil.copy(QML_TEST_PATH, test_file)

            env = dict(
                os.environ,
                QT_QPA_PLATFORM="offscreen",
                QT_QUICK_BACKEND="software",
                QT_QPA_PLATFORMTHEME="",
            )
            env.pop("DBUS_SESSION_BUS_ADDRESS", None)
            res = subprocess.run(
                [runner, "-input", str(test_file), "-import", str(tmp)],
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(res.returncode, 0, f"qmltestrunner failed:\n{res.stdout}\n{res.stderr}")

    def test_magick_crop_matches_selected_quadrant_across_scales(self):
        if not shutil.which("magick"):
            self.skipTest("magick is not installed")
        with tempfile.TemporaryDirectory(prefix="ii-region-crop-e2e-") as directory:
            tmp = Path(directory)
            # Test selecting the bottom-right (YELLOW) quadrant on:
            # - DP-1: 2560x1440 capture, logical 2560x1440, scale 1.0 -> captureScale 1.0
            # - DP-2: 2049x1152 capture, logical 2049x1152, scale 0.6666667 -> captureScale 1.0
            # - HiDPI: 2560x1440 capture, logical 2048x1152, scale 1.25 -> captureScale 1.25
            cases = [
                ("dp1", 2560, 1440, 2560, 1440, (1300, 740, 1200, 680), (1300, 740, 1200, 680)),
                ("dp2", 2049, 1152, 2049, 1152, (1100, 620, 900, 500), (1100, 620, 900, 500)),
                ("hidpi125", 2560, 1440, 2048, 1152, (1040, 592, 960, 544), (1300, 740, 1200, 680)),
            ]
            for name, cap_w, cap_h, log_w, log_h, logical_sel, expected_crop in cases:
                src_ppm = tmp / f"{name}.ppm"
                out_png = tmp / f"{name}_crop.png"
                write_quadrant_ppm(src_ppm, cap_w, cap_h)

                sx = cap_w / log_w
                sy = cap_h / log_h
                lx, ly, lw, lh = logical_sel
                cx = round(lx * sx)
                cy = round(ly * sy)
                cw = round((lx + lw) * sx) - cx
                ch = round((ly + lh) * sy) - cy
                self.assertEqual((cx, cy, cw, ch), expected_crop, name)

                subprocess.run(
                    ["magick", str(src_ppm), "-crop", f"{cw}x{ch}+{cx}+{cy}", "+repage", f"png:{out_png}"],
                    check=True,
                )
                ident = subprocess.run(
                    ["magick", str(out_png), "-format", "%w %h %[pixel:p{10,10}]", "info:"],
                    capture_output=True,
                    text=True,
                    check=True,
                ).stdout.strip()
                w_str, h_str, px = ident.split(" ", 2)
                self.assertEqual((int(w_str), int(h_str)), (cw, ch), name)
                # Bottom-right quadrant must be pure yellow (255,255,0), NOT red/green/blue
                # (with buggy monitorScale=0.6666667 on DP-2, x=733,y=413 lands in RED top-left!).
                self.assertIn("255,255,0", px, f"{name}: unexpected pixel {px}")


if __name__ == "__main__":
    unittest.main()
