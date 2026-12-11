import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background.depth

Item {
    id: scene
    width: 600
    height: 400

    property string testWallPngPath: ""
    property string testCutoutPngPath: ""

    QtObject {
        id: fakeOverview
        property bool active: false
        property real progress: 0
        property real scale: 1.0 - 0.15 * progress
        property real scaleOriginX: 300
        property real scaleOriginY: 200
        property bool followWidgetsScale: true
        property bool followWidgetsTranslation: false
        property real translateX: 0
        property real translateY: 0
    }

    Item {
        id: fakePlane
        width: 600
        height: 400
        property real scale: 1.0
        property matrix4x4 editMatrix: Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
        property bool framed: false
        property bool wallpaperIsVideo: false
        property string shellVideoPath: ""
        property bool wallpaperSafetyTriggered: false
        property bool useSeparateLockscreenWallpaper: false
        property string lockscreenWallpaperPath: ""
        property string wallpaperPath: scene.testWallPngPath
        property string committedWallpaperSource: scene.testWallPngPath ? "file://" + scene.testWallPngPath : ""
        property size stableDecodeSize: Qt.size(-1, -1)
        property bool decodeCapped: false
        property bool scrollingOverviewZoomOut: false
        property real scrollingOverviewProgress: 0
        property alias wallpaperItem: fakeWallpaperItem
        property alias depthContentItem: fakeContent
        property alias depthParallaxTranslate: fakeParallax
        property alias depthFramedItem: fakeFramed

        QtObject {
            id: fakeWallpaperItem
            property bool transitioning: false
        }
        Item {
            id: fakeContent
            width: 600
            height: 400
            property real contentScale: 1.0
            Translate {
                id: fakeParallax
                x: 0
                y: 0
            }
            Item {
                id: fakeFramed
                x: 0
                y: 0
                width: 600
                height: 400
                rotation: 0
                property var frame: ({ scaleX: 1, scaleY: 1 })
            }
        }
    }

    // Stands in for the compositor's blurred wallpaper behind BackgroundWidgetsWindow.
    Rectangle {
        anchors.fill: parent
        z: -10
        color: "#ffff00"
    }

    // Mirrors BackgroundWidgetsWindow's transformContainer stack:
    // z: -1 DepthWallpaperCopy, z: 0 widgetCanvas, z: 1 DepthCutoutLayer.
    Item {
        id: compositeStack
        anchors.fill: parent

        DepthWallpaperCopy {
            id: wallpaperCopy
            anchors.fill: parent
            z: -1
            visible: layer.copyActive
            plane: fakePlane
            overviewController: fakeOverview
            containerEditMatrix: Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
            containerScale: 1.0
            maskSource: layer.widgetMaskTexture
            holeThreshold: layer.copyHoleThreshold
            holeMaskActive: layer.compositorBlurOnWidgets && layer.copyActive
        }

        Item {
            id: fakeCanvas
            x: 0
            y: 0
            width: 600
            height: 400
            opacity: 1

            // Asymmetrically placed in the upper half (y: 40..160) so any
            // vertical UV flip between maskTexture and DepthWallpaperCopy fails.
            Rectangle {
                id: translucentWidget
                x: 80
                y: 40
                width: 240
                height: 120
                color: Qt.rgba(1.0, 0.0, 0.0, 0.43)
            }
        }

        DepthCutoutLayer {
            id: layer
            z: 1
            screenName: "DP-1"
            canvas: fakeCanvas
            overviewController: fakeOverview
            containerEditMatrix: Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
            containerScale: 1.0
        }
    }

    TestCase {
        name: "DepthCutoutCopy"
        when: windowShown

        function resetState() {
            Appearance.compositorBlurOff = false;
            Appearance.backgroundWidgetsTranslucent = false;
            Appearance.backgroundWidgetsIgnoreAlpha = 0.42;
            Appearance.desktopGlassScreens = ({});
            Config.options.appearance.liquidGlass.enable = false;
            fakeOverview.active = false;
            fakeOverview.progress = 0;
            fakePlane.scrollingOverviewZoomOut = false;
            fakePlane.scrollingOverviewProgress = 0;
            fakeContent.contentScale = 1.0;
            fakeParallax.x = 0;
            layer.editProgress = 0;
            layer.aodProgress = 0;
            layer.windowBlurProgress = 0;
            layer.containerScale = 1.0;
            tryCompare(layer, "planeMoving", false, 600);
            tryCompare(layer, "motionFade", 0, 600);
            tryCompare(layer, "copyActive", false, 600);
        }

        function initTestCase() {
            DepthEffect.planes = { "DP-1": fakePlane };
            const cutouts = {};
            // Cutout covers x: 200..400, y: 40..160: overlaps the right half
            // of translucentWidget (200..320) and bare wallpaper (320..400).
            cutouts["m\n" + scene.testWallPngPath] = {
                png: scene.testCutoutPngPath,
                x: 200,
                y: 40,
                width: 200,
                height: 120,
                sourceWidth: 600,
                sourceHeight: 400,
                empty: false
            };
            DepthEffect.cutouts = cutouts;
            tryCompare(layer, "present", true, 1000);
            tryCompare(layer, "presence", 1, 1000);
        }

        function test_01_opaque_parallax_uses_unmasked_copy() {
            resetState();
            compare(layer.compositorBlurOnWidgets, false);
            compare(layer.copyAllowed, true);
            fakeParallax.x = -20;
            compare(layer.planeMoving, true);
            compare(layer.motionCopyEligible, true);
            compare(layer.copyActive, true);
            compare(layer.motionFade, 0);
            compare(wallpaperCopy.holeMaskActive, false);
            tryCompare(layer, "planeMoving", false, 500);
            compare(layer.copyActive, false);
            compare(layer.motionCopyEligible, false);
        }

        function test_02_translucent_widgets_keep_subject_in_front_and_punch_blur_holes() {
            resetState();
            Appearance.backgroundWidgetsTranslucent = true;
            Appearance.backgroundWidgetsIgnoreAlpha = 0.42;
            compare(layer.compositorBlurOnWidgets, true);
            compare(layer.copyAllowed, true);

            // Trigger parallax motion (offset 0 -> -10 so cutout moves to x: 190..390).
            fakeParallax.x = -10;
            compare(layer.planeMoving, true);
            compare(layer.motionCopyEligible, true);
            compare(layer.copyActive, true);
            // Subject must NOT fade out during workspace switching!
            compare(layer.motionFade, 0);
            compare(layer.opacity, 1);
            compare(wallpaperCopy.visible, true);
            compare(wallpaperCopy.holeMaskActive, true);

            // Keep parallax active across render frames so the 120 ms settle timer
            // stays armed while grabbing real GPU pixels mid-slide.
            fakeParallax.x = -11;
            waitForRendering(compositeStack);
            fakeParallax.x = -12;
            waitForRendering(compositeStack);
            compare(wallpaperCopy.visible, true);
            compare(wallpaperCopy.holeMaskActive, true);
            const img = grabImage(compositeStack);
            verify(img !== null);

            // 1. Bare wallpaper (20, 300): opaque blue wallpaper from DepthWallpaperCopy.
            const bare = img.pixel(20, 300);
            verify(bare.b > 0.7 && bare.r < 0.2 && bare.g < 0.35,
                "bare wallpaper should be blue DepthWallpaperCopy, got " + bare);

            // 2. Exposed translucent widget (120, 100): hole punched through DepthWallpaperCopy
            //    so the red widget (a=0.43) blends over the yellow backdrop behind the surface
            //    (orange: r~1, g~0.57, b~0) instead of over the blue sharp wallpaper copy!
            const widgetExposed = img.pixel(120, 100);
            verify(widgetExposed.r > 0.9 && widgetExposed.g > 0.45 && widgetExposed.b < 0.05,
                "exposed translucent widget must see through DepthWallpaperCopy to compositor backdrop, got " + widgetExposed);

            // 3. Widget behind subject cutout (260, 100): pure green subject in front of widget!
            const subjectOverWidget = img.pixel(260, 100);
            verify(subjectOverWidget.g > 0.9 && subjectOverWidget.r < 0.1 && subjectOverWidget.b < 0.1,
                "subject must stay in front of widget during parallax switch, got " + subjectOverWidget);

            // 4. Bare wallpaper in bottom half directly below widget (120, 300): opaque blue
            //    (proves mask UV is NOT vertically flipped!).
            const belowWidget = img.pixel(120, 300);
            verify(belowWidget.b > 0.7 && belowWidget.r < 0.2,
                "pixel below widget should be blue wallpaper (no UV flip), got " + belowWidget);

            // 5. Turning compositor blur off disables the hole mask so the widget blends
            //    over the unmasked blue wallpaper copy (purple: b > 0.4, g < 0.25).
            Appearance.backgroundWidgetsTranslucent = false;
            fakeParallax.x = -13;
            waitForRendering(compositeStack);
            compare(wallpaperCopy.holeMaskActive, false);
            const imgUnmasked = grabImage(compositeStack);
            const widgetUnmasked = imgUnmasked.pixel(120, 100);
            verify(widgetUnmasked.b > 0.4 && widgetUnmasked.g < 0.25,
                "disabling compositor blur should disable hole mask and blend over blue copy, got " + widgetUnmasked);

            tryCompare(layer, "planeMoving", false, 500);
            compare(layer.copyActive, false);
            compare(wallpaperCopy.holeMaskActive, false);
        }

        function test_03_glass_groups_and_liquid_glass_enable_hole_mask_while_keeping_copy() {
            resetState();
            Appearance.desktopGlassScreens = { "DP-1": true };
            compare(layer.compositorBlurOnWidgets, true);
            compare(layer.copyAllowed, true);
            fakeParallax.x = -15;
            compare(layer.copyActive, true);
            compare(layer.motionFade, 0);
            compare(wallpaperCopy.holeMaskActive, true);
            tryCompare(layer, "planeMoving", false, 500);

            // Global compositor blur off with liquid glass off disables hole mask.
            Appearance.compositorBlurOff = true;
            compare(layer.compositorBlurOnWidgets, false);
            fakeParallax.x = -25;
            compare(layer.copyActive, true);
            compare(wallpaperCopy.holeMaskActive, false);
            tryCompare(layer, "planeMoving", false, 500);

            // Enabling liquid glass re-enables the hole mask.
            Config.options.appearance.liquidGlass.enable = true;
            compare(layer.compositorBlurOnWidgets, true);
            fakeParallax.x = -30;
            compare(layer.copyActive, true);
            compare(wallpaperCopy.holeMaskActive, true);
        }

        function test_04_scrolling_overview_never_activates_copy_and_hides_cutout() {
            resetState();
            fakePlane.scrollingOverviewZoomOut = true;
            compare(layer.overviewActive, true);
            compare(layer.copyAllowed, false);
            fakeContent.contentScale = 0.96;
            fakeParallax.x = -10;
            compare(layer.copyActive, false);

            fakePlane.scrollingOverviewProgress = 1.0;
            compare(layer.overviewProgress, 1.0);
            compare(layer.opacity, 0);
            compare(layer.visible, false);

            // Close scrolling overview while motion was just recorded: must not
            // flash copyActive during the 120 ms settle tail.
            fakeContent.contentScale = 1.0;
            fakeParallax.x = 0;
            fakePlane.scrollingOverviewZoomOut = false;
            fakePlane.scrollingOverviewProgress = 0.0;
            compare(layer.planeMoving, true);
            compare(layer.motionCopyEligible, false);
            compare(layer.copyActive, false);
            wait(50);
            compare(layer.copyActive, false);
            tryCompare(layer, "planeMoving", false, 400);
            tryCompare(layer, "opacity", 1, 600);
        }

        function test_05_overview_open_hold_and_close_tail_never_flash_copy() {
            resetState();
            Appearance.backgroundWidgetsTranslucent = true;
            // Opening overview with openHold (active = true while progress = 0)
            fakeOverview.active = true;
            compare(layer.overviewActive, true);
            compare(layer.copyAllowed, false);
            fakeParallax.x = -5;
            compare(layer.copyActive, false);

            // Mid-overview: DepthCutoutLayer must actually hide (never pinned >= 0.004).
            fakeOverview.progress = 1.0;
            compare(layer.opacity, 0);
            compare(layer.visible, false);

            // Closing overview: progress reaches 0 while planeMoving is still true for 120 ms.
            fakeParallax.x = 0;
            fakeOverview.active = false;
            fakeOverview.progress = 0.0;
            compare(layer.planeMoving, true);
            compare(layer.motionCopyEligible, false);
            compare(layer.copyActive, false);
            wait(50);
            compare(layer.copyActive, false);
            tryCompare(layer, "planeMoving", false, 400);
            tryCompare(layer, "opacity", 1, 600);
            compare(layer.visible, true);
        }

        function test_06_mid_parallax_overview_drops_copy_immediately() {
            resetState();
            Appearance.backgroundWidgetsTranslucent = true;
            fakeParallax.x = -25;
            compare(layer.copyActive, true);

            // User presses Super mid-parallax slide.
            fakeOverview.active = true;
            compare(layer.copyAllowed, false);
            compare(layer.motionCopyEligible, false);
            compare(layer.copyActive, false);

            // Closing overview right away must not re-enable copy during settle tail.
            fakeOverview.active = false;
            compare(layer.copyActive, false);
        }
    }
}
