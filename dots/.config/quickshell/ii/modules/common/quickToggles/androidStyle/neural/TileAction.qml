import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// Icon buttons keep their full name for keyboard and assistive technology.
NeuralButton {
    id: root

    required property string label
    property bool showLabel: false
    Accessible.name: label
    requireReleaseInside: true
    mainText: showLabel ? label : ""
    iconMotion: NeuralButton.IconMotion.Lift
    iconSize: Math.round(Math.min(28, height * 0.57))
    textSize: Math.round(Math.min(Appearance.font.pixelSize.normal, height * 0.39))
    textWidth: 108
    minimumWidth: height
    implicitHeight: 36
    horizontalPadding: showLabel ? 10 : 0
    verticalPadding: 0

    StyledToolTip {
        text: root.label
        extraVisibleCondition: !root.showLabel
    }
}
