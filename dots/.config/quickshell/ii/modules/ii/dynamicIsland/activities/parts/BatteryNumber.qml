import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators

/** A battery, or another share of a whole, as its number and nothing else; its digits roll when it changes, and a battery's reddens when low. */
Row {
    id: battery

    property int level: 0
    property bool charging: false
    property real size: 34
    /** Low is bad news for a battery, not for a job that has just begun. */
    property bool warns: true
    readonly property bool low: battery.warns && battery.level <= 15 && !battery.charging
    property color ink: battery.low ? Appearance.m3colors.m3error : Appearance.colors.colOnLayer0

    spacing: Math.round(battery.size * 0.06)
    Accessible.role: Accessible.StaticText
    Accessible.name: battery.level + "%"

    RecordTimerText {
        id: digits
        value: String(battery.level)
        pixelSize: battery.size
        axes: ({ "wght": 760, "wdth": 108, "ROND": 100 })
        roll: 0.24
        colText: battery.ink
        animate: !Appearance.reducedMotion
    }
    StyledText {
        y: (digits.implicitHeight - implicitHeight) * 0.795
        text: "%"
        font.family: Appearance.font.family.title
        font.pixelSize: Math.round(battery.size * 0.6)
        font.variableAxes: ({ "wght": 680, "wdth": 105, "ROND": 100 })
        color: battery.ink
        opacity: 0.62
    }
    MaterialSymbol {
        visible: battery.charging
        anchors.verticalCenter: digits.verticalCenter
        text: "bolt"
        fill: 1
        iconSize: Math.round(battery.size * 0.6)
        color: Appearance.colors.colPrimary
    }
}
