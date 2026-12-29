import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls

/**
 * A button with ripple effect similar to in Material Design.
 */
Button {
    id: root
    // The inner MouseArea owns pointer input and follows this flag. Controls
    // default it to false, which otherwise suppresses both the hand cursor
    // and the hover state used by tooltips for every ordinary button.
    hoverEnabled: true
    property bool toggled
    property string buttonText
    property bool pointingHandCursor: true
    property real buttonRadius: Appearance?.rounding?.small ?? 4
    property real buttonRadiusPressed: buttonRadius
    property real buttonEffectiveRadius: root.down ? root.buttonRadiusPressed : root.buttonRadius
    readonly property bool isPressed: root.down
    property int rippleDuration: 1200
    property bool rippleEnabled: true
    // Some dense, static widgets do not need any motion. Keep the animated
    // Material behavior as the default, while allowing those widgets to opt
    // out without duplicating the button implementation.
    property bool animationsEnabled: true
    property bool radiusBehaviorEnabled: true
    property bool opacityBehaviorEnabled: true
    property bool scaleBehaviorEnabled: true
    property real visualScale: 1.0
    property var downAction
    property var releaseAction
    property var altAction
    property var middleClickAction
    property var backClickAction
    property var enteredAction
    property var exitedAction
    property var pressedAction
    property var positionChangedAction
    property var canceledAction
    // Opt in for controls where dragging off the button cancels the command.
    property bool requireReleaseInside: false

    property bool useDynamicRadius: false

    // Filled in once per container by GroupLayout.js; see GroupPosition.qml.
    // Only rows with a dynamic radius get one: most buttons never need it.
    property GroupPosition groupPosition: null
    readonly property bool groupSettled: groupPosition?.settled ?? false
    readonly property int itemIndex: useDynamicRadius ? (groupPosition?.index ?? 0) : 0
    readonly property int totalItems: useDynamicRadius ? (groupPosition?.count ?? 1) : 1

    property bool isFirst: useDynamicRadius ? (groupPosition?.isFirst ?? true) : false
    property bool isLast: useDynamicRadius ? (groupPosition?.isLast ?? true) : false

    readonly property bool prevIsPressed: useDynamicRadius && (groupPosition?.previousPressed ?? false)
    readonly property bool nextIsPressed: useDynamicRadius && (groupPosition?.nextPressed ?? false)

    // The group position and the animated corners of a dynamic-radius button,
    // built together and only for those buttons: four radius Behaviors on every
    // button cost ~7 KB each, and almost none of them ever has a dynamic radius.
    property QtObject dynamicRadius: null
    function ensureGroupPosition() {
        if (root.useDynamicRadius && !root.dynamicRadius) {
            root.dynamicRadius = dynamicRadiusComponent.createObject(root);
            root.groupPosition = root.dynamicRadius.position;
        }
    }

    onUseDynamicRadiusChanged: root.ensureGroupPosition()
    Component.onCompleted: root.ensureGroupPosition()

    Component {
        id: dynamicRadiusComponent
        QtObject {
            id: motion
            readonly property GroupPosition position: GroupPosition {
                item: root
                enabled: root.useDynamicRadius
            }
            readonly property bool animate: root.animationsEnabled && root.useDynamicRadius && root.groupSettled
            property real topLeft: (root.isPressed || root.prevIsPressed) ? root.rFull : (root.isFirst ? Appearance?.rounding?.large ?? 23 : Appearance?.rounding?.verysmall ?? 4)
            property real topRight: (root.isPressed || root.prevIsPressed) ? root.rFull : (root.isHorizontalLayout ? (root.isLast ? Appearance?.rounding?.large ?? 23 : Appearance?.rounding?.verysmall ?? 4) : (root.isFirst ? Appearance?.rounding?.large ?? 23 : Appearance?.rounding?.verysmall ?? 4))
            property real bottomLeft: (root.isPressed || root.nextIsPressed) ? root.rFull : (root.isHorizontalLayout ? (root.isFirst ? Appearance?.rounding?.large ?? 23 : Appearance?.rounding?.verysmall ?? 4) : (root.isLast ? Appearance?.rounding?.large ?? 23 : Appearance?.rounding?.verysmall ?? 4))
            property real bottomRight: (root.isPressed || root.nextIsPressed) ? root.rFull : (root.isLast ? Appearance?.rounding?.large ?? 23 : Appearance?.rounding?.verysmall ?? 4)
            Behavior on topLeft {
                enabled: motion.animate
                NumberAnimation {
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }
            Behavior on topRight {
                enabled: motion.animate
                NumberAnimation {
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }
            Behavior on bottomLeft {
                enabled: motion.animate
                NumberAnimation {
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }
            Behavior on bottomRight {
                enabled: motion.animate
                NumberAnimation {
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }
        }
    }

    /// Which way a connected group runs, when the parent's type cannot say: a GridLayout
    /// that flips between a row and a column. Left undefined, the parent decides.
    property var groupHorizontal: undefined

    readonly property bool isHorizontalLayout: {
        if (root.groupHorizontal !== undefined)
            return root.groupHorizontal === true;
        var p = parent;
        if (!p)
            return false;
        var pStr = p.toString();
        return (pStr.indexOf("RowLayout") !== -1 || pStr.indexOf("Row") !== -1) && pStr.indexOf("Column") === -1;
    }

    readonly property real rFull: useDynamicRadius ? (Appearance?.rounding?.scale === 0 ? 0 : Math.min(height / 2, Appearance?.rounding?.large ?? 23)) : buttonEffectiveRadius

    property real topLeftRadius: useDynamicRadius && dynamicRadius ? dynamicRadius.topLeft : buttonEffectiveRadius
    property real topRightRadius: useDynamicRadius && dynamicRadius ? dynamicRadius.topRight : buttonEffectiveRadius
    property real bottomLeftRadius: useDynamicRadius && dynamicRadius ? dynamicRadius.bottomLeft : buttonEffectiveRadius
    property real bottomRightRadius: useDynamicRadius && dynamicRadius ? dynamicRadius.bottomRight : buttonEffectiveRadius

    property color colBackground: ColorUtils.transparentize(Appearance?.colors.colLayer1Hover, 1) || "transparent"
    // A solid fill answers in its own colour. The layer tones only suit a button without one:
    // on a primary button they swapped the fill for the card's, under text meant for primary.
    readonly property bool solidBackground: colBackground.a > 0.9
    function solidState(amount: real): color {
        const ink = colBackground.hslLightness > 0.5 ? 0 : 1;
        return ColorUtils.mix(colBackground, Qt.rgba(ink, ink, ink, colBackground.a), 1 - amount);
    }
    property color colBackgroundHover: solidBackground ? solidState(0.08) : (Appearance?.colors.colLayer1Hover ?? "#E5DFED")
    property color colBackgroundActive: solidBackground ? solidState(0.16) : (Appearance?.colors.colLayer1Active ?? colBackgroundHover)
    property color colBackgroundToggled: Appearance?.colors.colPrimary ?? "#65558F"
    property color colBackgroundToggledHover: Appearance?.colors.colPrimaryHover ?? "#77699C"
    property color colBackgroundToggledActive: Appearance?.colors.colPrimaryActive ?? colBackgroundToggledHover
    property color colRipple: solidBackground ? solidState(0.2) : (Appearance?.colors.colLayer1Active ?? "#D6CEE2")
    property color colRippleToggled: Appearance?.colors.colPrimaryActive ?? "#D6CEE2"
    property real borderWidth: 0
    property color borderColor: Appearance?.colors.colOutline ?? "transparent"

    Behavior on buttonEffectiveRadius {
        enabled: root.animationsEnabled && root.radiusBehaviorEnabled
        animation: Appearance?.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    opacity: root.enabled ? 1 : 0.4
    property color buttonColor: ColorUtils.transparentize(root.toggled ? (root.down ? colBackgroundToggledActive : (root.hovered ? colBackgroundToggledHover : colBackgroundToggled)) : (root.down ? colBackgroundActive : (root.hovered ? colBackgroundHover : colBackground)), root.enabled ? 0 : 0)
    property color rippleColor: root.toggled ? colRippleToggled : colRipple

    Behavior on opacity {
        enabled: root.animationsEnabled && root.opacityBehaviorEnabled
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    property real interactionScale: root.animationsEnabled
        ? (root.down ? 0.96 : (root.hovered ? 1.01 : 1.0))
        : 1.0
    scale: root.interactionScale * root.visualScale
    Behavior on interactionScale {
        enabled: root.animationsEnabled && root.scaleBehaviorEnabled
        NumberAnimation {
            duration: 150
            easing.type: Easing.OutQuad
        }
    }

    // Everything the ripple needs (the growing gradient, its two animations and
    // the rounded-corner mask) is built on the first press: ~28 KB per button,
    // and most buttons are never pressed.
    property bool rippleEverStarted: false

    function startRipple(x, y) {
        if (!root.animationsEnabled)
            return;
        root.rippleEverStarted = true;
        const layer = rippleLoader.item;
        if (!layer)
            return;
        const stateY = buttonBackground.y;
        const dist = (ox, oy) => ox * ox + oy * oy;
        const stateEndY = stateY + buttonBackground.height;
        layer.start(x, y - stateY, Math.sqrt(Math.max(dist(0, stateY), dist(0, stateEndY), dist(width, stateY), dist(width, stateEndY))));
    }

    function fadeRipple() {
        if (rippleLoader.item)
            rippleLoader.item.fade();
    }

    component RippleAnim: NumberAnimation {
        duration: rippleDuration
        easing.type: Appearance?.animation.elementMoveEnter.type
        easing.bezierCurve: Appearance?.animationCurves.standardDecel
    }

    // The cursor belongs to the topmost item under the pointer, and a caller's
    // label or icon lands in `data` after this component's own children — so it
    // outranks the MouseArea below and the button kept the arrow. This claims
    // the hand by z instead. `Qt.NoButton` keeps it out of the way of every
    // real click, and it stays out of hover so the button's own hover, ripple
    // and tooltip are untouched.
    MouseArea {
        z: 9999
        anchors.fill: parent
        enabled: root.pointingHandCursor && root.enabled
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        cursorShape: Qt.PointingHandCursor
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: root.hoverEnabled
        cursorShape: root.pointingHandCursor ? Qt.PointingHandCursor : Qt.ArrowCursor
        // Only controls with an explicit side-button action should consume
        // it. Other buttons leave the gesture available to SettingsWindow's
        // local history handler without depending on a global singleton.
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | (root.backClickAction ? Qt.BackButton | Qt.ExtraButton1 : Qt.NoButton)
        onEntered: {
            if (root.enteredAction)
                root.enteredAction();
        }
        onExited: {
            if (root.exitedAction)
                root.exitedAction();
        }
        onPressed: event => {
            if (event.button === Qt.RightButton) {
                if (root.altAction)
                    root.altAction(event);
                return;
            }
            if (event.button === Qt.MiddleButton) {
                if (root.middleClickAction)
                    root.middleClickAction();
                return;
            }
            if (event.button === Qt.BackButton || event.button === Qt.ExtraButton1) {
                if (root.backClickAction)
                    root.backClickAction(event);
                return;
            }
            root.down = true;
            longPressTimer.fired = false;
            if (root.altAction && PanelFamily.touchFirst)
                longPressTimer.restart();
            if (root.pressedAction)
                root.pressedAction(event);
            if (root.downAction)
                root.downAction();
            if (!root.rippleEnabled || !root.animationsEnabled)
                return;
            const {
                x,
                y
            } = event;
            startRipple(x, y);
        }
        onReleased: event => {
            root.down = false;
            longPressTimer.stop();
            if (event.button != Qt.LeftButton)
                return;
            // The long press already did the alt action; the release that ends it must not
            // also fire the primary one, or opening a quick toggle's settings would toggle
            // it on the way in.
            // Fade first: an action that closes the page destroys this button
            if (root.rippleEnabled && root.animationsEnabled)
                root.fadeRipple();
            if (root.requireReleaseInside && !root.contains(Qt.point(event.x, event.y))) {
                if (root.canceledAction)
                    root.canceledAction(event);
                return;
            }
            if (longPressTimer.fired) {
                // Run the alt action on release, not when the timer fires. Opening a dialog
                // while the finger is still down put its scrim under that finger, and the
                // release then dismissed what had just opened.
                if (root.altAction)
                    root.altAction();
                return;
            }
            if (root.releaseAction)
                root.releaseAction();
            root.click();
        }
        // A finger has no right button. Everywhere the desktop shell says "right-click to
        // configure" — a quick toggle's settings dialog, most of all — a touch-first family
        // has no way in at all, so the same action is reachable by holding, which is what
        // Android uses for exactly this. Armed only when there IS an alt action, so nothing
        // else grows a hidden gesture.
        Timer {
            id: longPressTimer
            property bool fired: false
            interval: 500
            onTriggered: {
                // Only arms the release. The press visual drops so the hold reads as
                // "something happened" even though the action waits for the finger to lift.
                longPressTimer.fired = true;
                root.down = false;
            }
        }

        // The MouseArea replaces Button's built-in pointer handling, so its
        // double-click must be forwarded explicitly just like clicked above.
        onDoubleClicked: event => {
            if (event.button === Qt.LeftButton)
                root.doubleClicked();
        }
        onPositionChanged: event => {
            if (root.positionChangedAction)
                root.positionChangedAction(event);
        }
        onCanceled: event => {
            root.down = false;
            longPressTimer.stop();
            if (root.canceledAction)
                root.canceledAction(event);
            if (!root.rippleEnabled)
                return;
            root.fadeRipple();
        }
    }

    background: Rectangle {
        id: buttonBackground
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
        implicitHeight: 30
        color: root.buttonColor
        // The corners are drawn by the rectangle itself; only the ripple, once it
        // exists, goes through a rounded mask (see rippleLoader).
        antialiasing: true
        border.width: root.borderWidth
        border.color: root.borderColor
        Behavior on color {
            enabled: root.animationsEnabled
            animation: Appearance?.animation.elementMoveFast.colorAnimation.createObject(this)
        }
        Loader {
            id: rippleLoader
            anchors.fill: parent
            active: root.rippleEverStarted
            sourceComponent: Item {
                id: rippleLayer

                function start(x, y, radius) {
                    rippleFadeAnim.complete();
                    rippleAnim.x = x;
                    rippleAnim.y = y;
                    rippleAnim.radius = radius;
                    rippleAnim.restart();
                }
                function fade() {
                    rippleFadeAnim.restart();
                }

                // The mask only clips the ripple to the rounded corners, so the layer
                // runs only while a ripple is actually painted.
                layer.enabled: root.animationsEnabled && root.rippleEnabled && ripple.rippling
                layer.samples: 8
                layer.smooth: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: rippleLayer.width
                        height: rippleLayer.height
                        topLeftRadius: root.topLeftRadius
                        topRightRadius: root.topRightRadius
                        bottomLeftRadius: root.bottomLeftRadius
                        bottomRightRadius: root.bottomRightRadius
                        antialiasing: true
                    }
                }

                RippleAnim {
                    id: rippleFadeAnim
                    duration: rippleDuration * 2
                    target: ripple
                    property: "opacity"
                    to: 0
                }

                SequentialAnimation {
                    id: rippleAnim
                    property real x
                    property real y
                    property real radius
                    PropertyAction {
                        target: ripple
                        property: "x"
                        value: rippleAnim.x
                    }
                    PropertyAction {
                        target: ripple
                        property: "y"
                        value: rippleAnim.y
                    }
                    PropertyAction {
                        target: ripple
                        property: "opacity"
                        value: 1
                    }
                    RippleAnim {
                        target: ripple
                        properties: "implicitWidth,implicitHeight"
                        from: 0
                        to: rippleAnim.radius * 2
                    }
                }

                Item {
                    id: ripple
                    width: ripple.implicitWidth
                    height: ripple.implicitHeight
                    opacity: 0
                    visible: root.animationsEnabled && ripple.rippling
                    readonly property bool rippling: opacity > 0 && width > 0 && height > 0
                    Behavior on opacity {
                        enabled: root.animationsEnabled
                        animation: Appearance?.animation.elementMoveFast.colorAnimation.createObject(this)
                    }
                    RadialGradient {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: root.rippleColor
                            }
                            GradientStop {
                                position: 0.3
                                color: root.rippleColor
                            }
                            GradientStop {
                                position: 0.5
                                color: Qt.rgba(root.rippleColor.r, root.rippleColor.g, root.rippleColor.b, 0)
                            }
                        }
                    }
                    transform: Translate {
                        x: -ripple.width / 2
                        y: -ripple.height / 2
                    }
                }
            }
        }
    }

    contentItem: StyledText {
        text: root.buttonText
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}
