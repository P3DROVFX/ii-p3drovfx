pragma Singleton
import QtQuick
import Quickshell
import qs.clock.components
import qs.modules.common
import qs.services

Singleton {
    readonly property bool guides: Quickshell.env("II_CALC_DEBUG_GUIDES") === "1"
    readonly property int wideMin: 900
    readonly property int expandedMin: 1100
    readonly property int gap: 12
    readonly property int navHeight: 64
    readonly property int navFeather: 64
    readonly property int navInset: navHeight + gap
    readonly property int keyMax: ClockStyle.keypadKeyMax
    readonly property real card: ClockStyle.radiusCard
    readonly property real edge: ClockStyle.radiusLarge
    readonly property real join: Appearance.rounding.verysmall
    readonly property var digits: ClockStyle.axesDigitsBold
    readonly property string fontMain: ClockStyle.fontMain
    readonly property var ids: ["calc", "history", "convert", "settings"]
    readonly property var icons: ["calculate", "history", "swap_horiz", "settings"]
    readonly property var titles: [Translation.tr("Calculator"), Translation.tr("History"), Translation.tr("Convert"), Translation.tr("Settings")]
    readonly property color colBackground: ClockStyle.colBackground
    readonly property color colPane: ClockStyle.colPane
    readonly property color colRailRow: ClockStyle.colRailRow
    readonly property color colSheet: ClockStyle.colSheet
    readonly property color colField: ClockStyle.colField
    readonly property color colOnSurface: ClockStyle.colOnSurface
    readonly property color colSubtext: ClockStyle.colSubtext
    readonly property color colOutline: ClockStyle.colOutline
    readonly property color colPrimary: ClockStyle.colPrimary
    readonly property color colOnPrimary: ClockStyle.colOnPrimary
    readonly property color colPrimaryContainer: ClockStyle.colPrimaryContainer
    readonly property color colOnPrimaryContainer: ClockStyle.colOnPrimaryContainer
    readonly property color colSecondaryContainer: ClockStyle.colSecondaryContainer
    readonly property color colOnSecondaryContainer: ClockStyle.colOnSecondaryContainer
    readonly property color colTertiary: ClockStyle.colTertiary
    readonly property color colOnTertiary: ClockStyle.colOnTertiary
    readonly property color colTertiaryContainer: ClockStyle.colTertiaryContainer
    readonly property color colOnTertiaryContainer: ClockStyle.colOnTertiaryContainer
    readonly property color colError: ClockStyle.colError
    readonly property color colErrorContainer: ClockStyle.colErrorContainer

    function unitName(name) {
        return name === "Meter" && Translation.languageCode === "pt_BR" ? Translation.tr("Metre") : Translation.tr(name);
    }
}
