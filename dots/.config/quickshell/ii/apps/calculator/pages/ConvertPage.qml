pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.calculator.components
import "../logic/CalculatorLogic.js" as CL

Item {
    id: root
    property bool wide: false
    property Item pickerAnchor
    readonly property int padWidth: wide ? Math.min(404, width * 0.43) : width
    readonly property real padHeight: wide ? height : Math.min(CalculatorStyle.keyMax * 4 + 24, height - 366 - 12)
    function reveal() {
        const chip = chips.itemAt(CalculatorService.convCat);
        if (!chip || wide)
            return;
        strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, Math.min(chip.x, Math.max(strip.contentX, chip.x + chip.width + 4 - strip.width))));
    }
    onWidthChanged: Qt.callLater(reveal)
    Component.onCompleted: Qt.callLater(reveal)
    Item {
        id: left
        width: parent.width - (root.wide ? root.padWidth + 12 : 0)
        height: root.wide ? parent.height : parent.height - root.padHeight - 12
        Flickable {
            id: strip
            width: parent.width
            height: root.wide ? flow.implicitHeight : 44
            contentWidth: root.wide ? width : flow.childrenRect.width + 4
            contentHeight: height
            clip: !root.wide
            interactive: !root.wide
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            TouchpadScrollHandler {
                flickable: strip
                orientation: Qt.Horizontal
                forceEnabled: !root.wide
            }
            Flow {
                id: flow
                x: root.wide ? 0 : 2
                y: x
                width: root.wide ? strip.width : undefined
                spacing: 8
                Repeater {
                    id: chips
                    model: CalculatorService.categories
                    delegate: CalcChip {
                        required property int index
                        required property var modelData
                        selected: index === CalculatorService.convCat
                        label: modelData.name === "Time" && Translation.languageCode === "pt_BR" ? Translation.tr("Duration") : Translation.tr(modelData.name)
                        symbol: modelData.icon
                        onClicked: {
                            CalculatorService.setCategory(index);
                            root.reveal();
                        }
                    }
                }
            }
        }
        Item {
            id: cards
            y: strip.height + 12
            width: parent.width
            height: parent.height - y - 30
            Repeater {
                model: 2
                delegate: Rectangle {
                    id: card
                    required property int index
                    readonly property bool from: index === 0
                    readonly property var unit: from ? CalculatorService.conversion.from : CalculatorService.conversion.to
                    readonly property color ink: from ? CalculatorStyle.colOnPrimaryContainer : CalculatorStyle.colOnSurface
                    readonly property color sub: from ? ink : CalculatorStyle.colSubtext
                    width: cards.width
                    height: (cards.height - 8) / 2
                    y: index * (height + 8)
                    color: from ? CalculatorStyle.colPrimaryContainer : CalculatorStyle.colPane
                    radius: CalculatorStyle.card
                    Loader {
                        active: root.wide && card.from
                        anchors.fill: parent
                        sourceComponent: CalcOrnament {
                            diameter: 320
                            rightOverhang: 90
                            topOverhang: 120
                        }
                    }
                    Item {
                        anchors.fill: parent
                        anchors.leftMargin: root.wide ? 24 : 20
                        anchors.rightMargin: anchors.leftMargin
                        anchors.topMargin: root.wide ? 20 : 16
                        anchors.bottomMargin: anchors.topMargin
                        CalcText {
                            height: 36
                            text: (card.from ? Translation.tr("From") : Translation.tr("To")).toUpperCase()
                            size: 12
                            weight: 700
                            color: card.sub
                        }
                        CalcButton {
                            id: selector
                            anchors.right: parent.right
                            implicitHeight: 36
                            label: CalculatorStyle.unitName(card.unit[0])
                            ink: card.ink
                            colBackground: card.from ? Qt.alpha(ink, 0.18) : CalculatorStyle.colRailRow
                            symbol: "unfold_more"
                            trailing: true
                            iconPx: 18
                            textPx: 14
                            gap: 6
                            inset: 12
                            onClicked: {
                                root.pickerAnchor = selector;
                                CalculatorService.openUnitPicker(card.from ? "unitFrom" : "unitTo");
                            }
                        }
                        RowLayout {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            spacing: 8
                            CalcText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.alignment: Qt.AlignBaseline
                                text: card.from ? CalculatorService.fromText : CalculatorService.converted
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideLeft
                                color: card.ink
                                weight: 700
                                size: CL.sizeFor(text, root.wide ? 64 : 44, 26, root.wide ? 13 : 10)
                                minimumPixelSize: 26
                                fontSizeMode: Text.HorizontalFit
                                font.letterSpacing: -1
                            }
                            CalcText {
                                Layout.alignment: Qt.AlignBaseline
                                text: card.unit[1]
                                size: root.wide ? 24 : 20
                                weight: 600
                                color: card.sub
                            }
                        }
                    }
                }
            }
            CalcBase {
                id: swap
                anchors.centerIn: parent
                width: root.wide ? 64 : 56
                height: width
                Accessible.name: Translation.tr("Swap units")
                onClicked: {
                    CalculatorService.swapUnits();
                    if (!Appearance.reducedMotion)
                        spin.restart();
                }
                contentItem: Item {
                    MaterialShape {
                        anchors.fill: parent
                        shapeString: "Cookie9Sided"
                        color: CalculatorStyle.colTertiaryContainer
                        NumberAnimation on rotation {
                            id: spin
                            running: false
                            from: 0
                            to: 180
                            duration: Appearance.animation.elementMove.duration
                            easing.type: Easing.OutCubic
                        }
                    }
                    CalcSymbol {
                        anchors.centerIn: parent
                        text: "swap_vert"
                        iconSize: root.wide ? 30 : 26
                        color: CalculatorStyle.colOnTertiaryContainer
                    }
                }
            }
        }
        CalcText {
            anchors.bottom: parent.bottom
            x: 8
            width: parent.width - 16
            height: 18
            size: 13
            color: CalculatorStyle.colSubtext
            text: CalculatorService.copied ? Translation.tr("Copied %1").arg(CalculatorService.converted + " " + CalculatorService.conversion.to[1]) : CalculatorService.formula
        }
    }
    CalcPad {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: root.padWidth
        height: root.padHeight
        convert: true
        decimal: CalculatorService.decimal
        physical: CalculatorService.physical
        onPressed: key => CalculatorService.convPress(key)
    }
}
