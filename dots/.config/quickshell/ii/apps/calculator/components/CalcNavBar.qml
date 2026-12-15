pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common

Rectangle {
    id: root
    required property string page
    required property int count
    required property string countText
    signal navigate(string target)
    color: Appearance.shellTransparent ? CalculatorStyle.colBackground : CalculatorStyle.colPane
    radius: 32
    implicitHeight: CalculatorStyle.navHeight
    readonly property int currentIndex: CalculatorStyle.ids.indexOf(page)
    readonly property real selectedWidth: tabs.count ? tabs.itemAt(currentIndex)?.implicitWidth ?? 0 : 0
    RowLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 4
        Repeater {
            id: tabs
            model: CalculatorStyle.ids
            delegate: CalcButton {
                id: tab
                required property int index
                required property string modelData
                readonly property bool current: root.page === modelData
                readonly property bool hasCount: index === 1 && root.count > 0
                Layout.fillWidth: true
                Layout.minimumWidth: 44
                Layout.preferredWidth: current ? implicitWidth : rest
                readonly property real rest: (root.width - 28 - root.selectedWidth) / 3
                Layout.preferredHeight: 48
                label: current ? CalculatorStyle.titles[index] : ""
                symbol: CalculatorStyle.icons[index]
                iconPx: 24
                textPx: 16
                gap: 10
                filled: current
                variant: current ? "filled" : "text"
                ink: current ? CalculatorStyle.colOnPrimary : CalculatorStyle.colSubtext
                badge: current && hasCount ? String(root.count) : ""
                dot: !current && hasCount
                Accessible.name: CalculatorStyle.titles[index] + (hasCount ? ", " + root.countText : "")
                onClicked: root.navigate(modelData)
                Behavior on Layout.preferredWidth {
                    enabled: !Appearance.reducedMotion
                    NumberAnimation {
                        duration: Appearance.animation.elementMove.duration
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
    }
}
