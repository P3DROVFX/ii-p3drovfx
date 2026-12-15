pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.services
import qs.calculator.components

Item {
    id: root
    property bool wide: false
    readonly property bool sci: wide || CalculatorService.mode === "sci"
    property real deck: wide ? 0 : sci ? 108 : 0
    Behavior on deck {
        enabled: !Appearance.reducedMotion && !root.wide
        NumberAnimation {
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutCubic
        }
    }
    // Reserve the mode switch and gaps. The display gets any space above the keypad cap.
    readonly property real availableHeight: height - (wide ? 12 : 68 + deck)
    readonly property real padHeight: wide ? availableHeight - 236
        : Math.min(CalculatorStyle.keyMax * 5 + 32, Math.max(44 * 5 + 32, availableHeight - 200))
    readonly property real displayHeight: availableHeight - padHeight
    Item {
        width: parent.width - (root.wide ? 372 : 0)
        height: parent.height
        CalcDisplay {
            id: display
            width: parent.width
            height: root.displayHeight
            wide: root.wide
            sci: root.sci
            line1: CalculatorService.line1
            line2: CalculatorService.line2
            last: CalculatorService.last
            angle: CalculatorService.settings.angle
            done: CalculatorService.done
            error: !!CalculatorService.error
            copied: CalculatorService.copied
            onReuse: if (CalculatorService.history.length)
                CalculatorService.useHistory(CalculatorService.history[0].id)
            onToggle: CalculatorService.setSetting("angle", angle === "deg" ? "rad" : "deg")
            onCopy: CalculatorService.copyResult()
        }
        CalcSegmented {
            id: mode
            visible: !root.wide
            width: parent.width
            y: display.height + 12
            labels: [Translation.tr("Basic"), Translation.tr("Scientific")]
            icons: ["calculate", "function"]
            selected: CalculatorService.mode === "basic" ? 0 : 1
            onPicked: i => CalculatorService.setMode(i ? "sci" : "basic")
        }
        Loader {
            id: science
            active: root.wide || root.deck > 0
            y: root.wide ? display.height + 12 : mode.y + 56
            height: root.wide ? root.padHeight : Math.max(0, root.deck - 12)
            width: root.wide ? Math.min(228, (parent.width - 12) * 3 / 7) : parent.width
            opacity: root.wide ? 1 : root.deck / 108
            clip: !root.wide && root.deck < 108
            sourceComponent: Item {
                CalcPad {
                    width: parent.width
                    height: root.wide ? parent.height : 96
                    scientific: true
                    wide: root.wide
                    decimal: CalculatorService.decimal
                    physical: CalculatorService.physical
                    onPressed: key => CalculatorService.press(key)
                }
            }
        }
        CalcPad {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: parent.width - (root.wide ? science.width + 12 : 0)
            height: root.padHeight
            wide: root.wide
            decimal: CalculatorService.decimal
            physical: CalculatorService.physical
            onPressed: key => CalculatorService.press(key)
        }
    }
    Loader {
        anchors.right: parent.right
        width: 360
        height: parent.height
        active: root.wide
        sourceComponent: HistoryPage {
            pane: true
        }
    }
}
