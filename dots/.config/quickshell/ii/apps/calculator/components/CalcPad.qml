pragma ComponentBehavior: Bound
import QtQuick
import qs.services

Item {
    id: root
    property bool wide: false
    property bool scientific: false
    property bool convert: false
    required property string decimal
    required property string physical
    signal pressed(string key)
    readonly property var numbers: ["AC", "()", "%", "÷", "7", "8", "9", "×", "4", "5", "6", "−", "1", "2", "3", "+", "0", ".", "⌫", "="]
    readonly property var conversion: ["7", "8", "9", "⌫", "4", "5", "6", "AC", "1", "2", "3", "±", "0", ".", "copy"]
    readonly property var functions: ["sin", "cos", "tan", "ln", "log", "√", "x²", "xʸ", "1/x", "π", "e", "n!", "(", ")", "Ans"]
    readonly property var actions: ({
            "sin": "sin(",
            "cos": "cos(",
            "tan": "tan(",
            "ln": "ln(",
            "log": "log(",
            "√": "√(",
            "x²": "^2",
            "xʸ": "^",
            "1/x": "^(−1)",
            "n!": "!"
        })
    readonly property var labels: ({
            "AC": "Clear all input",
            "()": "Parenthesis",
            "%": "Percent",
            "÷": "Divide",
            "×": "Multiply",
            "−": "Subtract",
            "+": "Add",
            ".": "Decimal point",
            "⌫": "Delete",
            "=": "Equals",
            "±": "Change sign",
            "copy": "Copy result",
            "√": "Square root",
            "x²": "Square",
            "xʸ": "Exponentiation",
            "1/x": "Reciprocal",
            "π": "Pi",
            "e": "Euler’s number",
            "n!": "Factorial",
            "(": "Open parenthesis",
            ")": "Close parenthesis",
            "Ans": "Last answer",
            "sin": "Sine",
            "cos": "Cosine",
            "tan": "Tangent",
            "ln": "Natural logarithm",
            "log": "Logarithm"
        })
    readonly property int columns: scientific ? (wide ? 3 : 6) : 4
    readonly property int rows: scientific && !wide ? 2 : convert ? 4 : 5
    readonly property real cellWidth: (width + 8) / columns
    readonly property real cellHeight: (height + 8) / rows
    Repeater {
        model: root.scientific ? (root.wide ? 15 : 12) : root.convert ? 15 : 20
        delegate: CalcKey {
            required property int index
            readonly property int slot: index + (root.convert && index > 12 ? 1 : 0)
            readonly property string keyAction: root.actions[key] || key
            x: slot % root.columns * root.cellWidth
            y: Math.floor(slot / root.columns) * root.cellHeight
            width: root.cellWidth * (root.convert && key === "0" ? 2 : 1) - 8
            height: root.cellHeight - 8
            key: (root.scientific ? root.functions : root.convert ? root.conversion : root.numbers)[index]
            kind: root.scientific ? "sci" : key === "AC" ? "ac" : key === "=" ? "eq" : key === "copy" || "÷×−+".includes(key) ? "op" : /^[0-9.]$/.test(key) ? "num" : "fn"
            spoken: root.labels[key] ? Translation.tr(root.labels[key]) : key
            decimal: root.decimal
            physical: root.physical === keyAction || key === "()" && !root.wide && ["(", ")"].includes(root.physical)
            onClicked: root.pressed(keyAction)
        }
    }
}
