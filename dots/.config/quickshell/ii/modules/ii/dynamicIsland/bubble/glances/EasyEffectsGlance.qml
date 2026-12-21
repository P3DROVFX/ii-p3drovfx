pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: effects
    readonly property real preferredWidth: host.diameter
    readonly property var heroItems: [effectsIcon]
    property real wheelDelta: 0

    MaterialSymbol {
        id: effectsIcon
        anchors.centerIn: parent
        text: EasyEffects.iconFor(EasyEffects.outputPreset)
        iconSize: host.glyphSize(0.54)
        fill: EasyEffects.bypassed ? 0 : 1
        color: EasyEffects.bypassed ? Appearance.colors.colSubtext : Appearance.colors.colPrimary
        opacity: EasyEffects.bypassed ? 0.6 : 1

        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    WheelHandler {
        enabled: host.interactive
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            effects.wheelDelta += event.angleDelta.y;
            if (Math.abs(effects.wheelDelta) < 120)
                return;
            EasyEffects.cyclePreset(effects.wheelDelta > 0 ? -1 : 1);
            effects.wheelDelta = 0;
        }
    }
}
