pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

CalcBase {
    id: root
    property string label: ""
    property string symbol: ""
    property string variant: "filled"
    property int inset: 18
    property int gap: 8
    property int iconPx: 20
    property int textPx: 15
    property int weight: 600
    property bool filled: false
    property bool trailing: false
    property string badge: ""
    property bool dot: false
    property color ink: variant === "filled" ? CalculatorStyle.colOnPrimary : variant === "tonal" ? CalculatorStyle.colOnSecondaryContainer : CalculatorStyle.colOnSurface
    property color outline: CalculatorStyle.colOutline
    Accessible.name: label
    implicitHeight: 44
    readonly property real groupWidth: group.implicitWidth
    implicitWidth: group.implicitWidth + 2 * inset
    colBackground: variant === "filled" ? CalculatorStyle.colPrimary : variant === "tonal" ? CalculatorStyle.colSecondaryContainer : "transparent"
    contentItem: Item {
        Loader {
            anchors.fill: parent
            active: root.variant === "outlined"
            sourceComponent: DashedBorder {
                radius: height / 2
                borderWidth: 1.5
                color: root.outline
            }
        }
        RowLayout {
            id: group
            objectName: "calcGroup"
            anchors.centerIn: parent
            spacing: root.gap
            layoutDirection: root.trailing ? Qt.RightToLeft : Qt.LeftToRight
            CalcSymbol {
                visible: root.symbol !== ""
                text: root.symbol
                iconSize: root.iconPx
                color: root.ink
                fill: root.filled ? 1 : 0
                Rectangle {
                    visible: root.dot
                    anchors.right: parent.right
                    anchors.top: parent.top
                    width: 8
                    height: 8
                    radius: 4
                    color: CalculatorStyle.colPrimary
                }
            }
            CalcText {
                visible: text !== ""
                Layout.alignment: Qt.AlignVCenter
                text: root.label
                size: root.textPx
                weight: root.weight
                color: root.ink
            }
            Rectangle {
                visible: root.badge !== ""
                implicitHeight: 22
                implicitWidth: Math.max(22, count.implicitWidth + 10)
                radius: 11
                color: CalculatorStyle.colOnPrimary
                CalcText {
                    id: count
                    anchors.centerIn: parent
                    size: 12
                    weight: 700
                    text: root.badge
                    color: CalculatorStyle.colPrimary
                }
            }
        }
    }
    // Preserve the visual size of chips and selectors while enlarging touch targets.
    Loader {
        anchors.centerIn: parent
        active: root.implicitHeight < 44
        width: Math.max(44, root.width)
        height: Math.max(44, root.height)
        sourceComponent: MouseArea {
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clicked()
        }
    }
}
