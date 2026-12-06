pragma Singleton

import QtQuick
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.functions

/**
 * What Edit Mode may not draw on: the edges the bar and the dock occupy.
 *
 * Both stay where they are, at full size, while the mode is on (editing them
 * in place is stage 6), so the desktop shrinks inside what is LEFT of the
 * screen and the toolbar sits in a band opened inside that. Three windows
 * derive the viewport from these four numbers - the wallpaper surface, the
 * widgets surface and the chrome - and a second file working them out would be
 * a second answer to "where is the dock".
 *
 * The bar's inset is its BODY, derived from configuration: the bar's layer
 * surface carries a hover strip and shadow padding several times the bar's
 * height (194 px for a 40 px bar on the machine this was measured on), so the
 * surface is the wrong number. The dock's inset is published by the dock
 * window itself (`GlobalStates.dockInsets`) from the one thickness it reveals
 * at rest - the dock is the only place that knows its padding and style.
 *
 * The reservation is a function of configuration only, never of auto-hide,
 * hover reveal or `barOpen`: those move while the mode is on, and a viewport
 * that changes size mid-edit rescales every widget under the cursor. The
 * mode holds both panels visible for exactly that reason.
 */
Singleton {
    id: root

    // Freeze inset recomputations while a preset's config batch is landing so
    // the three Edit Mode surfaces (wallpaper, widgets, chrome) rescale once
    // after the hold instead of thrashing on every intermediate bar/dock key.
    readonly property bool _frozen: GlobalStates.presetHoldMotion || Config.applyingExternal

    property bool barVertical: false
    Binding {
        target: root
        property: "barVertical"
        value: Config.options?.bar?.vertical ?? false
        when: !root._frozen
        restoreMode: Binding.RestoreNone
    }

    // `bar.bottom` is the bar's far side on both axes: bottom for the
    // horizontal bar, right for the vertical one (VerticalBar.qml anchors on
    // the same flag).
    property string barSide: "top"
    Binding {
        target: root
        property: "barSide"
        value: root.barVertical
            ? ((Config.options?.bar?.bottom ?? false) ? "right" : "left")
            : ((Config.options?.bar?.bottom ?? false) ? "bottom" : "top")
        when: !root._frozen
        restoreMode: Binding.RestoreNone
    }

    // The Hug style draws its screen corners below the body; the Float style
    // already carries its gaps inside barHeight.
    property real barThickness: 0
    Binding {
        target: root
        property: "barThickness"
        value: (root.barVertical
                ? Appearance.sizes.verticalBarWindowWidth
                : Appearance.sizes.barHeight)
            + ((Config.options?.bar?.cornerStyle ?? 0) === 0 ? Appearance.rounding.screenRounding : 0)
        when: !root._frozen
        restoreMode: Binding.RestoreNone
    }

    property var _dockInsets: ({})
    Binding {
        target: root
        property: "_dockInsets"
        value: GlobalStates.dockInsets
        when: !root._frozen
        restoreMode: Binding.RestoreNone
    }

    // The bar's own screen rule, so a screen it is not drawn on gets none of
    // its inset. The dock runs on every screen and has no such list.
    function barShownOn(screenName) {
        return GlobalStates.isScreenAllowedForBar({ "name": screenName });
    }

    // The two panels can share an edge (a bottom bar over a bottom dock), so
    // the terms add rather than the larger winning.
    function insetsFor(screenName) {
        const insets = { "top": 0, "bottom": 0, "left": 0, "right": 0 };
        if (root.barShownOn(screenName))
            insets[root.barSide] += root.barThickness;
        const dock = root._dockInsets[screenName];
        if (dock && (dock.side in insets) && dock.thickness > 0)
            insets[dock.side] += dock.thickness;
        return insets;
    }

    // The one derivation of the viewport every surface reads: the insets
    // above plus the Appearance tokens, through edit_mode.js's arithmetic.
    function viewportFor(screenName, screenWidth, screenHeight) {
        const insets = root.insetsFor(screenName);
        return EditModeLogic.viewportGeometry({
            "screenWidth": screenWidth,
            "screenHeight": screenHeight,
            "drawerWidth": Appearance.sizes.editModeDrawerWidth,
            "margin": Appearance.sizes.editModeMargin,
            "edgeMargin": Appearance.sizes.editModeEdgeMargin,
            "chromeThickness": Appearance.sizes.editModeToolbarHeight,
            "insetTop": insets.top,
            "insetBottom": insets.bottom,
            "insetLeft": insets.left,
            "insetRight": insets.right
        });
    }
}
