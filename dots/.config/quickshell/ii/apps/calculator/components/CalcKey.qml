pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common

CalcBase {
    id: root
    required property string key
    required property string kind
    required property string spoken
    property string decimal: "."
    property bool physical: false
    readonly property bool hit: down || physical
    readonly property bool iconKey: key === "⌫" || key === "copy"
    readonly property color ink: kind === "eq" ? CalculatorStyle.colOnPrimary : kind === "op" ? CalculatorStyle.colOnSecondaryContainer : kind === "ac" ? CalculatorStyle.colOnTertiaryContainer : CalculatorStyle.colOnSurface
    Accessible.name: spoken
    colBackground: kind === "eq" ? CalculatorStyle.colPrimary : kind === "op" ? CalculatorStyle.colSecondaryContainer : kind === "ac" ? CalculatorStyle.colTertiaryContainer : kind === "num" ? CalculatorStyle.colPane : CalculatorStyle.colRailRow
    buttonRadius: hit ? 20 : Math.min(width, height) / 2
    interactionScale: 1
    visualScale: Appearance.reducedMotion ? 1 : hit ? 0.95 : hovered ? 1.02 : 1
    Behavior on visualScale {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutCubic
        }
    }
    contentItem: Loader {
        sourceComponent: root.iconKey ? glyph : caption
    }
    Component {
        id: glyph
        Item {
            CalcSymbol {
                anchors.centerIn: parent
                iconSize: 28
                text: root.key === "⌫" ? "backspace" : "content_copy"
                color: root.ink
            }
        }
    }
    Component {
        id: caption
        Item {
            CalcText {
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: root.key === "." ? root.decimal : root.key === "()" ? "( )" : root.key
                color: root.ink
                size: root.kind === "num" ? 28 : root.kind === "eq" ? 34 : root.kind === "op" ? 32 : root.kind === "sci" ? 16 : 22
                weight: root.kind === "ac" ? 650 : root.kind === "sci" ? 600 : 500
            }
        }
    }
}
