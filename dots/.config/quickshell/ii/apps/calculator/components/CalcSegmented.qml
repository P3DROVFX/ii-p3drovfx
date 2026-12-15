pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

Item {
    id: root
    required property var labels
    property var icons: []
    required property int selected
    signal picked(int i)
    implicitHeight: 44
    implicitWidth: 128
    ButtonGroup {
        anchors.fill: parent
        spacing: 3
        uniformCellSizes: true
        Repeater {
            model: root.labels
            delegate: GroupButton {
                id: seg
                required property int index
                required property string modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                baseWidth: 44
                baseHeight: 44
                padding: 0
                toggled: index === root.selected
                bounce: false
                enableImplicitWidthAnimation: false
                enableImplicitHeightAnimation: false
                leftRadius: toggled || index === 0 ? 22 : CalculatorStyle.join
                rightRadius: toggled || index === 1 ? 22 : CalculatorStyle.join
                colBackground: CalculatorStyle.colSecondaryContainer
                colBackgroundToggled: CalculatorStyle.colPrimary
                colBackgroundHover: colBackground
                colBackgroundToggledHover: colBackgroundToggled
                readonly property color ink: toggled ? CalculatorStyle.colOnPrimary : CalculatorStyle.colOnSecondaryContainer
                Accessible.name: modelData
                Accessible.role: Accessible.RadioButton
                Accessible.checked: toggled
                onClicked: root.picked(index)
                contentItem: Item {
                    RowLayout {
                        objectName: "calcGroup"
                        anchors.centerIn: parent
                        spacing: 8
                        CalcSymbol {
                            visible: text !== ""
                            text: root.icons[seg.index] || ""
                            iconSize: 20
                            fill: seg.toggled ? 1 : 0
                            color: seg.ink
                        }
                        CalcText {
                            text: seg.modelData
                            Layout.alignment: Qt.AlignVCenter
                            weight: 600
                            color: seg.ink
                        }
                    }
                }
                CalcGuides {}
            }
        }
    }
}
