import QtQuick
import QtTest
import qs
import qs.modules.common
import qs.modules.common.utils
import qs.modules.ii.regionSelector
import qs.services
import Harness
import "overlay"

/**
 * Capture-scale and coordinate-space contracts for RegionFunctions,
 * ScreenshotAction and ScreenshotOverlayContent across scale = 1.0,
 * scale = 1.25 (HiDPI), scale = 0.6666667 (DP-2 with 2049x1152 grim buffer
 * and non-zero monitor offsets), non-integer fractional rounding and rotated
 * outputs.
 */
TestCase {
    id: testCase
    name: "RegionCaptureScale"
    when: windowShown
    visible: true
    width: 900
    height: 500

    Component {
        id: overlayComponent
        ScreenshotOverlayContent {}
    }

    Image {
        id: probeFreezeFrame
        anchors.fill: parent
        fillMode: Image.Stretch
        asynchronous: false
        cache: false
    }

    function init() {
        Harness.reset();
        GlobalStates.screenshotOverlayImagePath = "";
        GlobalStates.screenshotOverlayRegionX = 0;
        GlobalStates.screenshotOverlayRegionY = 0;
        GlobalStates.screenshotOverlayRegionW = 0;
        GlobalStates.screenshotOverlayRegionH = 0;
        Config.options.regionSelector.enableOverlay = true;
        Config.options.regionSelector.copyNotification = false;
        Config.options.screenSnip.savePath = "/tmp/test-snips";
        KdeConnectService.serviceEnabled = true;
        KdeConnectService.activeReachable = true;
        KdeConnectService.activeDeviceId = "dev-phone";
        KdeConnectService.activeDeviceDisplayName = "Phone";
        KdeConnectService.activeDevice = ({
            id: "dev-phone",
            name: "Phone",
            paired: true,
            reachable: true,
            supportedPlugins: ["kdeconnect_share"]
        });
    }

    function findImage(item) {
        if (item.hasOwnProperty("scaleFactor") && item.hasOwnProperty("rW"))
            return item;
        for (let i = 0; i < item.children.length; ++i) {
            const hit = findImage(item.children[i]);
            if (hit)
                return hit;
        }
        return null;
    }

    function findButtonBySymbol(item, symbol) {
        if (item.hasOwnProperty("symbol") && item.symbol === symbol)
            return item;
        for (let i = 0; i < item.children.length; ++i) {
            const hit = findButtonBySymbol(item.children[i], symbol);
            if (hit)
                return hit;
        }
        return null;
    }

    function test_dp2ScaleBelowOne_usesActualCaptureBufferScale() {
        // DP-2: physical 1366x768 @ scale 0.6666667 -> logical 2049x1152,
        // offset (2660, 144). grim -o DP-2 produces a 2049x1152 image.
        probeFreezeFrame.source = "file://" + Harness.dp2ImagePath;
        compare(probeFreezeFrame.status, Image.Ready);
        compare(probeFreezeFrame.implicitWidth, 2049);
        compare(probeFreezeFrame.implicitHeight, 1152);

        const sx = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitWidth, 2049, 0.6666667);
        const sy = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitHeight, 1152, 0.6666667);
        compare(sx, 1.0);
        compare(sy, 1.0);

        // Even before the freeze frame loads, fallback must not shrink below 1.0.
        compare(RegionFunctions.computeCaptureScale(0, 2049, 0.6666667), 1.0);

        // Quick capture on bottom-right region of DP-2 (local logical coords).
        const rect = RegionFunctions.mapLogicalToCaptureRect(1249, 652, 800, 500, sx, sy, 2049, 1152);
        compare(rect.x, 1249);
        compare(rect.y, 652);
        compare(rect.width, 800);
        compare(rect.height, 500);

        const copyCmd = ScreenshotAction.getCommand(rect.x, rect.y, rect.width, rect.height, Harness.dp2ImagePath, ScreenshotAction.Action.Copy, "");
        verify(copyCmd[2].indexOf("-crop 800x500+1249+652 +repage") >= 0, copyCmd[2]);

        // Recording must keep global logical coords with monitorOffsetX/Y (2660, 144).
        const recCmd = ScreenshotAction.getCommand(rect.x, rect.y, rect.width, rect.height, Harness.dp2ImagePath, ScreenshotAction.Action.Record, "", "", {
            x: 1249 + 2660,
            y: 652 + 144,
            width: 800,
            height: 500
        });
        verify(recCmd[2].indexOf("--region '3909,796 800x500'") >= 0, recCmd[2]);

        // Inline editor unannotated full-screen crop on DP-2 must cover all 2049x1152.
        const fullRect = RegionFunctions.mapLogicalToCaptureRect(0, 0, 2049, 1152, sx, sy, 2049, 1152);
        compare(fullRect.x, 0);
        compare(fullRect.y, 0);
        compare(fullRect.width, 2049);
        compare(fullRect.height, 1152);
    }

    function test_dp1ScaleOne_identityMappingAndGlobalRecordOffset() {
        // DP-1: 2560x1440 @ scale 1.0, offset (100, 0), grim output 2560x1440.
        probeFreezeFrame.source = "file://" + Harness.dp1ImagePath;
        compare(probeFreezeFrame.status, Image.Ready);
        compare(probeFreezeFrame.implicitWidth, 2560);
        compare(probeFreezeFrame.implicitHeight, 1440);

        const sx = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitWidth, 2560, 1.0);
        const sy = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitHeight, 1440, 1.0);
        compare(sx, 1.0);
        compare(sy, 1.0);

        const rect = RegionFunctions.mapLogicalToCaptureRect(200, 150, 800, 500, sx, sy, 2560, 1440);
        compare(rect.x, 200);
        compare(rect.y, 150);
        compare(rect.width, 800);
        compare(rect.height, 500);

        const cmd = ScreenshotAction.getCommand(rect.x, rect.y, rect.width, rect.height, Harness.dp1ImagePath, ScreenshotAction.Action.Copy, "");
        verify(cmd[2].indexOf("-crop 800x500+200+150 +repage") >= 0, cmd[2]);

        const recCmd = ScreenshotAction.getCommand(rect.x, rect.y, rect.width, rect.height, Harness.dp1ImagePath, ScreenshotAction.Action.Record, "", "", {
            x: 200 + 100,
            y: 150 + 0,
            width: 800,
            height: 500
        });
        verify(recCmd[2].indexOf("--region '300,150 800x500'") >= 0, recCmd[2]);
    }

    function test_hiDpiScale125_andFractionalRoundingAndContentRegions() {
        // HiDPI 2560x1440 @ scale 1.25 -> logical 2048x1152, grim output 2560x1440.
        probeFreezeFrame.source = "file://" + Harness.dp1ImagePath;
        compare(probeFreezeFrame.implicitWidth, 2560);
        compare(probeFreezeFrame.implicitHeight, 1440);

        const sx = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitWidth, 2048, 1.25);
        const sy = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitHeight, 1152, 1.25);
        compare(sx, 1.25);
        compare(sy, 1.25);

        const rect = RegionFunctions.mapLogicalToCaptureRect(200, 150, 800, 500, sx, sy, 2560, 1440);
        compare(rect.x, 250);
        compare(rect.y, 188);
        compare(rect.width, 1000);
        compare(rect.height, 625);

        const cmd = ScreenshotAction.getCommand(rect.x, rect.y, rect.width, rect.height, Harness.dp1ImagePath, ScreenshotAction.Action.Copy, "");
        verify(cmd[2].indexOf("-crop 1000x625+250+188 +repage") >= 0, cmd[2]);

        // Content regions returned by find_regions.py are in image px and must map back to logical.
        const mapped = RegionFunctions.mapCaptureRegionsToLogical([
            { at: [250, 187.5], size: [1000, 625] }
        ], sx, sy);
        compare(mapped.length, 1);
        compare(mapped[0].at[0], 200);
        compare(mapped[0].at[1], 150);
        compare(mapped[0].size[0], 800);
        compare(mapped[0].size[1], 500);

        // Non-integer fractional division (1366x768 @ 1.25 -> logical 1093x614):
        // per-axis captureScaleX/Y prevents off-by-1 drift on full-screen capture.
        const fsx = RegionFunctions.computeCaptureScale(1366, 1093, 1.25);
        const fsy = RegionFunctions.computeCaptureScale(768, 614, 1.25);
        const fullFrac = RegionFunctions.mapLogicalToCaptureRect(0, 0, 1093, 614, fsx, fsy, 1366, 768);
        compare(fullFrac.x, 0);
        compare(fullFrac.y, 0);
        compare(fullFrac.width, 1366);
        compare(fullFrac.height, 768);
    }

    function test_rotatedOutput_matchesPostTransformCaptureBuffer() {
        // 90-degree rotated DP-2: logical 1152x2049, grim output 1152x2049.
        probeFreezeFrame.source = "file://" + Harness.rotatedImagePath;
        compare(probeFreezeFrame.status, Image.Ready);
        compare(probeFreezeFrame.implicitWidth, 1152);
        compare(probeFreezeFrame.implicitHeight, 2049);

        const sx = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitWidth, 1152, 0.6666667);
        const sy = RegionFunctions.computeCaptureScale(probeFreezeFrame.implicitHeight, 2049, 0.6666667);
        compare(sx, 1.0);
        compare(sy, 1.0);

        const rect = RegionFunctions.mapLogicalToCaptureRect(152, 1049, 1000, 1000, sx, sy, 1152, 2049);
        compare(rect.x, 152);
        compare(rect.y, 1049);
        compare(rect.width, 1000);
        compare(rect.height, 1000);
    }

    function test_screenshotOverlayConsumesCapturePixelCoordsOnDp2AndHiDpi() {
        // DP-2 case: logical selection (1024, 576, 1025, 576) -> capture pixels (1024, 576, 1025, 576).
        const rect = RegionFunctions.mapLogicalToCaptureRect(1024, 576, 1025, 576, 1.0, 1.0, 2049, 1152);
        GlobalStates.screenshotOverlayRegionX = rect.x;
        GlobalStates.screenshotOverlayRegionY = rect.y;
        GlobalStates.screenshotOverlayRegionW = rect.width;
        GlobalStates.screenshotOverlayRegionH = rect.height;
        GlobalStates.screenshotOverlayImagePath = Harness.dp2ImagePath;

        const overlay = createTemporaryObject(overlayComponent, testCase, { x: 20, y: 20 });
        verify(overlay !== null);
        tryCompare(overlay, "toolbarOffset", 0);

        const img = findImage(overlay);
        verify(img !== null);
        tryCompare(img, "status", Image.Ready);
        compare(img.imgW, 2049);
        compare(img.imgH, 1152);
        compare(img.rX, 1024);
        compare(img.rY, 576);
        compare(img.rW, 1025);
        compare(img.rH, 576);
        verify(Math.abs(img.scaleFactor - (overlay.previewW / 1025)) < 0.01);

        // Save button must crop the exact capture-pixel rect (not 0.6666667-shrunk).
        const saveBtn = findButtonBySymbol(overlay, "save");
        verify(saveBtn !== null);
        mouseClick(saveBtn);
        verify(Harness.execs.length >= 1);
        const saveCmd = Harness.execs[0][2];
        verify(saveCmd.indexOf("-crop 1025x576+1024+576 +repage") >= 0, saveCmd);
    }

    function test_screenshotOverlayConsumesCapturePixelCoordsOnScale125() {
        // HiDPI 1.25x case: logical (200, 150, 800, 500) -> capture pixels (250, 188, 1000, 625).
        const rect = RegionFunctions.mapLogicalToCaptureRect(200, 150, 800, 500, 1.25, 1.25, 2560, 1440);
        GlobalStates.screenshotOverlayRegionX = rect.x;
        GlobalStates.screenshotOverlayRegionY = rect.y;
        GlobalStates.screenshotOverlayRegionW = rect.width;
        GlobalStates.screenshotOverlayRegionH = rect.height;
        GlobalStates.screenshotOverlayImagePath = Harness.dp1ImagePath;

        const overlay = createTemporaryObject(overlayComponent, testCase, { x: 20, y: 20 });
        verify(overlay !== null);
        tryCompare(overlay, "toolbarOffset", 0);

        const editBtn = findButtonBySymbol(overlay, "edit");
        verify(editBtn !== null);
        mouseClick(editBtn);
        verify(Harness.execs.length >= 1);
        const editCmd = Harness.execs[0][2];
        verify(editCmd.indexOf("-crop 1000x625+250+188 +repage") >= 0, editCmd);
    }
}
