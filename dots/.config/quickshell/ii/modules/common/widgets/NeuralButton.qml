import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// A button lit by two soft arcs that follow the pointer. Everything has a
// default: set `mainText`, usually `materialIcon`, and handle onClicked.
RippleButton {
    id: neuralButton

    enum Tone { Tonal, Primary, Danger }
    // How the icon answers: Lean and Lift on hover, Turn when `busy` starts.
    enum IconMotion { Still, Lean, Lift, Turn }

    property string mainText: ""
    property string materialIcon: ""
    property real iconSize: Appearance.font.pixelSize.larger
    /** The primary label's width axis; narrower where a translation has to fit a small button. */
    property real textWidth: 145
    property real textSize: primary ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.small
    property int tone: NeuralButton.Tone.Tonal
    property int iconMotion: NeuralButton.IconMotion.Still
    // A task this button started. Light circles the outline until it ends.
    property bool busy: false
    // Keeps this button's arcs stronger than those of its neighbors.
    property bool emphasized: false
    // Two normalized points along the silhouette, one per lit arc. Buttons in
    // a group take turns through the presets, so a row never looks stamped.
    property int groupIndex: 0
    property int lightIndex: groupIndex
    property vector4d lights: [
        Qt.vector4d(0.07, 0.14, 0.86, 0.94),
        Qt.vector4d(0.06, 0.20, 0.35, 1.00),
        Qt.vector4d(0.56, 0.02, 0.93, 0.19),
        Qt.vector4d(0.94, 0.80, 0.98, 0.57)
    ][lightIndex % 4]
    readonly property bool sweeping: orbit.sweeping

    // One soft glow, to point at this button once.
    function glow(): void {
        if (animationsEnabled)
            glowAnimation.restart()
    }
    // One turn of light, to acknowledge something this button handed off.
    function sweep(): void {
        orbit.sweep()
    }

    readonly property bool primary: tone === NeuralButton.Tone.Primary
    readonly property bool danger: tone === NeuralButton.Tone.Danger
    // Many hand-written themes ship an inversePrimary that is not meant for text on
    // inverseSurface (some are plain white), so it is only used where it can be read.
    readonly property color primaryText: {
        const accent = Appearance.m3colors.m3inversePrimary
        const candidates = [accent]
        if (accent.hslSaturation > 0.1)
            candidates.push(ColorUtils.colorWithLightness(accent, Appearance.m3colors.darkmode ? 0.3 : 0.8))
        candidates.push(Appearance.m3colors.m3inverseOnSurface)
        return ColorUtils.mostReadable(colBackground, candidates)
    }
    property color colText: primary ? primaryText
        : danger ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
    property color colLight: danger ? Appearance.colors.colOnErrorContainer : Appearance.colors.colPrimary
    colBackground: primary ? (Appearance.m3colors.darkmode
            ? ColorUtils.colorWithLightness(Appearance.m3colors.m3inverseSurface, 0.98)
            : Appearance.m3colors.m3inverseSurface)
        : danger ? Appearance.colors.colErrorContainer : Appearance.colors.colSecondaryContainer
    colBackgroundHover: primary ? ColorUtils.mix(colBackground, colText, 0.90)
        : danger ? Appearance.colors.colErrorContainerHover : Appearance.colors.colSecondaryContainerHover
    colBackgroundActive: primary ? ColorUtils.mix(colBackground, colText, 0.80)
        : danger ? Appearance.colors.colErrorContainerActive : ColorUtils.mix(colBackground, colText, 0.84)
    colRipple: ColorUtils.applyAlpha(colText, 0.16)

    property real minimumWidth: primary ? 192 : 0
    implicitWidth: Math.max(minimumWidth, content.implicitWidth + leftPadding + rightPadding)
    implicitHeight: 50
    horizontalPadding: primary ? 15 : 19
    buttonRadius: Math.min(height / 2, Appearance.rounding.large)
    buttonRadiusPressed: Appearance.rounding.small
    animationsEnabled: !Appearance.reducedMotion
    enabled: !busy
    opacity: enabled || sweeping ? 1 : busy ? 0.84 : 0.4
    Accessible.name: mainText

    contentItem: Item {
        id: content
        implicitWidth: label.implicitWidth + label.x
        implicitHeight: label.implicitHeight

        Item {
            id: row
            anchors.centerIn: parent
            width: label.x + label.width
            height: parent.height

            MaterialSymbol {
                id: symbol
                visible: neuralButton.materialIcon !== ""
                x: 2 * neuralButton.lean - 3 * neuralButton.lift
                y: (row.height - height) / 2 - 2 * neuralButton.lean - 3 * neuralButton.lift
                rotation: neuralButton.iconTurn - 16 * neuralButton.lift
                text: neuralButton.materialIcon
                iconSize: neuralButton.iconSize
                fill: 1
                color: neuralButton.colText
            }
            StyledText {
                id: label
                x: symbol.visible ? symbol.width + (text !== "" ? 8 : 0) : 0
                width: Math.max(0, Math.min(implicitWidth, content.width - x))
                anchors.verticalCenter: parent.verticalCenter
                text: neuralButton.mainText
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: neuralButton.textSize
                font.variableAxes: neuralButton.primary
                    ? Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 810, wdth: neuralButton.textWidth })
                    : Object.assign({}, Appearance.font.variableAxes.main, { wght: 630 })
                color: neuralButton.colText
            }
        }
    }

    // Icon motion. It only paints, so the label never moves with it.
    property real lean: animationsEnabled && iconMotion === NeuralButton.IconMotion.Lean && (hovered || visualFocus) ? 1 : 0
    Behavior on lean { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    property real lift: 0
    property real iconTurn: 0
    SequentialAnimation {
        id: liftAnimation
        NumberAnimation {
            target: neuralButton
            property: "lift"
            to: 1
            duration: Appearance.animation.elementMoveSnap.duration
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: neuralButton
            property: "lift"
            to: 0
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutBack
            easing.overshoot: 2.5
        }
    }
    NumberAnimation {
        id: turnAnimation
        target: neuralButton
        property: "iconTurn"
        from: 0
        to: 360
        duration: 2 * Appearance.animation.elementMoveEnter.duration
        easing.type: Easing.InOutCubic
    }
    onBusyChanged: if (busy && animationsEnabled && iconMotion === NeuralButton.IconMotion.Turn) turnAnimation.restart()

    // The group this button sits in, if any. See NeuralGroup.
    property NeuralGroup group: null
    Component.onCompleted: {
        let item = parent
        while (item && item.isNeuralGroup !== true)
            item = item.parent
        group = item
        item?.register(neuralButton)
    }
    Component.onDestruction: group?.unregister(neuralButton)
    onHoveredChanged: {
        group?.buttonHoverChanged(neuralButton, hovered)
        if (hovered && animationsEnabled && iconMotion === NeuralButton.IconMotion.Lift)
            liftAnimation.restart()
    }
    function clampPoint(at: point): point {
        return Qt.point(Math.max(0, Math.min(width, at.x)), Math.max(0, Math.min(height, at.y)))
    }
    // Moving the door is only invisible while the arcs are fully at one end.
    // On a quick pass they go back the way they came.
    function setDoor(at: point, open: bool): void {
        if (finish.follow < 0.06 || finish.follow > 0.94)
            finish.door = Qt.vector3d(at.x, at.y, open ? 1 : 0)
    }

    HoverHandler {
        id: tracking
        enabled: neuralButton.animationsEnabled
        onPointChanged: if (hovered) neuralButton.lightPosition = point.position
    }
    // Held on exit, so the arcs travel straight home. The first position of a
    // fresh hover lands unanimated while the arcs are still at rest.
    property point lightPosition: Qt.point(width / 2, height / 2)
    Behavior on lightPosition {
        enabled: neuralButton.animationsEnabled && finish.follow > 0.01
        PropertyAnimation {
            duration: Appearance.animation.elementMoveSnap.duration
            easing.type: Easing.OutCubic
        }
    }

    // Trigger on press so even actions that close their window get feedback.
    onDownChanged: {
        if (!down || !animationsEnabled)
            return
        glowAnimation.stop()
        flashAnimation.restart()
        const from = tracking.hovered ? tracking.point.position : Qt.point(width / 2, height / 2)
        finish.ripple(from.x, from.y)
    }
    NumberAnimation {
        id: flashAnimation
        target: finish
        property: "flash"
        from: 1
        to: 0
        duration: Appearance.animation.elementMoveEnter.duration
        easing.type: Easing.OutQuad
    }
    SequentialAnimation {
        id: glowAnimation
        NumberAnimation {
            target: finish
            property: "flash"
            to: 0.8
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: finish
            property: "flash"
            to: 0
            duration: 2 * Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.InOutQuad
        }
    }
    NeuralOrbit {
        id: orbit
        active: neuralButton.busy
        animated: neuralButton.animationsEnabled && finish.visible
    }

    // Leave RippleButton's ripple above the shader and use its solid fill on
    // renderers without shader support.
    readonly property color fillColor: down ? colBackgroundActive : hovered || visualFocus ? colBackgroundHover : colBackground
    buttonColor: finish.visible ? "transparent" : fillColor
    NeuralSurface {
        id: finish
        z: -2
        isButton: 1
        radius: neuralButton.buttonEffectiveRadius
        surface: neuralButton.fillColor
        accent: neuralButton.colLight
        ink: neuralButton.colText
        lights: neuralButton.lights
        pointer: Qt.vector2d(neuralButton.lightPosition.x, neuralButton.lightPosition.y)
        follow: tracking.hovered && neuralButton.enabled ? 1 : 0
        heat: neuralButton.down ? 1 : neuralButton.hovered || neuralButton.visualFocus ? 0.65 : 0
        phase: orbit.phase
        strength: orbit.strength
        emphasis: neuralButton.emphasized ? 1 : 0
        Behavior on emphasis {
            enabled: neuralButton.animationsEnabled
            NumberAnimation {
                duration: Appearance.animation.elementMoveEnter.duration
                easing.type: Easing.OutQuad
            }
        }
        Behavior on surface {
            enabled: neuralButton.animationsEnabled
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }
}
