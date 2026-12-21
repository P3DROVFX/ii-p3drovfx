pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    required property string title
    required property string subtitle
    required property string symbol
    property bool first: false
    property bool last: false
    property bool checked: false
    property string shapeName: "Circle"
    property bool accent: false
    property Component control
    property Component below
    property bool interactive: false
    signal flip
    implicitHeight: body.implicitHeight + 28
    color: checked ? CalculatorStyle.colSecondaryContainer : CalculatorStyle.colPane
    topLeftRadius: first ? CalculatorStyle.edge : CalculatorStyle.join
    topRightRadius: topLeftRadius
    bottomLeftRadius: last ? CalculatorStyle.edge : CalculatorStyle.join
    bottomRightRadius: bottomLeftRadius
    CalcBase {
        visible: root.interactive
        anchors.fill: parent
        Accessible.role: Accessible.CheckBox
        Accessible.name: root.title
        Accessible.checked: root.checked
        onClicked: root.flip()
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
    }
    ColumnLayout {
        id: body
        x: 14
        y: 14
        width: parent.width - 28
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Item {
                implicitWidth: 40
                implicitHeight: 40
                MaterialShape {
                    anchors.fill: parent
                    shapeString: root.shapeName
                    color: root.accent ? CalculatorStyle.colSecondaryContainer : root.shapeName !== "Circle" ? CalculatorStyle.colTertiaryContainer : CalculatorStyle.colRailRow
                    animation: NumberAnimation {
                        duration: Appearance.reducedMotion ? 0 : Appearance.animation.elementMove.duration
                        easing.type: Easing.OutCubic
                    }
                }
                CalcSymbol {
                    anchors.centerIn: parent
                    iconSize: 20
                    text: root.symbol
                    fill: root.shapeName !== "Circle" ? 1 : 0
                    color: root.accent ? CalculatorStyle.colOnSecondaryContainer : fill ? CalculatorStyle.colOnTertiaryContainer : CalculatorStyle.colSubtext
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                CalcText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.title
                    wrapMode: Text.Wrap
                    weight: 650
                    size: 16
                    color: root.checked ? CalculatorStyle.colOnSecondaryContainer : CalculatorStyle.colOnSurface
                }
                CalcText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.subtitle
                    wrapMode: Text.Wrap
                    size: 13
                    color: root.checked ? CalculatorStyle.colOnSecondaryContainer : CalculatorStyle.colSubtext
                }
            }
            Loader {
                visible: !!item
                sourceComponent: root.control
            }
        }
        Loader {
            visible: !!item
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.leftMargin: body.width >= 342 ? 52 : 0
            sourceComponent: root.below
        }
    }
}
