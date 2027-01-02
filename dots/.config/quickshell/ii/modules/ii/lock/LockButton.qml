pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * A round button of the lock styles, with a symbol, a text or both. A new symbol takes the
 * place of the old one in motion. It never takes the keyboard from the password.
 */
RippleButton {
    id: root

    required property string label
    property string symbol: ""
    // Something it started is still going on.
    property bool busy: false
    property real size: 56
    property real symbolSize: root.size * 0.5
    property real textSize: root.size * 0.34
    property color color: Appearance.m3colors.m3surfaceContainerHigh
    property color ink: Appearance.colors.colOnSurface
    property bool showTip: false

    implicitHeight: root.size
    implicitWidth: root.buttonText === "" ? root.size : content.implicitWidth + root.size * 0.64
    padding: 0
    focusPolicy: Qt.NoFocus
    requireReleaseInside: true
    Accessible.name: root.label

    colBackground: root.color
    buttonRadius: Math.min(Appearance.rounding.full, root.size / 2)
    interactionScale: Appearance.reducedMotion || !root.hoverEnabled ? 1 : root.down ? 0.9 : root.hovered ? 1.06 : 1
    // The styles fade their buttons on the lock's own clock.
    opacityBehaviorEnabled: false
    scaleBehaviorEnabled: !Appearance.reducedMotion
    Behavior on colBackground {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }
    Behavior on implicitWidth {
        enabled: root.ready && !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
    }

    property bool ready: false
    property string drawnSymbol: ""
    Component.onCompleted: {
        root.drawnSymbol = root.symbol;
        root.ready = true;
    }
    onSymbolChanged: {
        if (!root.ready)
            return;
        if (Appearance.reducedMotion || root.drawnSymbol === "" || root.symbol === "")
            root.drawnSymbol = root.symbol;
        else
            swap.restart();
    }
    SequentialAnimation {
        id: swap
        ParallelAnimation {
            NumberAnimation { target: glyph; property: "scale"; to: 0.3; duration: 90 * Appearance.animMultiplier; easing.type: Easing.InSine }
            NumberAnimation { target: glyph; property: "opacity"; to: 0; duration: 90 * Appearance.animMultiplier; easing.type: Easing.InSine }
        }
        ScriptAction { script: root.drawnSymbol = root.symbol }
        ParallelAnimation {
            NumberAnimation {
                target: glyph
                property: "scale"
                to: 1
                duration: Appearance.animation.elementMoveSmall.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
            }
            NumberAnimation { target: glyph; property: "opacity"; to: 1; duration: 120 * Appearance.animMultiplier; easing.type: Easing.OutSine }
        }
    }

    contentItem: Item {
        Row {
            id: content
            anchors.centerIn: parent
            spacing: root.size * 0.13
            opacity: root.busy ? 0 : 1
            scale: root.busy ? 0.4 : 1
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            Behavior on scale {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
            }
            MaterialSymbol {
                id: glyph
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.drawnSymbol
                iconSize: root.symbolSize
                fill: 1
                color: root.ink
            }
            StyledText {
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.buttonText
                color: root.ink
                font.pixelSize: root.textSize
                font.variableAxes: ({ "wght": 650, "ROND": 100 })
            }
        }
        Loader {
            id: waiting
            anchors.centerIn: parent
            active: root.busy || opacity > 0.01
            opacity: root.busy ? 1 : 0
            scale: root.busy ? 1 : 0.4
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            Behavior on scale {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
            }
            sourceComponent: MaterialLoadingIndicator {
                implicitSize: root.size * 0.74
                color: "transparent"
                shapeColor: root.ink
                loading: root.busy
                live: !Appearance.reducedMotion
            }
        }
    }

    // A lock has no overlay window: the tip stays in its surface.
    StyledToolTipContent {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.bottom
        anchors.topMargin: 8
        shown: root.showTip && root.hovered && root.label !== ""
        text: root.label
        z: 10
    }
}
