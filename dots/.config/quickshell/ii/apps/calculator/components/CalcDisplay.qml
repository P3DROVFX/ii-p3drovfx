pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import QtQuick.Controls
import "../logic/CalculatorLogic.js" as CL

Rectangle {
    id: root
    required property bool wide
    required property bool sci
    required property string angle
    required property string line1
    required property string line2
    required property string last
    required property bool done
    required property bool error
    required property bool copied
    signal toggle
    signal reuse
    signal copy
    radius: CalculatorStyle.card
    color: CalculatorStyle.colPrimaryContainer
    CalcOrnament {
        diameter: root.wide ? 420 : 300
        rightOverhang: root.wide ? 120 : 96
        topOverhang: root.wide ? 150 : 110
    }
    TapHandler {
        onLongPressed: root.copy()
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: root.wide ? 28 : 20
        anchors.rightMargin: anchors.leftMargin
        anchors.topMargin: root.height < 160 ? 4 : root.wide ? 18 : 14
        anchors.bottomMargin: root.height < 160 ? 6 : root.wide ? 22 : 18
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 8
            CalcButton {
                visible: root.sci
                implicitHeight: 32
                label: root.angle.toUpperCase()
                textPx: 12
                weight: 700
                inset: 12
                ink: CalculatorStyle.colOnPrimaryContainer
                colBackground: Qt.alpha(ink, 0.18)
                onClicked: root.toggle()
            }
            CalcBase {
                id: previous
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                Accessible.name: root.last
                onClicked: root.reuse()
                contentItem: CalcText {
                    text: root.last
                    size: root.wide ? 15 : 14
                    horizontalAlignment: Text.AlignRight
                    color: CalculatorStyle.colOnPrimaryContainer
                }
            }
        }
        Item {
            Layout.fillHeight: true
            Layout.minimumHeight: 0
        }
        CalcText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.minimumHeight: 0
            Layout.maximumHeight: Math.max(32, root.height - 48 - (secondary.visible ? secondary.height : 0) - (root.height >= 160 ? 32 : 0))
            horizontalAlignment: Text.AlignRight
            text: root.line1
            color: CalculatorStyle.colOnPrimaryContainer
            lineHeightMode: Text.FixedHeight
            lineHeight: Math.ceil(size * 1.15)
            wrapMode: Text.WrapAnywhere
            maximumLineCount: root.done ? 1 : 2
            elide: Text.ElideLeft
            size: root.done ? (root.wide ? 24 : 20) : Math.min(root.height < 160 ? 36 : 64, CL.sizeFor(text, root.wide ? 64 : 52, 28, root.wide ? 16 : 12))
        }
        CalcText {
            id: secondary
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            visible: root.line2 !== ""
            text: root.line2
            horizontalAlignment: Text.AlignRight
            color: CalculatorStyle.colOnPrimaryContainer
            elide: Text.ElideLeft
            size: root.done ? Math.min(root.height < 160 ? 40 : 72, CL.sizeFor(text, root.wide ? 72 : 56, 30, root.wide ? 14 : 11)) : root.error ? 20 : root.wide ? 28 : 24
            weight: 700
            lineHeightMode: Text.FixedHeight
            lineHeight: Math.ceil(size * 1.1)
            font.variableAxes: root.done && text.length > 14 ? CalculatorStyle.digits : ({
                    "wght": 700
                })
            font.letterSpacing: -1
        }
    }
    ToolTip.visible: copied
    ToolTip.text: Translation.tr("Copied")
}
