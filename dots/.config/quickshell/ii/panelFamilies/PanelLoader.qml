import QtQuick
import Quickshell

import qs.modules.common

/**
 * A shell panel, created in its own turn of the event loop.
 *
 * A panel asks PanelSchedule for a slot as soon as it is wanted. Once granted, it
 * builds synchronously on stock or incubates asynchronously on supported builds.
 */
LazyLoader {
    id: root

    property bool extraCondition: true

    /// Higher builds first. Only what the first paint shows (bar, background, island,
    /// dock) should set it; everything else keeps 0.
    property int priority: 0
    property string startupSurface: ""
    property bool expectStartupFrame: false
    property bool startupEssential: false

    onExpectStartupFrameChanged: {
        if (!root.expectStartupFrame && PanelSchedule.frameOwner === root)
            PanelSchedule.finishStartupFrame(root.startupSurface, "hidden");
    }

    readonly property bool wanted: Config.ready && root.extraCondition

    /// Set by PanelSchedule when this panel's slot comes up. Cleared when the panel is no
    /// longer wanted, so an inactive panel family holds no place in the queue.
    property bool granted: false

    /// Incubate panel subtrees asynchronously across frame slices when running on
    /// patched quickshell-ii-git (patch 0012). Automatically falls back to synchronous
    /// loading on stock Quickshell where async IpcHandler registration can crash.
    property bool asyncLoad: true

    property bool _countedIncubating: false
    property bool _shouldLoad: root.wanted && root.granted

    function _applyLoadState() {
        if (PanelSchedule.supportsAsyncPanels && root.asyncLoad) {
            root.activeAsync = root._shouldLoad;
        } else {
            root.active = root._shouldLoad;
        }
    }

    on_ShouldLoadChanged: root._applyLoadState()
    onItemChanged: {
        if (root.active && root.wanted && root.granted && root.startupSurface !== ""
                && PanelSchedule.traceStartup && !PanelSchedule.bootSettled)
            console.info("II_BOOT", root.startupSurface, "loaded");
    }

    onLoadingChanged: {
        if (root.loading && !root._countedIncubating) {
            root._countedIncubating = true;
            PanelSchedule.incubatingCount++;
        } else if (!root.loading && root._countedIncubating) {
            root._countedIncubating = false;
            PanelSchedule.incubatingCount = Math.max(0, PanelSchedule.incubatingCount - 1);
        }
    }

    onWantedChanged: {
        if (root.wanted) {
            if (!root.granted)
                PanelSchedule.request(root);
        } else {
            root.granted = false;
            PanelSchedule.withdraw(root);
        }
    }
    Component.onCompleted: {
        if (root.wanted && !root.granted)
            PanelSchedule.request(root);
        root._applyLoadState();
    }
    Component.onDestruction: {
        if (root._countedIncubating) {
            root._countedIncubating = false;
            PanelSchedule.incubatingCount = Math.max(0, PanelSchedule.incubatingCount - 1);
        }
        PanelSchedule.withdraw(root);
    }
}
