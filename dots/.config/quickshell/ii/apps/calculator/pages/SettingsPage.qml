pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.calculator.components

StyledFlickable {
    id: root
    property bool wide: false
    readonly property bool split: wide && width >= 760
    readonly property real columnWidth: split ? (width - 12) / 2 : width
    contentWidth: width
    contentHeight: Math.max(calculation.height, windowGroup.y + windowGroup.height, appearance.y + appearance.height) + CalculatorStyle.gap + (wide ? 0 : CalculatorStyle.navInset + CalculatorStyle.navFeather)
    clip: true
    component Heading: Item {
        required property string title
        property bool first: false
        width: root.columnWidth
        height: first ? 26 : 40
        CalcText {
            x: 8
            y: parent.first ? 4 : 18
            text: parent.title.toUpperCase()
            weight: 700
            size: 12
            color: CalculatorStyle.colSubtext
        }
    }
    component Options: Flow {
        id: choices
        required property string field
        required property var values
        required property var labels
        spacing: 8
        Repeater {
            model: choices.labels
            delegate: CalcChip {
                required property int index
                required property string modelData
                label: modelData
                round: choices.field === "decimals" && index > 0
                selected: CalculatorService.settings[choices.field] === choices.values[index]
                onClicked: CalculatorService.setSetting(choices.field, choices.values[index])
            }
        }
    }
    Column {
        id: calculation
        width: root.columnWidth
        spacing: 3
        Heading {
            first: true
            title: Translation.tr("Calculation")
        }
        CalcSettingsRow {
            width: parent.width
            first: true
            title: Translation.tr("Angle unit")
            subtitle: Translation.tr("Used by sin, cos, tan")
            symbol: "architecture"
            shapeName: "Cookie7Sided"
            control: CalcSegmented {
                labels: [Translation.tr("Deg"), Translation.tr("Rad")]
                selected: CalculatorService.settings.angle === "deg" ? 0 : 1
                onPicked: i => CalculatorService.setSetting("angle", i ? "rad" : "deg")
            }
        }
        CalcSettingsRow {
            width: parent.width
            title: Translation.tr("Decimal places")
            symbol: "decimal_increase"
            subtitle: CalculatorService.settings.decimals === "auto" ? Translation.tr("Up to 12 significant digits") : Translation.tr("Always %1 after the mark").arg(CalculatorService.settings.decimals)
            below: Options {
                field: "decimals"
                values: ["auto", 2, 4, 8]
                labels: [Translation.tr("Auto"), "2", "4", "8"]
            }
        }
        CalcSettingsRow {
            width: parent.width
            last: true
            title: Translation.tr("Number format")
            subtitle: Translation.tr("Thousands and decimal marks")
            symbol: "123"
            below: Options {
                field: "format"
                values: ["en", "pt", "sp"]
                labels: ["1,234.56", "1.234,56", "1 234,56"]
            }
        }
    }
    Column {
        id: windowGroup
        x: root.split ? root.columnWidth + 12 : 0
        y: root.split ? 0 : calculation.height + 3
        width: root.columnWidth
        spacing: 3
        Heading {
            first: root.split
            title: Translation.tr("Window")
        }
        CalcToggleRow {
            width: parent.width
            first: true
            title: Translation.tr("Always on top")
            subtitle: CalculatorService.unavailable ? Translation.tr("Not available here") : Translation.tr("Floats above other windows")
            symbol: "keep"
            onShape: "Cookie9Sided"
            checked: CalculatorService.settings.onTop
            enabled: !CalculatorService.unavailable
            onFlip: CalculatorService.setSetting("onTop", !checked)
        }
        CalcToggleRow {
            width: parent.width
            title: Translation.tr("Key sounds")
            subtitle: Translation.tr("A soft click on every key")
            symbol: "volume_up"
            onShape: "Clover4Leaf"
            checked: CalculatorService.settings.sounds
            onFlip: CalculatorService.setSetting("sounds", !checked)
        }
        CalcSettingsRow {
            width: parent.width
            last: true
            title: Translation.tr("Open in")
            subtitle: Translation.tr("Mode on launch")
            symbol: "rocket_launch"
            control: CalcSegmented {
                labels: [Translation.tr("Basic"), Translation.tr("Sci")]
                selected: CalculatorService.settings.launchMode === "basic" ? 0 : 1
                onPicked: i => CalculatorService.setSetting("launchMode", i ? "sci" : "basic")
            }
        }
        Heading {
            title: Translation.tr("History")
        }
        CalcToggleRow {
            width: parent.width
            first: true
            title: Translation.tr("Keep history")
            subtitle: Translation.tr("Saved between sessions")
            symbol: "history_toggle_off"
            onShape: "SoftBurst"
            checked: CalculatorService.settings.keepHistory
            onFlip: CalculatorService.setSetting("keepHistory", !checked)
        }
        CalcSettingsRow {
            width: parent.width
            last: true
            title: Translation.tr("Saved history")
            subtitle: CalculatorService.countText + ", " + CalculatorService.pinText
            symbol: "history"
            control: CalcButton {
                visible: CalculatorService.removable > 0
                variant: "outlined"
                outline: CalculatorStyle.colError
                ink: CalculatorStyle.colError
                label: Translation.tr("Clear")
                onClicked: CalculatorService.requestClear()
            }
        }
    }
    Column {
        id: appearance
        width: root.columnWidth
        y: (root.split ? calculation.height : windowGroup.y + windowGroup.height) + 3
        spacing: 3
        Heading {
            title: Translation.tr("Appearance")
        }
        CalcSettingsRow {
            width: parent.width
            first: true
            last: true
            title: Translation.tr("Colors follow your wallpaper")
            subtitle: Translation.tr("Set by matugen in the shell")
            symbol: "palette"
            shapeName: "Cookie4Sided"
            accent: true
        }
    }
}
