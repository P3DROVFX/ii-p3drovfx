import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets

Item {
    id: scene
    width: 1920
    height: 1080

    ListModel {
        id: fakeModel
    }

    function makeDelegate(props) {
        return delegateFactory.createObject(scene, Object.assign({
            index: 0,
            widgetId: "fake_abw",
            instanceId: "inst_1",
            widgetX: 100,
            widgetY: 100,
            placementStrategy: "free",
            lockBehavior: "hide",
            widgetListModel: fakeModel,
            screenWidth: 1920,
            screenHeight: 1080,
            monitorName: "DP-1",
            wallpaperScale: 1.0,
            wallpaperSafetyTriggered: false,
            lockAnimationActive: false,
            widgetsPaused: false,
            surfaceReady: true,
            widgetSizes: ({}),
            widgetSizesVersion: 0,
            staggerDelay: 0,
            exiting: false
        }, props));
    }

    Component {
        id: delegateFactory
        WidgetDelegate {}
    }

    function loaderOf(delegateItem) {
        for (let i = 0; i < delegateItem.children.length; i++) {
            const c = delegateItem.children[i];
            if (c && c.hasOwnProperty("_shownOpacity"))
                return c;
        }
        return null;
    }

    TestCase {
        name: "WidgetDelegateLifecycle"
        when: windowShown

        function resetGlobals() {
            GlobalStates.screenLocked = false;
            GlobalStates.lockScreenCentered = false;
            GlobalStates.editLockLayout = false;
            GlobalStates.editModeMonitor = "DP-1";
            GlobalStates.presetHoldMotion = false;
            Config.options.background.activeWidgets = [
                { id: "inst_hide", widgetId: "fake_abw", x: 100, y: 100, lockBehavior: "hide" },
                { id: "inst_hide_card", widgetId: "fake_card", x: 120, y: 120, lockBehavior: "hide" },
                { id: "inst_keep", widgetId: "fake_abw", x: 200, y: 200, lockBehavior: "keep" },
                { id: "inst_center", widgetId: "fake_abw", x: 300, y: 300, lockBehavior: "center" },
                { id: "inst_custom", widgetId: "fake_card", x: 400, y: 400, lockBehavior: "custom" },
                { id: "inst_lockonly", widgetId: "fake_card", x: 500, y: 500, lockBehavior: "lockOnly" },
                { id: "inst_plain", widgetId: "ext:plain", x: 600, y: 600, lockBehavior: "hide" }
            ];
        }

        function sampleIntermediateOpacity(obj, minVal, maxVal, timeoutMs) {
            const steps = Math.ceil(timeoutMs / 15);
            for (let i = 0; i < steps; i++) {
                const v = obj.opacity;
                if (v > minVal && v < maxVal)
                    return true;
                wait(15);
            }
            return false;
        }

        function test_01_cold_login_waits_for_surface_ready_and_animates() {
            resetGlobals();
            const d = scene.makeDelegate({
                instanceId: "inst_hide",
                widgetId: "fake_abw",
                lockBehavior: "hide",
                surfaceReady: false
            });
            const loader = scene.loaderOf(d);
            verify(loader !== null);
            tryCompare(loader, "status", Loader.Ready, 500);
            verify(loader.item !== null);

            // While surfaceReady is false, widget must stay hidden at entryProgress 0.
            wait(80);
            compare(loader.item.entryDone, false);
            compare(loader.item.entryProgress, 0);
            compare(loader.opacity, 0);
            compare(loader.visible, false);

            // Once surfaceReady turns true, entry must animate smoothly (not snap).
            d.surfaceReady = true;
            verify(sampleIntermediateOpacity(loader, 0.02, 0.98, 500),
                "expected smooth cold-login fade-in on loader, got instant snap");
            tryCompare(loader, "opacity", 1, 800);
            compare(loader.item.entryDone, true);
            compare(loader.item.entryProgress, 1);
            d.destroy();
        }

        function test_02_startup_lock_unlock_animates_hide_without_breaking_others() {
            resetGlobals();
            GlobalStates.screenLocked = true;
            GlobalStates.lockScreenCentered = true;

            const dHide = scene.makeDelegate({
                instanceId: "inst_hide_card",
                widgetId: "fake_card",
                lockBehavior: "hide",
                lockAnimationActive: true,
                surfaceReady: false
            });
            const dKeep = scene.makeDelegate({
                instanceId: "inst_keep",
                widgetId: "fake_abw",
                lockBehavior: "keep",
                lockAnimationActive: true,
                surfaceReady: false
            });
            const dCenter = scene.makeDelegate({
                instanceId: "inst_center",
                widgetId: "fake_abw",
                lockBehavior: "center",
                lockAnimationActive: true,
                surfaceReady: false
            });
            const dCustom = scene.makeDelegate({
                instanceId: "inst_custom",
                widgetId: "fake_card",
                lockBehavior: "custom",
                lockAnimationActive: true,
                surfaceReady: false
            });
            const dLockOnly = scene.makeDelegate({
                instanceId: "inst_lockonly",
                widgetId: "fake_card",
                lockBehavior: "lockOnly",
                lockAnimationActive: true,
                surfaceReady: false
            });

            const lHide = scene.loaderOf(dHide);
            const lKeep = scene.loaderOf(dKeep);
            const lCenter = scene.loaderOf(dCenter);
            const lCustom = scene.loaderOf(dCustom);
            const lLockOnly = scene.loaderOf(dLockOnly);

            tryCompare(lHide, "status", Loader.Ready, 500);
            tryCompare(lKeep, "status", Loader.Ready, 500);
            tryCompare(lCenter, "status", Loader.Ready, 500);
            tryCompare(lCustom, "status", Loader.Ready, 500);
            tryCompare(lLockOnly, "status", Loader.Ready, 500);

            // Surface paints first frame while still locked.
            dHide.surfaceReady = true;
            dKeep.surfaceReady = true;
            dCenter.surfaceReady = true;
            dCustom.surfaceReady = true;
            dLockOnly.surfaceReady = true;

            // Lockscreen widgets enter smoothly; hide stays completely deferred.
            tryCompare(lKeep, "opacity", 1, 800);
            tryCompare(lCenter, "opacity", 1, 800);
            tryCompare(lCustom, "opacity", 1, 800);
            tryCompare(lLockOnly, "opacity", 1, 800);
            compare(lLockOnly.item.opacity, 1);

            compare(lHide.shown, false);
            compare(lHide.opacity, 0);
            compare(lHide.item.entryDone, false);
            compare(lHide.item.entryProgress, 0);

            // Unlock phase 1: screenLocked clears while lockAnimationActive stays true.
            GlobalStates.screenLocked = false;
            GlobalStates.lockScreenCentered = false;

            // keep/center/custom must stay visible continuously (never disappear/reappear).
            compare(lKeep.shown, true);
            compare(lKeep.opacity, 1);
            compare(lKeep.item.opacity, 1);
            compare(lCenter.shown, true);
            compare(lCenter.opacity, 1);
            compare(lCustom.shown, true);
            compare(lCustom.opacity, 1);

            // lockOnly must stay shown while its own opacity fades 1 -> 0 smoothly.
            compare(lLockOnly.shown, true);
            verify(sampleIntermediateOpacity(lLockOnly.item, 0.02, 0.98, 400),
                "lockOnly must fade out smoothly via item.opacity while lockAnimationActive is true");
            tryCompare(lLockOnly.item, "opacity", 0, 500);
            // keep/center/custom still untouched at opacity 1.
            compare(lKeep.opacity, 1);
            compare(lCenter.opacity, 1);
            compare(lCustom.opacity, 1);
            compare(lHide.shown, false);
            compare(lHide.opacity, 0);

            // Unlock phase 2: lockAnimationActive clears -> hide animates in smoothly!
            dHide.lockAnimationActive = false;
            dKeep.lockAnimationActive = false;
            dCenter.lockAnimationActive = false;
            dCustom.lockAnimationActive = false;
            dLockOnly.lockAnimationActive = false;

            compare(lKeep.opacity, 1);
            compare(lCenter.opacity, 1);
            compare(lCustom.opacity, 1);
            compare(lLockOnly.shown, false);
            compare(lHide.shown, true);

            // hide must NOT pop straight to opacity 1 on frame 0; it must animate smoothly.
            verify(lHide.opacity < 0.5, "hide widget must not pop straight to opacity 1 on unlock");
            verify(sampleIntermediateOpacity(lHide, 0.02, 0.98, 500),
                "hide widget must animate smoothly into view after logging in");
            tryCompare(lHide, "opacity", 1, 800);
            compare(lHide.item.entryDone, true);
            compare(lHide.item.entryProgress, 1);

            dHide.destroy();
            dKeep.destroy();
            dCenter.destroy();
            dCustom.destroy();
            dLockOnly.destroy();
        }

        function test_03_subsequent_lock_and_unlock_fade_hide_smoothly() {
            resetGlobals();
            const d = scene.makeDelegate({
                instanceId: "inst_hide_card",
                widgetId: "fake_card",
                lockBehavior: "hide",
                lockAnimationActive: false,
                surfaceReady: true
            });
            const loader = scene.loaderOf(d);
            tryCompare(loader, "opacity", 1, 800);
            compare(loader.item.entryDone, true);

            // Lock: hide widget must fade out smoothly (NOT snap 1 -> 0 in 1 frame).
            GlobalStates.screenLocked = true;
            GlobalStates.lockScreenCentered = true;
            d.lockAnimationActive = true;
            compare(loader.shown, false);
            verify(sampleIntermediateOpacity(loader, 0.02, 0.98, 400),
                "hide widget must fade out smoothly when locking");
            tryCompare(loader, "opacity", 0, 500);
            compare(loader.visible, false);

            // Unlock: phase 1 (screenLocked = false), then phase 2 (lockAnimationActive = false).
            GlobalStates.screenLocked = false;
            GlobalStates.lockScreenCentered = false;
            wait(260);
            // Item's own opacity is already back to 1 while loader stays hidden.
            compare(loader.item.opacity, 1);
            compare(loader.opacity, 0);

            d.lockAnimationActive = false;
            compare(loader.shown, true);
            verify(sampleIntermediateOpacity(loader, 0.02, 0.98, 400),
                "hide widget must fade back in smoothly when lockAnimationActive clears");
            tryCompare(loader, "opacity", 1, 500);
            d.destroy();
        }

        function test_04_edit_mode_lock_tab_crossfades_hide_and_lockonly() {
            resetGlobals();
            const dHide = scene.makeDelegate({
                instanceId: "inst_hide_card",
                widgetId: "fake_card",
                lockBehavior: "hide",
                surfaceReady: true
            });
            const dLockOnly = scene.makeDelegate({
                instanceId: "inst_lockonly",
                widgetId: "fake_card",
                lockBehavior: "lockOnly",
                surfaceReady: true
            });
            const lHide = scene.loaderOf(dHide);
            const lLockOnly = scene.loaderOf(dLockOnly);
            tryCompare(lHide, "opacity", 1, 800);
            compare(lLockOnly.opacity, 0);

            // Switch to Lockscreen tab.
            GlobalStates.editLockLayout = true;
            compare(lHide.shown, false);
            compare(lLockOnly.shown, true);
            verify(sampleIntermediateOpacity(lHide, 0.02, 0.98, 400),
                "hide widget must fade out smoothly on Lockscreen tab");
            tryCompare(lHide, "opacity", 0, 500);
            tryCompare(lLockOnly, "opacity", 1, 800);

            // Switch back to Desktop tab.
            GlobalStates.editLockLayout = false;
            compare(lLockOnly.shown, false);
            compare(lHide.shown, true);
            verify(sampleIntermediateOpacity(lLockOnly, 0.02, 0.98, 400),
                "lockOnly widget must fade out smoothly leaving Lockscreen tab");
            tryCompare(lLockOnly, "opacity", 0, 500);
            tryCompare(lHide, "opacity", 1, 500);

            dHide.destroy();
            dLockOnly.destroy();
        }

        function test_05_preset_hold_and_exit_lifecycle() {
            resetGlobals();
            GlobalStates.presetHoldMotion = true;
            const dAbw = scene.makeDelegate({
                instanceId: "inst_hide",
                widgetId: "fake_abw",
                lockBehavior: "hide",
                surfaceReady: true
            });
            const dPlain = scene.makeDelegate({
                instanceId: "inst_plain",
                widgetId: "ext:plain",
                lockBehavior: "hide",
                surfaceReady: true
            });
            const lAbw = scene.loaderOf(dAbw);
            const lPlain = scene.loaderOf(dPlain);
            tryCompare(lAbw, "status", Loader.Ready, 500);
            tryCompare(lPlain, "status", Loader.Ready, 500);

            wait(60);
            compare(lAbw.opacity, 0);
            compare(lPlain.opacity, 0);
            compare(lPlain.scale, 0.86);

            // Release preset hold: both animate smoothly to opacity 1.
            GlobalStates.presetHoldMotion = false;
            verify(sampleIntermediateOpacity(lPlain, 0.02, 0.98, 500),
                "plain widget must animate smoothly after presetHoldMotion ends");
            tryCompare(lAbw, "opacity", 1, 800);
            tryCompare(lPlain, "opacity", 1, 800);
            tryCompare(lPlain, "scale", 1, 800);

            // Exit animates smoothly 1 -> 0 via exitProgress.
            dAbw.exiting = true;
            verify(sampleIntermediateOpacity(lAbw, 0.02, 0.98, 400),
                "exiting widget must animate out smoothly");
            tryCompare(lAbw, "opacity", 0, 500);

            dAbw.destroy();
            dPlain.destroy();
        }
    }
}
