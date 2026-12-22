import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors

/**
 * Main pane of the charge limit page: full charge or limited, the pack to drag the limit on,
 * and the usual levels as chips. Changes apply on release; there is nothing to confirm.
 */
Rectangle {
    id: root

    readonly property int shownLimit: ChargeLimit.adjustable ? pack.shown
        : (ChargeLimit.limitOn && ChargeLimit.toggleLimit > 0 ? ChargeLimit.toggleLimit : 100)
    readonly property bool canEdit: ChargeLimit.canApply

    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1
    implicitHeight: content.implicitHeight + 40

    readonly property var presets: [
        { "level": 60, "symbol": "power", "label": Translation.tr("Always plugged in · 60 %"),
          "hint": Translation.tr("For a laptop that lives on the charger") },
        { "level": 80, "symbol": "eco", "label": Translation.tr("Everyday · 80 %"),
          "hint": Translation.tr("Most of the runtime, a good deal less wear") },
        { "level": 90, "symbol": "backpack", "label": Translation.tr("On the go · 90 %"),
          "hint": Translation.tr("Skips only the last, hardest stretch") }
    ].filter(p => ChargeLimit.snap(p.level) === p.level)

    readonly property var modeChips: [
        { "mode": "Trickle", "symbol": "power",
          "hint": Translation.tr("\"Primarily AC Use\" in the BIOS: gentler on a pack that stays plugged in") },
        { "mode": "Adaptive", "symbol": "auto_awesome", "hint": Translation.tr("The firmware adapts to how you use the laptop") },
        { "mode": "Standard", "symbol": "battery_full", "hint": Translation.tr("Full charge at a moderate rate") },
        { "mode": "Fast", "symbol": "bolt", "hint": Translation.tr("Fastest charge, more wear on the battery") }
    ]

    property string hoveredHint: ""

    readonly property string subtitle: {
        if (root.hoveredHint)
            return root.hoveredHint;
        if (!ChargeLimit.adjustable) {
            if (!ChargeLimit.limitOn)
                return Translation.tr("Charges to 100 %");
            return ChargeLimit.toggleLimit > 0 ? Translation.tr("Stops at %1 %").arg(ChargeLimit.toggleLimit)
                : Translation.tr("Stops where the firmware decides, usually 60 or 80 %");
        }
        if (pack.shown >= 100 && ChargeLimit.biosMode)
            return Translation.tr("BIOS mode: %1").arg(ChargeLimit.modeLabel(ChargeLimit.biosMode));
        if (pack.shown >= 100)
            return root.canEdit ? Translation.tr("Charges to 100 % · drag the bar to set a limit") : Translation.tr("Charges to 100 %");
        if (pack.dragging)
            return Translation.tr("Release to stop charging at %1 %").arg(pack.shown);
        if (ChargeLimit.fullOnce)
            return Translation.tr("Back to %1 % when you unplug the charger").arg(pack.shown);
        return ChargeLimit.hasStart && ChargeLimit.start > 0
            ? Translation.tr("Stops at %1 %, resumes below %2 %").arg(pack.shown).arg(ChargeLimit.start)
            : Translation.tr("Stops at %1 %").arg(pack.shown);
    }

    ColumnLayout {
        id: content
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 20
        }
        spacing: 16

        // ── header ──
        GridLayout {
            Layout.fillWidth: true
            readonly property bool narrow: root.width < 560
            columns: narrow ? 1 : 2
            columnSpacing: 16
            rowSpacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                MaterialShapeWrappedMaterialSymbol {
                    text: "battery_profile"
                    iconSize: 24
                    padding: 12
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: Appearance.colors.colPrimaryContainer
                    colSymbol: Appearance.colors.colOnPrimaryContainer
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: Translation.tr("Charge limit")
                        font.family: Appearance.font.family.title
                        font.variableAxes: Appearance.font.variableAxes.titleRounded
                        font.pixelSize: Appearance.font.pixelSize.huge
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: root.subtitle
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                }
            }

            RowLayout {
                Layout.preferredWidth: parent.narrow ? -1 : 248
                Layout.fillWidth: parent.narrow
                spacing: 3
                enabled: root.canEdit

                ModeSegment {
                    first: true
                    current: !ChargeLimit.limitOn
                    symbol: "battery_full"
                    label: Translation.tr("Full")
                    activeShape: MaterialShape.Shape.Cookie6Sided
                    onClicked: if (!current) ChargeLimit.setEnabled(false)
                }
                ModeSegment {
                    first: false
                    current: ChargeLimit.limitOn
                    symbol: "eco"
                    label: Translation.tr("Limited")
                    activeShape: MaterialShape.Shape.Cookie9Sided
                    onClicked: if (!current) ChargeLimit.setEnabled(true)
                }
            }
        }

        // ── the pack ──
        ChargePackSlider {
            id: pack
            Layout.fillWidth: true
            visible: ChargeLimit.adjustable
            editable: root.canEdit
            limit: ChargeLimit.limitOn ? ChargeLimit.chosenEnd : 100
            level: Battery.percent
            resumeAt: ChargeLimit.hasStart && ChargeLimit.limitOn && !ChargeLimit.fullOnce ? ChargeLimit.start : -1
            snap: ChargeLimit.snap
            onCommitted: value => ChargeLimit.setLimit(value)
        }

        // ── levels ──
        Flow {
            Layout.fillWidth: true
            visible: ChargeLimit.adjustable
            spacing: 8
            Repeater {
                model: root.presets
                delegate: ColorsChip {
                    required property var modelData
                    symbol: modelData.symbol
                    label: modelData.label
                    enabled: root.canEdit
                    chosen: pack.shown === modelData.level
                    onClicked: ChargeLimit.setLimit(modelData.level)
                    onHoveredChanged: root.hoveredHint = hovered ? modelData.hint : ""
                }
            }
        }

        // ── the firmware's own modes (Dell's BIOS setting) ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: ChargeLimit.modes.length > 0
            spacing: 8
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("BIOS charging mode · replaces the limit")
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
            }
            Flow {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: root.modeChips.filter(m => ChargeLimit.modes.includes(m.mode))
                    delegate: ColorsChip {
                        required property var modelData
                        symbol: modelData.symbol
                        label: ChargeLimit.modeLabel(modelData.mode)
                        enabled: root.canEdit && !ChargeLimit.outdated
                        chosen: ChargeLimit.biosMode === modelData.mode
                        onClicked: if (!chosen) ChargeLimit.setMode(modelData.mode)
                        onHoveredChanged: root.hoveredHint = hovered ? modelData.hint : ""
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: {
                if (ChargeLimit.limitOn && !ChargeLimit.fullOnce && ChargeLimit.adjustable && Battery.onAc && Battery.percent > ChargeLimit.chosenEnd + 1)
                    return Translation.tr("The battery is above the limit. It won't be drained to reach it: it settles there the next time you run on battery.");
                if (ChargeLimit.kind === "steps")
                    return Translation.tr("This firmware only accepts these levels: %1.").arg(ChargeLimit.steps.map(s => `${s} %`).join(", "));
                if (ChargeLimit.adjustable && (ChargeLimit.caps?.vendor ?? "").toLowerCase().includes("asus"))
                    return Translation.tr("Some ASUS models only honour 60, 80 and 100 %. If charging doesn't stop at another level, use one of those.");
                return "";
            }
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.fillWidth: true
            text: ChargeLimit.lastError
            visible: text.length > 0 && ChargeLimit.installed
            color: Appearance.colors.colError
            font.pixelSize: Appearance.font.pixelSize.smaller
            wrapMode: Text.WordWrap
        }
    }

    component ModeSegment: RippleButton {
        id: segment

        required property bool first
        required property bool current
        required property string symbol
        required property string label
        required property var activeShape

        readonly property real outer: Math.min(height / 2, Appearance.rounding.full)
        property real inner: segment.current ? segment.outer : Appearance.rounding.verysmall
        Behavior on inner {
            animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
        }
        readonly property color colContent: segment.current ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitWidth: segmentRow.implicitWidth + 32
        implicitHeight: 48
        opacity: enabled ? 1 : 0.5

        topLeftRadius: segment.first ? segment.outer : segment.inner
        bottomLeftRadius: segment.first ? segment.outer : segment.inner
        topRightRadius: segment.first ? segment.inner : segment.outer
        bottomRightRadius: segment.first ? segment.inner : segment.outer

        toggled: segment.current
        colBackground: Appearance.colors.colSecondaryContainer
        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
        colBackgroundActive: Appearance.colors.colSecondaryContainerActive
        colRipple: Appearance.colors.colSecondaryContainerActive

        contentItem: Item {
            RowLayout {
                id: segmentRow
                anchors.centerIn: parent
                spacing: 8

                MaterialShapeWrappedMaterialSymbol {
                    text: segment.symbol
                    iconSize: 18
                    padding: 5
                    fill: segment.current ? 1 : 0
                    shape: segment.current ? segment.activeShape : MaterialShape.Shape.Circle
                    color: segment.current ? Appearance.colors.colOnPrimary : "transparent"
                    colSymbol: segment.current ? Appearance.colors.colPrimary : segment.colContent
                }
                StyledText {
                    text: segment.label
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: segment.colContent
                }
            }
        }
    }
}
