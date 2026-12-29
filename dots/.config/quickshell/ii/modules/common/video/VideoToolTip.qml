pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.common.widgets

// Non-interactive tooltip matching StyledToolTipContent without importing StyledToolTip or GlobalStates.
Item {
    id: root

    property Item target: parent
    property string text: ""
    property bool active: true
    property string side: "auto" // "auto" | "top" | "bottom" | "left" | "right" | "below": bottom while it fits, flush left
    property int delay: 350
    property real gap: 6
    property real margin: 8
    property real maxTextWidth: 400
    property bool shown: false

    property var _tipHost: null
    property var _tipItem: null

    width: 0
    height: 0
    visible: false
    enabled: false

    readonly property bool shouldWait: root.active && root.text.length > 0 && root.target !== null && root.target.visible

    onShouldWaitChanged: {
        if (root.shouldWait) {
            if (root.delay <= 0)
                root._show();
            else
                showTimer.restart();
        } else {
            showTimer.stop();
            root._hide();
        }
    }

    onTextChanged: {
        if (root._tipItem) {
            root._tipItem.text = root.text;
            Qt.callLater(root._position);
        }
    }

    onSideChanged: {
        if (root._tipItem)
            Qt.callLater(root._position);
    }

    Component.onCompleted: {
        if (root.shouldWait) {
            if (root.delay <= 0)
                root._show();
            else
                showTimer.start();
        }
    }

    Component.onDestruction: {
        showTimer.stop();
        root._hide();
    }

    function _findHost(): Item {
        const t = root.target;
        if (!t)
            return null;
        const win = t.Window.window;
        if (!win)
            return null;
        if (win.Overlay && win.Overlay.overlay)
            return win.Overlay.overlay;
        return win.contentItem ?? null;
    }

    function _position(): void {
        const tip = root._tipItem;
        const host = root._tipHost;
        const t = root.target;
        if (!tip || !host || !t)
            return;

        const pt = t.mapToItem(host, 0, 0);
        const tx = pt.x;
        const ty = pt.y;
        const tw = t.width;
        const th = t.height;
        const hw = host.width;
        const hh = host.height;
        const w = Math.max(1, tip.implicitWidth);
        const h = Math.max(1, tip.implicitHeight);
        const gap = root.gap;
        const m = root.margin;

        let chosen = root.side || "auto";
        if (chosen === "auto") {
            const spaceAbove = ty - gap - m;
            const spaceBelow = hh - (ty + th) - gap - m;
            if (spaceAbove >= h)
                chosen = "top";
            else if (spaceBelow >= h)
                chosen = "bottom";
            else
                chosen = (spaceAbove >= spaceBelow) ? "top" : "bottom";
        }

        const below = chosen === "below";
        if (below)
            chosen = hh - (ty + th) - gap - m >= h ? "bottom" : "top";

        let x = 0;
        let y = 0;
        if (chosen === "right" || chosen === "left") {
            const fitsLeft = tx - gap - w >= m;
            x = tx + tw + gap;
            if (fitsLeft && (chosen === "left" || (hw > 0 && x + w > hw - m)))
                x = tx - gap - w;
            y = Math.round(ty + (th - h) / 2);
            if (hh > 0)
                y = Math.max(m, Math.min(y, hh - h - m));
        } else if (chosen === "bottom") {
            y = ty + th + gap;
            x = Math.round(tx + (tw - w) / 2);
            if (hw > 0)
                x = Math.max(m, Math.min(x, Math.max(m, hw - w - m)));
        } else {
            y = ty - gap - h;
            x = Math.round(tx + (tw - w) / 2);
            if (hw > 0)
                x = Math.max(m, Math.min(x, Math.max(m, hw - w - m)));
        }

        // Names start where the text they complete starts.
        if (below)
            x = Math.max(m, Math.min(tx, Math.max(m, hw - w - m)));

        tip.width = w;
        tip.height = h;
        tip.x = Math.round(x);
        tip.y = Math.round(y);
        if ("slideX" in tip && "slideY" in tip) {
            if (chosen === "right" || chosen === "left") {
                tip.slideX = x < tx ? 4 : -4;
                tip.slideY = 0;
            } else if (chosen === "bottom") {
                tip.slideX = 0;
                tip.slideY = -4;
            } else {
                tip.slideX = 0;
                tip.slideY = 4;
            }
        }
    }

    function _show(): void {
        if (root._tipItem || !root.shouldWait)
            return;
        const host = root._findHost();
        if (!host)
            return;
        const obj = tipComponent.createObject(host, {
            text: root.text,
            maxTextWidth: root.maxTextWidth,
            shown: false
        });
        if (!obj)
            return;
        root._tipHost = host;
        root._tipItem = obj;
        root._position();
        Qt.callLater(function () {
            if (root._tipItem === obj) {
                root._position();
                obj.shown = true;
                root.shown = true;
            }
        });
    }

    function _hide(): void {
        root.shown = false;
        const obj = root._tipItem;
        root._tipItem = null;
        root._tipHost = null;
        if (!obj)
            return;
        if (VideoStyle.reducedMotion || !obj.shown) {
            obj.destroy();
            return;
        }
        obj.closing = true;
        obj.shown = false;
    }

    Timer {
        id: showTimer
        interval: Math.max(0, root.delay)
        repeat: false
        onTriggered: root._show()
    }

    Component {
        id: tipComponent

        StyledToolTipContent {
            id: tipContent
            property real slideX: 0
            property real slideY: 0
            property bool closing: false
            z: 99999
            enabled: false
            shown: false
            opacity: shown ? 1.0 : 0.0
            transform: Translate {
                x: (VideoStyle.reducedMotion || tipContent.shown) ? 0 : tipContent.slideX
                y: (VideoStyle.reducedMotion || tipContent.shown) ? 0 : tipContent.slideY

                Behavior on x {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on y {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
            }
            Behavior on opacity {
                enabled: !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }
            onClosingChanged: {
                if (closing)
                    selfDestroyTimer.restart();
            }
            Timer {
                id: selfDestroyTimer
                interval: Math.max(20, VideoStyle.durationFast + 20)
                repeat: false
                onTriggered: tipContent.destroy()
            }
        }
    }
}
