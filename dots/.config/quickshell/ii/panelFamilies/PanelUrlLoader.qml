import QtQuick

import qs.modules.common

/**
 * A PanelLoader that also compiles its panel in its own schedule slot.
 *
 * Quickshell serves the config through the `qs:` scheme, which Qt's QML disk cache
 * refuses, so every type is compiled from source on every start. An inline
 * `component: X {}` compiles X and its whole import closure together with the family:
 * with ~50 panels that is ~2.8 s of main-thread compilation before the bar can be
 * created. By URL, the bar compiles alone (~0.5 s), shows, and every later panel pays
 * for its own compilation when its slot comes up.
 *
 * The family file must keep importing each panel's module: those imports are how the
 * QmlScanner finds (and synthesizes qmldirs for, and hot-reloads) the panel's files.
 *
 * `active` depends on `source` on purpose: setActive(true) before the component exists
 * is a silent no-op (see PanelFamilyLoader in shell.qml).
 */
PanelLoader {
    id: root

    required property string panelUrl

    readonly property bool slotReady: root.wanted && root.granted
    // Keep the URL bound once first compiled so toggling a panel off and back on
    // during preset switches reuses Qt's compiled QQmlComponent instead of
    // recompiling from source over the uncached `qs:` scheme.
    property bool _loadedOnce: false

    onSlotReadyChanged: {
        if (root.slotReady && !root._loadedOnce)
            root._loadedOnce = true;
    }
    Component.onCompleted: {
        if (root.slotReady)
            root._loadedOnce = true;
    }

    source: root._loadedOnce ? root.panelUrl : ""
    onSourceChanged: {
        if (root.source !== "" && root.startupSurface === "wallpaper"
                && PanelSchedule.traceStartup && !PanelSchedule.bootSettled)
            console.info("II_BOOT wallpaper source compiled");
    }
    _shouldLoad: root.slotReady && root.source !== ""
}
