import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * One place a drag can rest or land on the Drag Assist. NeuralButton's look, lit by the drag:
 * no hover handler hears one, so the pointer comes from the drop area.
 *
 * One that `springs` opens when the drag holds still over it, a turn of light around its edge
 * telling how long, and on a plain tap.
 */
Item {
    id: target

    property string name: ""
    property string detail: ""
    /** What letting go, or holding, does here: said in place of the detail while this is lit. */
    property string promise: ""
    property string symbol: ""
    /** A comfortable fingertip on the phone, in this screen's pixels. */
    property real finger: 120
    /** The one strong action of the card. */
    property bool hero: false
    /** The workspace already on screen. */
    property bool current: false
    property bool springs: false
    property int holdTime: 450
    property int lightIndex: 0
    property alias keys: area.keys
    readonly property bool lit: area.containsDrag

    signal opened()
    signal dropped(var drop)

    readonly property color fill: target.hero
        ? (target.lit ? Appearance.colors.colPrimary : Appearance.colors.colPrimaryContainer)
        : target.lit ? Appearance.colors.colPrimaryContainer
        : target.current ? Appearance.colors.colSecondaryContainer : Appearance.colors.colSurfaceContainerHigh
    readonly property color ink: target.hero
        ? (target.lit ? Appearance.colors.colOnPrimary : Appearance.colors.colOnPrimaryContainer)
        : target.lit ? Appearance.colors.colOnPrimaryContainer
        : target.current ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
    readonly property point pointer: target.lit ? Qt.point(area.drag.x, area.drag.y) : target.lastPointer
    property point lastPointer: Qt.point(target.width / 2, target.height / 2)

    implicitWidth: target.finger
    implicitHeight: target.finger

    Accessible.role: Accessible.Button
    Accessible.name: target.name

    /** One strong place at rest; the others light up under the drag. */
    property real light: target.hero || target.lit ? 1 : 0
    Behavior on light {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(target)
    }

    Rectangle {
        anchors.fill: parent
        opacity: surface.visible ? 1 - target.light : 1
        radius: surface.radius
        color: target.fill
    }
    NeuralSurface {
        id: surface
        opacity: target.light
        isButton: 1
        radius: Math.min(target.height / 2, target.finger * 0.36)
        surface: target.fill
        accent: target.hero && target.lit ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
        ink: target.ink
        lights: [
            Qt.vector4d(0.07, 0.14, 0.86, 0.94),
            Qt.vector4d(0.06, 0.20, 0.35, 1.00),
            Qt.vector4d(0.56, 0.02, 0.93, 0.19),
            Qt.vector4d(0.94, 0.80, 0.98, 0.57)
        ][target.lightIndex % 4]
        pointer: Qt.vector2d(target.pointer.x, target.pointer.y)
        follow: target.lit ? 1 : 0
        heat: target.lit ? 1 : 0
        strength: hold.running ? 1 : 0
        emphasis: target.hero ? 1 : 0
        Behavior on surface {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(surface)
        }
    }

    // The hold: once around the edge, then it opens. The timer decides, so it also works
    // where nothing moves.
    Timer {
        id: hold
        interval: target.holdTime
        onTriggered: {
            surface.ripple(target.pointer.x, target.pointer.y);
            target.opened();
        }
    }
    NumberAnimation {
        target: surface
        property: "phase"
        running: hold.running && !Appearance.reducedMotion
        from: 0
        to: 1
        duration: target.holdTime
    }

    readonly property bool alone: target.symbol === ""
    Row {
        id: face
        anchors.centerIn: parent
        spacing: target.finger * 0.2

        Item {
            id: figure
            anchors.verticalCenter: parent.verticalCenter
            visible: !target.alone
            width: target.finger * (target.hero ? 0.86 : 0.6)
            height: width

            MaterialShape {
                anchors.fill: parent
                implicitSize: figure.width
                // Shape is state: a circle at rest, open under the drag.
                shape: target.lit ? MaterialShape.Shape.Sunny
                    : target.hero ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                color: target.hero
                    ? (target.lit ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary)
                    : target.lit ? Appearance.colors.colPrimary : ColorUtils.applyAlpha(target.ink, 0.12)
            }
            MaterialSymbol {
                anchors.centerIn: parent
                text: target.symbol
                fill: 1
                iconSize: Math.round(figure.width * 0.52)
                color: target.hero
                    ? (target.lit ? Appearance.colors.colPrimary : Appearance.colors.colOnPrimary)
                    : target.lit ? Appearance.colors.colOnPrimary : target.ink
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            readonly property real room: target.width - target.finger * 0.4 - (target.alone ? 0 : figure.width + face.spacing)

            StyledText {
                width: Math.min(implicitWidth, parent.room)
                text: target.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Appearance.font.family.title
                font.pixelSize: Math.round(target.finger * (target.alone ? 0.42 : target.hero ? 0.34 : 0.26))
                font.variableAxes: ({ "wght": target.hero || target.alone ? 800 : 700, "wdth": 108, "ROND": 100 })
                color: target.ink
            }
            StyledText {
                width: Math.min(implicitWidth, parent.room)
                visible: text !== ""
                text: target.lit && target.promise !== "" ? target.promise : target.detail
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Math.round(target.finger * 0.2)
                color: ColorUtils.applyAlpha(target.ink, 0.78)
            }
        }
    }

    TapHandler {
        enabled: target.springs
        onTapped: target.opened()
    }
    DropArea {
        id: area
        anchors.fill: parent
        keys: ["text/uri-list", "text/plain"]
        onEntered: drag => {
            drag.accept(Qt.CopyAction);
            surface.ripple(drag.x, drag.y);
            if (target.springs)
                hold.restart();
        }
        onPositionChanged: drag => target.lastPointer = Qt.point(drag.x, drag.y)
        onExited: hold.stop()
        onDropped: drop => {
            hold.stop();
            target.dropped(drop);
        }
    }
}
