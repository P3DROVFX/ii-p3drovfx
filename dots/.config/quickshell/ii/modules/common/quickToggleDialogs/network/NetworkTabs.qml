pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

RowLayout {
    id: root
    required property var labels
    required property int section
    property bool showMiddle: true
    property int widerTab: 1
    signal selected(int index)

    Layout.fillWidth: true
    spacing: 3

    Repeater {
        model: root.labels
        delegate: RippleButton {
            id: tab
            required property int index
            required property string modelData
            visible: index !== 1 || root.showMiddle
            Layout.fillWidth: true
            Layout.preferredWidth: index === root.widerTab ? 120 : 96
            Layout.minimumWidth: 0
            implicitHeight: 40
            padding: 0
            toggled: root.section === index
            buttonRadius: Appearance.rounding.full
            animationsEnabled: !Appearance.reducedMotion
            property real innerRadius: toggled || down ? Math.min(height / 2, buttonRadius) : Appearance.rounding.verysmall
            Behavior on innerRadius {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            topLeftRadius: index === 0 ? buttonRadius : innerRadius
            bottomLeftRadius: topLeftRadius
            topRightRadius: index === 2 ? buttonRadius : innerRadius
            bottomRightRadius: topRightRadius
            colBackground: Appearance.colors.colSurfaceContainerHighest
            colBackgroundHover: Appearance.colors.colSurfaceContainerHighestHover
            colBackgroundActive: Appearance.colors.colSurfaceContainerHighestActive
            colRipple: toggled ? Appearance.colors.colPrimaryActive : colBackgroundActive
            Accessible.name: modelData
            Accessible.role: Accessible.PageTab
            Accessible.selected: toggled
            contentItem: StyledText {
                text: tab.modelData
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.variableAxes: ({ "wght": 600 })
                horizontalAlignment: Text.AlignHCenter
                color: tab.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
                Behavior on color {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
            }
            onClicked: root.selected(index)
        }
    }
}
