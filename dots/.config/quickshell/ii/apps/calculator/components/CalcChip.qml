pragma ComponentBehavior: Bound
import QtQuick

CalcButton {
    id: root
    property bool selected: false
    property bool round: false
    inset: 14
    gap: 6
    iconPx: 18
    textPx: 14
    implicitHeight: 36
    implicitWidth: round ? 36 : groupWidth + 28
    filled: selected
    variant: selected ? "tonal" : "outlined"
}
