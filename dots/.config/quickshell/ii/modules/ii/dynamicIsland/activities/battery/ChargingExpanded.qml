pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * The laptop charging: how full, when it will be done, and the one decision there is to
 * make about it - to stop at the limit or go all the way, this once. Where the firmware has
 * no limit to give, the first two are the card.
 */
Item {
    id: root

    readonly property real margin: 22
    readonly property bool hasLimit: ChargeLimit.canApply
    readonly property bool limited: ChargeLimit.limitOn && !ChargeLimit.fullOnce
    readonly property int target: root.limited ? ChargeLimit.chosenEnd : Battery.chargeLimitActive ? Battery.chargeLimit : 100
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real preferredExpandedHeight: root.margin + portrait.size + root.margin
        + (root.hasLimit ? limitButton.height + 16 : 0)
    implicitHeight: root.preferredExpandedHeight
    readonly property var heroItems: [portrait]

    readonly property string until: {
        DateTime.time;
        const seconds = Battery.timeToFullEffective;
        // Firmware says nothing for the first moments, and days when it barely sips.
        if (!(seconds > 0) || seconds > 24 * 3600)
            return Translation.tr("Charging");
        const at = Qt.formatTime(new Date(Date.now() + seconds * 1000), "HH:mm");
        return root.target >= 100 ? Translation.tr("Full at %1").arg(at) : Translation.tr("%1% at %2").arg(root.target).arg(at);
    }

    Component.onCompleted: ChargeLimit.watchers += 1
    Component.onDestruction: ChargeLimit.watchers -= 1

    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: ""
        symbol: "laptop_windows"
        // Square while it is told to stop, open when it goes all the way.
        shape: root.limited ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Cookie9Sided
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.preferredExpandedWidth - root.margin - x
        spacing: -2
        CardTitle {
            width: parent.width
            text: root.until
        }
        BatteryNumber {
            level: Battery.percent
            charging: true
            size: 40
            readonly property bool hovered: powerHover.hovered
            HoverHandler {
                id: powerHover
            }
            StyledToolTip {
                text: Translation.tr("%1 W").arg(Math.abs(Battery.energyRate).toFixed(1))
                extraVisibleCondition: Math.abs(Battery.energyRate) > 0.1
            }
        }
    }

    NeuralButton {
        id: limitButton
        visible: root.hasLimit
        x: root.margin
        y: root.preferredExpandedHeight - root.margin - height
        width: root.preferredExpandedWidth - 2 * root.margin
        height: 52
        tone: root.limited ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
        busy: ChargeLimit.busy
        materialIcon: root.limited ? "battery_android_full" : "battery_android_frame_shield"
        iconSize: 22
        mainText: root.limited ? Translation.tr("Charge to 100%") : Translation.tr("Stop at %1%").arg(ChargeLimit.chosenEnd)
        textWidth: 112
        textSize: Appearance.font.pixelSize.large
        onClicked: {
            portrait.nudge();
            if (root.limited)
                ChargeLimit.chargeFullOnce(true);
            else if (ChargeLimit.fullOnce)
                ChargeLimit.chargeFullOnce(false);
            else
                ChargeLimit.setEnabled(true);
        }
    }
}
