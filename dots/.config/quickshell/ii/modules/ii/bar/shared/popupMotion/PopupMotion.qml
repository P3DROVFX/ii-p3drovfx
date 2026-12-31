import QtQuick
import qs.modules.common
import "PopupMotionStyles.js" as Styles
import "PopupMotionMath.js" as Motion

/**
 * The one clock of a bar popup. The card, the glide between widgets, a change of
 * content size and every PopupSection move on it, so nothing inside the popup
 * needs a timer or an animation of its own to open and close.
 *
 * Springs, like DockMorphMotion: a popup that is closed halfway through opening
 * turns around with the position and the speed it has.
 */
Item {
    id: root
    visible: false
    width: 0
    height: 0

    /** A key of PopupMotionStyles.STYLES. */
    property string styleName: "seamless"
    readonly property var style: Styles.get(root.styleName)

    readonly property alias running: clock.running
    /** 0 or 1: where it is going. */
    property real destination: 0
    /** 0 → 1, exactly 0 and 1 only at rest. */
    property real progress: 0
    readonly property bool hasSections: root._sections.length > 0

    /** Springs and tracks; PopupStage reads its pose from here. */
    readonly property var springs: Motion.createState()

    /** Every step, after the values moved. */
    signal ticked()
    /** At rest exactly on `value` (0 or 1). */
    signal settled(real value)

    property var _sections: []
    readonly property real _pace: 1 / Math.max(0.1, Appearance.animMultiplier ?? 1)

    function animateTo(value: real): void {
        root.destination = value;
        root._rank();
        if (Appearance.reducedMotion) {
            root._rest(value);
            return;
        }
        Motion.retarget(root.springs, value);
        clock.running = true;
    }

    /** Jump there, with no signal that it settled. */
    function reset(value: real): void {
        clock.running = false;
        root.destination = value;
        root._rank();
        Motion.reset(root.springs, value);
        root._publish();
    }

    /** Offsets were left in `state` (a glide): run until they are gone. */
    function wake(): void {
        if (Appearance.reducedMotion)
            root._rest(root.destination);
        else
            clock.running = true;
    }

    // ── Sections ────────────────────────────────────────────────────────────
    function addSection(section: var): void {
        // One that shows up in a popup already open just appears.
        section.track = Motion.createSection(root.progress === 1 ? 1 : 0);
        section.progress = section.track.p;
        root._sections = root._sections.concat([section]);
        root._rank();
    }
    function removeSection(section: var): void {
        root._sections = root._sections.filter(item => item !== section);
        root._rank();
    }
    // Only what is visible takes a turn, so a hidden card leaves no gap in the wave.
    function _rank(): void {
        const shown = root._sections.filter(section => section.shown);
        shown.sort((a, b) => a.order - b.order);
        root.springs.sections = shown.map(section => section.track);
    }

    function _rest(value: real): void {
        root.reset(value);
        root.settled(value);
    }
    function _publish(): void {
        const s = root.springs;
        root.progress = clock.running
            ? Math.max(0.0001, Math.min(0.999, s.lead))
            : root.destination;
        for (const section of root._sections)
            section.progress = section.track.p;
        root.ticked();
    }

    FrameAnimation {
        id: clock
        // A late frame slows the motion down instead of making it jump.
        onTriggered: {
            const seconds = Math.min(Math.max(frameTime, 0.001), 0.025);
            if (Motion.advance(root.style, root.springs, seconds, root._pace))
                root._rest(root.destination);
            else
                root._publish();
        }
    }
}
