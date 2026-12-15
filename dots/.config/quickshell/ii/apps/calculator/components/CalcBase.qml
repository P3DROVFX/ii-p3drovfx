pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: root
    padding: 0
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    animationsEnabled: !Appearance.reducedMotion
    opacity: 1
    buttonRadius: height / 2
    colBackground: "transparent"
    colBackgroundHover: Qt.tint(colBackground, Qt.alpha(CalculatorStyle.colOnSurface, 0.07))
    colBackgroundActive: Qt.tint(colBackground, Qt.alpha(CalculatorStyle.colOnSurface, 0.12))
    borderWidth: visualFocus ? 2 : 0
    borderColor: CalculatorStyle.colPrimary
    CalcGuides {}
}
