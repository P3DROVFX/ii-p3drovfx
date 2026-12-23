import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions

// The running-windows indicator, shared by the dock and the desktop icons so
// both follow the same dock.runningIndicator* options.
Item {
    id: indicatorContainer

    property var toplevels: []
    // Activation alone is not enough: Hyprland leaves it set on a window sent
    // to another workspace with a silent move. The dock passes its own index.
    property int focusedIndex: {
        const list = indicatorContainer.toplevels ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i]?.activated && HyprlandData.toplevelOnScreen(list[i]))
                return i;
        }
        return -1;
    }
    // Which side of the parent the dots sit on: top, bottom, left or right.
    property string edge: "bottom"
    readonly property bool isVertical: edge === "left" || edge === "right"
    // Room along the icon's edge: a pill shortens to fit its row there before
    // it would ever overhang the slot.
    property real edgeExtent: 48
    // Configured sizes are for a 56 px dock; applied only with scaling on.
    property real scaleFactor: 1
    property real margin: 1

    // enableShapeMask used to hide this indicator with nothing drawing running
    // state in its place, so a running app and an idle one looked identical.
    // The parent fork shows it either way.
    visible: renderCount > 0

    // The app was launched and has no window yet.
    property bool waiting: false

    readonly property int totalCount: toplevels ? toplevels.length : 0
    readonly property string indicatorStyle: Config.options?.dock?.runningIndicatorStyle ?? "dot"
    readonly property int maxVisible: Math.max(1, Config.options?.dock?.runningIndicatorMaxVisible ?? 5)
    readonly property int visibleCount: Math.min(totalCount, maxVisible)
    readonly property bool neutralColor: Config.options?.dock?.runningIndicatorNeutralColor ?? false

    readonly property real sizeScale: (Config.options?.dock?.runningIndicatorScaleWithDock ?? true) ? scaleFactor : 1
    readonly property real thickness: Math.max(2, Math.round((Config.options?.dock?.runningIndicatorThickness ?? 3) * sizeScale))
    // Never shorter than it is thick, so a pill can't stand on its side.
    readonly property real pillLength: Math.max(thickness, Math.round((Config.options?.dock?.runningIndicatorLength ?? 10) * sizeScale))

    readonly property real dotSpacing: Math.max(2, Math.round(thickness * 0.75))
    readonly property bool pillMode: indicatorStyle === "pill" && totalCount <= maxVisible
    // Length runs along the icon's edge: horizontal on a top/bottom edge,
    // vertical on a left/right one.
    readonly property real dotLength: {
        if (!pillMode || visibleCount < 1)
            return thickness;
        const fit = (edgeExtent - (visibleCount - 1) * dotSpacing) / visibleCount;
        return Math.max(thickness, Math.min(pillLength, Math.floor(fit)));
    }
    readonly property real baseDotW: isVertical ? thickness : dotLength
    readonly property real baseDotH: isVertical ? dotLength : thickness


    // Past the slot count the row is a window onto the windows, centred on
    // the focused one, with the edge dots shrunk to say there are more.
    readonly property int windowStart: {
        if (totalCount <= maxVisible)
            return 0;
        const centeredStart = focusedIndex - Math.floor(maxVisible / 2);
        return Math.max(0, Math.min(totalCount - maxVisible, centeredStart));
    }
    readonly property bool hasHiddenStart: windowStart > 0
    readonly property bool hasHiddenEnd: (windowStart + visibleCount) < totalCount

    width: isVertical ? baseDotW : (visibleCount * baseDotW + Math.max(0, visibleCount - 1) * dotSpacing)
    height: isVertical ? (visibleCount * baseDotH + Math.max(0, visibleCount - 1) * dotSpacing) : baseDotH

    // Conditional anchors are evaluated one by one, so an orientation flip
    // overlaps opposite edges, over-constrains the group and permanently
    // removes the width/height bindings. AnchorChanges swaps the whole group
    // atomically.
    state: edge
    states: [
        State {
            name: "top"
            AnchorChanges { target: indicatorContainer; anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter }
        },
        State {
            name: "bottom"
            AnchorChanges { target: indicatorContainer; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter }
        },
        State {
            name: "left"
            AnchorChanges { target: indicatorContainer; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter }
        },
        State {
            name: "right"
            AnchorChanges { target: indicatorContainer; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
        }
    ]

    anchors.bottomMargin: margin
    anchors.topMargin: margin
    anchors.leftMargin: margin
    anchors.rightMargin: margin

    // ── Motion ───────────────────────────────────────────────────────────────
    // The row is laid out from its middle by animated numbers, so a window
    // opening or closing slides the others over instead of rebuilding them.
    readonly property int wantedCount: Math.max(visibleCount, waiting ? 1 : 0)
    property real liveCount: wantedCount
    Behavior on liveCount { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(indicatorContainer) }
    property real liveLength: dotLength
    Behavior on liveLength { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(indicatorContainer) }
    // Marks on their way out stay until they are gone.
    property int renderCount: wantedCount
    onWantedCountChanged: {
        if (wantedCount >= renderCount)
            renderCount = wantedCount;
        else
            leaveTimer.restart();
    }
    Timer {
        id: leaveTimer
        interval: Appearance.animation.elementMoveFast.duration + 40
        onTriggered: indicatorContainer.renderCount = indicatorContainer.wantedCount
    }
    function offsetFor(slot) {
        return (slot - (Math.max(1, liveCount) - 1) / 2) * (liveLength + dotSpacing);
    }

    // Waiting for the first window: one mark breathes under the icon.
    property real breath: 1
    SequentialAnimation {
        running: indicatorContainer.waiting && indicatorContainer.totalCount === 0 && !Appearance.reducedMotion
        loops: Animation.Infinite
        onStopped: indicatorContainer.breath = 1
        NumberAnimation { target: indicatorContainer; property: "breath"; to: 0.3; duration: 420; easing.type: Easing.InOutSine }
        NumberAnimation { target: indicatorContainer; property: "breath"; to: 1; duration: 420; easing.type: Easing.InOutSine }
    }

    Repeater {
        model: indicatorContainer.renderCount
        delegate: Rectangle {
            id: mark
            required property int index
            readonly property bool isOverflowHint:
                (index === 0 && indicatorContainer.hasHiddenStart) ||
                (index === indicatorContainer.visibleCount - 1 && indicatorContainer.hasHiddenEnd)
            readonly property real shrinkFactor: isOverflowHint ? 0.72 : 1.0
            property bool born: false
            Component.onCompleted: born = true
            property real grown: born && index < indicatorContainer.wantedCount ? 1 : 0
            Behavior on grown { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(mark) }

            readonly property real along: indicatorContainer.liveLength * shrinkFactor
            readonly property real across: indicatorContainer.thickness * shrinkFactor
            width: indicatorContainer.isVertical ? across : along
            height: indicatorContainer.isVertical ? along : across
            radius: Appearance.rounding.full
            x: indicatorContainer.width / 2 - width / 2 + (indicatorContainer.isVertical ? 0 : indicatorContainer.offsetFor(index))
            y: indicatorContainer.height / 2 - height / 2 + (indicatorContainer.isVertical ? indicatorContainer.offsetFor(index) : 0)
            scale: Math.max(0, grown)
            color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.4)
            opacity: (isOverflowHint ? 0.55 : 1.0) * indicatorContainer.breath
        }
    }

    // The focused window's mark, drawn over the row: its two ends travel at
    // different speeds, so it stretches toward the next window and catches up.
    readonly property int focusSlot: focusedIndex >= 0 && focusedIndex < totalCount
        ? Math.max(0, Math.min(visibleCount - 1, focusedIndex - windowStart)) : -1
    property bool _focusShown: false
    property real _focusLead: 0
    property real _focusTrail: 0
    onFocusSlotChanged: _syncFocus()
    Component.onCompleted: _syncFocus()
    function _syncFocus() {
        if (focusSlot >= 0) {
            _focusLead = focusSlot;
            _focusTrail = focusSlot;
        }
        _focusShown = focusSlot >= 0;
    }
    // Coming from another app there is nowhere to travel from.
    Behavior on _focusLead {
        enabled: indicatorContainer._focusShown
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(indicatorContainer)
    }
    Behavior on _focusTrail {
        enabled: indicatorContainer._focusShown
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration * 1.9
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
    Rectangle {
        id: focusMark
        readonly property real from: indicatorContainer.offsetFor(Math.min(indicatorContainer._focusLead, indicatorContainer._focusTrail))
        readonly property real to: indicatorContainer.offsetFor(Math.max(indicatorContainer._focusLead, indicatorContainer._focusTrail))
        readonly property real along: to - from + indicatorContainer.liveLength
        property real shown: indicatorContainer._focusShown ? 1 : 0
        Behavior on shown { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(focusMark) }
        visible: shown > 0.01
        opacity: Math.min(1, shown)
        width: indicatorContainer.isVertical ? indicatorContainer.thickness : along
        height: indicatorContainer.isVertical ? along : indicatorContainer.thickness
        radius: Appearance.rounding.full
        x: indicatorContainer.width / 2 + (indicatorContainer.isVertical ? -width / 2 : from - indicatorContainer.liveLength / 2)
        y: indicatorContainer.height / 2 + (indicatorContainer.isVertical ? from - indicatorContainer.liveLength / 2 : -height / 2)
        color: indicatorContainer.neutralColor ? Appearance.colors.colOnLayer0 : Appearance.colors.colPrimary
    }
}
