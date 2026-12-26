import QtQuick

// One instance per desktop strip and per group of lock toolbars. Both sides
// draw in their own windows and meet at the same distance from the
// edge. Never pass a texture (especially the password field) between windows.
QtObject {
    id: root

    required property var session
    required property string screenName
    required property bool bottom
    required property real span
    required property real thickness
    required property real inset
    property bool lockSide: false
    property bool aligned: true
    property bool available: true
    property bool shown: true

    // A workspace change, loss of hover or a fullscreen exit during lock
    // must not invent a source that wasn't on that monitor at the start.
    property bool wasShown: false
    readonly property bool trackingShown: !session.screenLocked && shown
    onTrackingShownChanged: if (!session.screenLocked) wasShown = trackingShown
    Component.onCompleted: {
        if (!lockSide) {
            wasShown = trackingShown;
            session.lockEdges = session.lockEdges.concat([root]);
        }
    }
    Component.onDestruction: {
        if (!lockSide && session)
            session.lockEdges = session.lockEdges.filter(edge => edge !== root);
    }

    // Only bars override progress for the edit preview. Its lock surface
    // is scaled by the editor, so keep the existing fade/slide there.
    property real progress: session.lockEdgeProgress
    property bool previewFade: false
    readonly property bool preview: !lockSide && progress > 0 && !session.screenLocked && session.lockEdgeProgress === 0
    readonly property bool present: available && (!session.screenLocked || wasShown)
    // Prepare an auto-hidden panel once its transition opacity has reached zero.
    // Give auto-hide back only once the real workspace is known again.
    readonly property bool holdOpen: !lockSide && (session.screenLocked
        ? (wasShown || progress === 1) : (session.lockEdgeProgress > 0 || session.workspaceRestoreInProgress))
    readonly property bool morph: lockSide
        ? screenName !== "" && (session.lockEdges ?? []).some(edge => edge && edge.screenName === screenName
            && edge.bottom === bottom && edge.aligned && edge.present)
        : aligned && present && !preview

    function smooth(x) {
        const t = Math.max(0, Math.min(1, x));
        return t * t * (3 - 2 * t);
    }

    // 0 at this side's resting pose, 1 at the other end. The broad blur
    // peak spans the short dissolve, including when a frame is skipped.
    readonly property real away: lockSide ? 1 - progress : progress
    readonly property real fold: morph ? smooth(away / 0.5) : 0
    readonly property real blur: morph ? smooth(1 - Math.abs(progress - 0.5) / 0.40) : 0
    readonly property real alpha: preview ? (previewFade ? 1 - progress : 1)
        : !lockSide && session.screenLocked && !present ? 0
        : morph ? 1 - smooth((away - 0.33) / 0.34)
        : 1 - smooth((away - 0.54) / 0.22)
    readonly property real slide: preview ? (previewFade ? 0 : progress)
        : morph ? 0 : smooth(away / 0.76)

    // Reveal a narrower strip without stretching a short notch or
    // compressing a full-width bar. Don't resize any layouts or textures.
    readonly property real visibleWidth: span - fold * Math.max(0, span - (bottom ? 520 : 160))
    readonly property bool filtering: morph && away > 0 && away < 0.67
    readonly property real shiftY: (bottom ? -1 : 1) * fold * (32 - inset - thickness / 2)
}
