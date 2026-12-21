import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * One event sound: icon, name, a three-word description and a switch. The state reads
 * three ways at once: the switch, the icon (outlined in a circle while muted, filled on
 * primary in a rounded square while it sounds) and the name, which dims when muted.
 * The whole cell toggles.
 */
RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property string description: ""
    property bool isOn: false

    signal flipped(bool value)

    implicitHeight: 64
    buttonRadius: Appearance.rounding.large
    buttonRadiusPressed: Appearance.rounding.normal
    colBackground: Appearance.colors.colLayer2
    colBackgroundHover: Appearance.colors.colLayer2Hover
    colBackgroundActive: Appearance.colors.colLayer2Active
    colRipple: Appearance.colors.colLayer2Active
    Accessible.role: Accessible.CheckBox
    Accessible.name: root.label
    Accessible.description: root.description
    Accessible.checked: root.isOn
    onClicked: root.flipped(!root.isOn)

    contentItem: Item {
        RowLayout {
            anchors {
                fill: parent
                leftMargin: 12
                rightMargin: 14
            }
            spacing: 12

            Rectangle {
                implicitWidth: 40
                implicitHeight: 40
                radius: root.isOn ? Appearance.rounding.small : width / 2
                color: root.isOn ? Appearance.colors.colPrimary : Appearance.colors.colLayer3
                Behavior on radius {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.symbol
                    iconSize: 20
                    fill: root.isOn ? 1 : 0
                    color: root.isOn ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer3
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: root.label
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer2
                    opacity: root.isOn ? 1 : 0.75
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.description
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            StyledSwitch {
                Layout.alignment: Qt.AlignVCenter
                sizeScale: 0.75
                checked: root.isOn
                activeColor: Appearance.colors.colPrimary
                activeThumbColor: Appearance.colors.colOnPrimary
                inactiveColor: Appearance.colors.colSurfaceContainerHighest
                onToggled: root.flipped(checked)
            }
        }
    }
}
