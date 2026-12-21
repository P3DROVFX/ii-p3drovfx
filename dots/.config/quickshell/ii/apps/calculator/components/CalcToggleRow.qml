pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

CalcSettingsRow {
    id: root
    required property string onShape
    interactive: true
    shapeName: checked ? onShape : "Circle"
    control: StyledSwitch {
        sizeScale: 1
        checked: root.checked
        checkable: false
        indicator: Rectangle {
            width: root.checked ? 24 : 16
            height: width
            radius: width / 2
            x: root.checked ? 24 : 8
            anchors.verticalCenter: parent.verticalCenter
            color: root.checked ? CalculatorStyle.colSecondaryContainer : CalculatorStyle.colSubtext
            Behavior on x {
                enabled: !Appearance.reducedMotion
                NumberAnimation {
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Easing.OutCubic
                }
            }
        }
        Accessible.name: root.title
        activeColor: CalculatorStyle.colOnSecondaryContainer
        activeThumbColor: CalculatorStyle.colSecondaryContainer
        inactiveColor: CalculatorStyle.colField
        inactiveThumbColor: CalculatorStyle.colSubtext
        onClicked: root.flip()
    }
}
