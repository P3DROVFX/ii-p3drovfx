import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// A lit card for one featured task. Children paint above the surface; give it
// an implicitHeight. Bind `busy` and `outcome` and the light does the rest.
NeuralGroup {
    id: neuralCard

    // How a task ended. Settled rests in the corners, Found meets at `target`,
    // Failed dies out and leaves the card dim.
    enum Outcome { Settled, Found, Failed }

    property bool busy: false
    // Read when `busy` clears, so it may change freely while a task runs.
    property int outcome: NeuralCard.Outcome.Settled
    // The NeuralButton that a Found outcome points at.
    property Item target: null
    // What the light shows now. It trails `outcome` until the ending plays.
    property int shownOutcome: NeuralCard.Outcome.Settled
    readonly property bool found: shownOutcome === NeuralCard.Outcome.Found
    readonly property bool failed: shownOutcome === NeuralCard.Outcome.Failed

    // Makes the background itself a button.
    property bool interactive: false
    property bool requireReleaseInside: false
    property string accessibleName: ""
    signal clicked()

    property real radius: Appearance.rounding.verylarge
    // Room beside the card before an ancestor clips it.
    property alias paintMargin: artwork.margin
    property alias sideFade: artwork.sideFade
    // Outer silhouette diffusion. Keep full soft corner diffusion on opaque
    // cards, and hold a clean rounded-rectangle alpha edge on translucent cards
    // so compositor blur / ignore_alpha does not carve a wavy cutoff.
    property real edgeDiffusion: colSurface.a < 0.99 ? 0 : 1
    // Edge anchors (x1, y1, x2, y2) for the tighter and more diffuse light.
    property alias lights: artwork.lights
    property color colSurface: defaultSurface
    readonly property color defaultSurface: Appearance.m3colors.darkmode
        ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, Appearance.m3colors.m3shadow, 0.42)
        : Appearance.m3colors.m3surfaceContainerLowest
    property color colLight: Appearance.m3colors.darkmode
        ? ColorUtils.mix(Appearance.m3colors.m3inversePrimary, Appearance.colors.colPrimary, 0.78)
        : Appearance.colors.colPrimary
    property color colDots: Appearance.m3colors.darkmode ? Appearance.colors.colPrimary : Appearance.colors.colOnPrimary

    readonly property bool motionEnabled: artwork.visible && !Appearance.reducedMotion
    // One turn of light for a handoff. sweepFinished always follows, at once
    // when there is no motion.
    readonly property bool sweeping: orbit.sweeping
    signal sweepFinished()
    function sweep(): void {
        orbit.sweep()
    }

    NeuralOrbit {
        id: orbit
        active: neuralCard.busy
        animated: neuralCard.motionEnabled
        autoStart: false
        onSweepFinished: neuralCard.sweepFinished()
    }

    // The end of a task. The traveling light splits, and both halves follow
    // the outline to where the outcome sends them. A failed one stays whole,
    // coasts a little and dies out on the way.
    property real landing: 0
    property real landingFrom: 0
    property real landingPower: 0
    property real landingAhead: 0
    property real landingBack: 0
    readonly property bool landed: !landingAnimation.running
    readonly property real landingStrength: failed ? landingPower * (1 - landing)
        : (landingPower + (1 - landingPower) * Math.min(1, landing * 4)) * Math.min(1, (1 - landing) * 4)
    ParallelAnimation {
        id: landingAnimation
        NumberAnimation {
            target: neuralCard
            property: "landing"
            from: 0
            to: 1
            duration: 3 * Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutQuad
        }
        SequentialAnimation {
            PauseAnimation { duration: 1.5 * Appearance.animation.elementMoveEnter.duration }
            ScriptAction { script: neuralCard.showOutcome() }
        }
    }
    function showOutcome(): void {
        shownOutcome = outcome
        if (found && motionEnabled)
            target?.glow()
    }
    function land(): void {
        if (!motionEnabled || sweeping || orbit.power <= 0) {
            showOutcome()
            return
        }
        const wrap = turn => turn - Math.floor(turn)
        const start = wrap(orbit.turn)
        let left = artwork.cornerPhase(false), right = artwork.cornerPhase(true)
        if (outcome === NeuralCard.Outcome.Found && target) {
            const at = target.mapToItem(neuralCard, target.width / 2, target.height / 2)
            left = right = artwork.sidePhase(at.x > width / 2, at.y)
        }
        // A failure shows from the first frame. The others wait for the light.
        shownOutcome = outcome === NeuralCard.Outcome.Failed ? outcome : NeuralCard.Outcome.Settled
        // Whichever goal comes first going forward, the other one is the
        // first going back.
        const leftFirst = wrap(left - start) < wrap(right - start)
        landing = 0
        landingFrom = start
        landingPower = orbit.power
        landingAhead = failed ? 0.07 : wrap((leftFirst ? left : right) - start)
        landingBack = wrap(start - (leftFirst ? right : left))
        landingAnimation.restart()
    }

    property bool ready: false
    onBusyChanged: {
        if (!ready)
            return
        if (!busy) {
            land()
            return
        }
        greeting.stop()
        const from = landed ? (orbit.power > 0 ? orbit.turn % 1 : 0) : artwork.phase % 1
        landingAnimation.stop()
        if (motionEnabled)
            orbit.start(from)
    }
    onOutcomeChanged: if (ready && !busy && landed) showOutcome()
    Component.onCompleted: {
        ready = true
        if (busy)
            return
        shownOutcome = outcome
        if (found && motionEnabled)
            greeting.start()
    }
    // Point at the target once, after the page has finished sliding in.
    SequentialAnimation {
        id: greeting
        PauseAnimation { duration: 1.5 * Appearance.animation.elementMoveEnter.duration }
        ScriptAction { script: neuralCard.target?.glow() }
    }

    Rectangle {
        anchors.fill: parent
        visible: !artwork.visible
        radius: neuralCard.radius
        color: neuralCard.colSurface
    }
    NeuralSurface {
        id: artwork
        radius: neuralCard.radius
        diffusion: neuralCard.edgeDiffusion
        // The shader mixes opaque RGB. Apply the surface alpha to the paint
        // alone so a translucent card keeps its content at full contrast.
        opacity: neuralCard.colSurface.a
        surface: Qt.rgba(neuralCard.colSurface.r, neuralCard.colSurface.g, neuralCard.colSurface.b, 1)
        accent: neuralCard.colLight
        ink: neuralCard.colDots
        phase: orbit.sweeping || neuralCard.landed ? orbit.phase : neuralCard.landingFrom + neuralCard.landingAhead * neuralCard.landing
        strength: orbit.sweeping || neuralCard.landed ? orbit.strength : neuralCard.landingStrength
        phase2: neuralCard.landingFrom - neuralCard.landingBack * neuralCard.landing
        strength2: orbit.sweeping || neuralCard.landed || neuralCard.failed ? 0 : neuralCard.landingStrength
        waveDuration: 2 * Appearance.animation.elementMoveEnter.duration
        vigor: neuralCard.failed && !neuralCard.busy ? 0 : 1
        Behavior on vigor {
            enabled: neuralCard.motionEnabled
            NumberAnimation {
                duration: 2 * Appearance.animation.elementMoveEnter.duration
                easing.type: Easing.InOutQuad
            }
        }
        pointer: Qt.vector2d(neuralCard.hoverPosition.x, neuralCard.hoverPosition.y)
        // The card hands its pointer light over to whichever button is
        // hovered, so a button never sits on a second glow.
        heat: background.item?.down ? 1.5 : neuralCard.hoveredButton ? 0
            : neuralCard.hovered || background.item?.visualFocus ? 0.82 : 0
    }
    Loader {
        id: background
        anchors.fill: parent
        active: neuralCard.interactive
        sourceComponent: RippleButton {
            // A second click on a disabled action would otherwise land here.
            enabled: !neuralCard.busy && !neuralCard.sweeping
            opacity: 1
            Accessible.name: neuralCard.accessibleName
            requireReleaseInside: neuralCard.requireReleaseInside
            interactionScale: 1
            animationsEnabled: !Appearance.reducedMotion
            buttonRadius: neuralCard.radius
            colBackground: "transparent"
            // With shaders, the hover tint fades out with the blurred silhouette.
            colBackgroundHover: artwork.visible ? "transparent" : ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.035)
            colBackgroundActive: artwork.visible ? "transparent" : ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.07)
            colRipple: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.15)
            onDownChanged: if (down) artwork.ripple(neuralCard.hoverPosition.x, neuralCard.hoverPosition.y)
            onClicked: neuralCard.clicked()
        }
    }
}
