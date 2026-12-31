pragma ComponentBehavior: Bound

import QtQuick
import qs.services

/**
 * Base for the dashboard's animated icons.
 *
 * Every icon is drawn in a 24×24 design grid — the same grid Material Symbols
 * use — and scaled from there, so the geometry inside each icon can be written
 * in whole numbers and stays comparable between icons.
 *
 * The rule these icons follow: **the primary animation is always a part of the
 * glyph moving.** An arc travels outward, a wing rotates, a clapper swings, a
 * slash draws itself endpoint-first. Opacity and scale exist only to support a
 * movement that is already happening; nothing here animates by pulsing alone.
 */
Item {
    id: root

    property real iconSize: 22
    property color color: "white"
    /** Which cue channel this icon answers to. Empty = not driven by the bus. */
    property string cueChannel: ""
    /** Stroke weight in design-grid units, matched to Material Symbols' 200wt. */
    property real stroke: 2.1
    /**
     * Whether animations may run on this icon. Hosts that slide a surface
     * off-screen without flipping `visible: false` (auto-hidden bars, hidden
     * dock) bind this to false while off-screen so looping Shape animations
     * stop triggering scene-graph swaps.
     */
    property bool live: true
    readonly property bool animationsAllowed: root.live && root.visible
    /** Active continuous cue preserved across off-screen pauses so reveal resumes cleanly. */
    property string activeLoopCue: ""

    readonly property real unit: root.iconSize / 24
    /**
     * Where the glyph's ink starts and ends across its 24-unit grid, stroke
     * included. Glyphs leave different side bearings (Bluetooth is narrow,
     * Wi-Fi nearly full width), so a row spaced by the boxes looks unevenly
     * spaced; a row that trims to these reads as one rhythm.
     */
    property real inkLeft: 0
    property real inkRight: 24
    readonly property Item presenceController: {
        let candidate = root.parent;
        while (candidate) {
            if (candidate.dashboardIconPresenceController === true)
                return candidate;
            candidate = candidate.parent;
        }
        return null;
    }

    implicitWidth: root.iconSize
    implicitHeight: root.iconSize

    default property alias designContent: grid.data

    // Overridden by every icon. Kept here so the bus and lifecycle gates can call them blindly.
    function play(cue: string): void {}
    function stopAll(): void {}
    function applyRest(): void {}
    function pauseAnimations(): void {
        root.stopAll();
        root.applyRest();
    }

    onAnimationsAllowedChanged: {
        if (!root.animationsAllowed) {
            root.pauseAnimations();
        } else if (root.activeLoopCue.length > 0) {
            root.play(root.activeLoopCue);
        }
    }

    Item {
        id: grid
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: root.unit
        antialiasing: true
    }

    Connections {
        target: DashboardIconCues
        function onCue(channel, name) {
            if (root.cueChannel.length > 0 && channel === root.cueChannel)
                root.play(name);
        }
    }
}
