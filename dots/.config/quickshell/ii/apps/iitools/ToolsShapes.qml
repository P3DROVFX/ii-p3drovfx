pragma Singleton

import QtQuick
import Quickshell
import qs.modules.ii.sidebarPolicies.phone
import qs.monitor

/// The outlines things are cut to, as SVG paths in a box of 100 by 100.
Singleton {
    id: root
    /// Cut of the phone's app icons, as the person chose it for the sidebar.
    readonly property string appIcon: mask.pathFor(PhoneLink.option("phone.scrcpy.appMode.iconShape", "oneui"), 100, 100)
    property AndroidIconMask _mask: AndroidIconMask { id: mask }

    /// The Material shapes that take turns down a list.
    readonly property var turns: ["cookie9", "flower", "clover", "cookie7", "sunny", "cookie6", "burst"]
    function turn(i: int): string {
        return MonitorStyle.shapes[root.turns[i % root.turns.length]];
    }
    /// Fill and ink that take turns with them.
    function tone(i: int): var {
        return [[MonitorStyle.sc, MonitorStyle.onsc], [MonitorStyle.tc, MonitorStyle.ontc], [MonitorStyle.pc, MonitorStyle.onpc], [MonitorStyle.p, MonitorStyle.onp]][i % 4];
    }

    /// A box with a radius per corner: [topLeft, topRight, bottomRight, bottomLeft].
    function rounded(w: real, h: real, radii: var): string {
        const max = Math.min(w, h) / 2, r = [0, 1, 2, 3].map(i => Math.min(max, typeof radii === "number" ? radii : radii[i] ?? 0));
        const arc = (q, x, y) => q > 0 ? `A${q} ${q} 0 0 1 ${x} ${y}` : "";
        return `M${r[0]} 0H${w - r[1]}${arc(r[1], w, r[1])}V${h - r[2]}${arc(r[2], w - r[2], h)}H${r[3]}${arc(r[3], 0, h - r[3])}V${r[0]}${arc(r[0], r[0], 0)}Z`;
    }
}
