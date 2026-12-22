import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Hero of the charge limit page: where charging stops as the one big number, what the pack
 * is doing about it in the chip, and the figures the limit is there to protect beside it.
 */
Rectangle {
    id: root

    property int shownLimit: 100 // follows the hand while the slider is dragged
    readonly property bool wide: width >= 620
    readonly property bool levelKnown: ChargeLimit.adjustable || !ChargeLimit.limitOn || ChargeLimit.toggleLimit > 0

    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1
    implicitHeight: grid.implicitHeight + 40

    readonly property var statusChip: {
        if (!ChargeLimit.ready)
            return { "symbol": "hourglass_top", "text": Translation.tr("Reading the battery…"), "tone": "neutral" };
        if (!ChargeLimit.supported)
            return { "symbol": "block", "text": Translation.tr("Not available here"), "tone": "neutral" };
        if (ChargeLimit.fullOnce)
            return { "symbol": "battery_charging_full", "text": Translation.tr("Full charge, this time only"), "tone": "tertiary" };
        if (ChargeLimit.biosMode)
            return { "symbol": "developer_board", "text": Translation.tr("BIOS mode: %1").arg(ChargeLimit.modeLabel(ChargeLimit.biosMode)), "tone": "primary" };
        if (!ChargeLimit.limitOn)
            return { "symbol": "battery_full", "text": Translation.tr("No limit"), "tone": "neutral" };
        if (Battery.chargeLimitReached)
            return { "symbol": "eco", "text": Translation.tr("Holding"), "tone": "primary" };
        if (Battery.isCharging)
            return { "symbol": "bolt", "text": Translation.tr("Charging up to the limit"), "tone": "primary" };
        return { "symbol": "eco", "text": Translation.tr("Limit on"), "tone": "primary" };
    }

    GridLayout {
        id: grid
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 20
        }
        columns: root.wide ? 2 : 1
        columnSpacing: 24
        rowSpacing: 20

        // ── the number ──
        ColumnLayout {
            Layout.preferredWidth: root.wide ? Math.max(220, Math.min(320, root.width * 0.34)) : -1
            Layout.fillWidth: !root.wide
            Layout.alignment: Qt.AlignTop
            spacing: 0

            StyledText {
                text: Translation.tr("Charging stops at")
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurfaceVariant
            }

            Row {
                spacing: 2
                StyledText {
                    text: root.levelKnown ? root.shownLimit : Translation.tr("Auto")
                    font.family: Appearance.font.family.main
                    font.variableAxes: ({ "wght": 760, "wdth": 40, "ROND": 100 })
                    font.pixelSize: 112
                    color: ChargeLimit.fullOnce ? Appearance.colors.colTertiary : Appearance.colors.colPrimary
                }
                StyledText {
                    visible: root.levelKnown
                    anchors.top: parent.top
                    anchors.topMargin: 18
                    text: "%"
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colOnLayer1
                }
            }

            Rectangle {
                id: chip
                Layout.topMargin: 4
                implicitHeight: 32
                implicitWidth: chipRow.implicitWidth + 24
                radius: height / 2
                color: root.statusChip.tone === "primary" ? Appearance.colors.colPrimaryContainer
                    : root.statusChip.tone === "tertiary" ? Appearance.colors.colTertiaryContainer
                    : Appearance.colors.colSecondaryContainer
                readonly property color colContent: root.statusChip.tone === "primary" ? Appearance.colors.colOnPrimaryContainer
                    : root.statusChip.tone === "tertiary" ? Appearance.colors.colOnTertiaryContainer
                    : Appearance.colors.colOnSecondaryContainer
                Behavior on color { animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this) }

                RowLayout {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol {
                        text: root.statusChip.symbol
                        iconSize: Appearance.font.pixelSize.normal
                        color: chip.colContent
                    }
                    StyledText {
                        text: root.statusChip.text
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: chip.colContent
                    }
                }
            }

            StyledText {
                Layout.topMargin: 10
                Layout.fillWidth: true
                visible: text.length > 0
                text: {
                    const vendor = ChargeLimit.caps?.vendor ?? "";
                    const product = ChargeLimit.caps?.product ?? "";
                    // "Dell Inc. Dell G15" says it twice
                    return product.toLowerCase().startsWith(vendor.split(" ")[0].toLowerCase()) ? product : `${vendor} ${product}`.trim();
                }
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }

        // ── the pack ──
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: 6

            MeterRow {
                symbol: Battery.isCharging ? "bolt" : (Battery.onAc ? "power" : "battery_android_full")
                shape: MaterialShape.Shape.Cookie6Sided
                label: Translation.tr("Charge")
                value: `${Battery.percent} %`
                fraction: Battery.percentage
            }
            MeterRow {
                visible: Battery.health > 0
                symbol: "favorite"
                shape: MaterialShape.Shape.Clover4Leaf
                label: Translation.tr("Battery health")
                value: `${Math.round(Battery.health)} %`
                fraction: Battery.health / 100
                alert: Battery.health < 80
            }
            MeterRow {
                visible: Battery.cycles >= 0
                symbol: "autorenew"
                shape: MaterialShape.Shape.Cookie9Sided
                label: Translation.tr("Charge cycles")
                value: String(Battery.cycles)
                fraction: -1
            }
        }
    }

    component MeterRow: Rectangle {
        id: meter
        property string symbol
        property var shape
        property string label
        property string value
        property real fraction // < 0: no bar
        property bool alert: false

        Layout.fillWidth: true
        implicitHeight: 56
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer2

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 16
            spacing: 12

            MaterialShapeWrappedMaterialSymbol {
                text: meter.symbol
                iconSize: 18
                padding: 8
                shape: meter.shape
                color: Appearance.colors.colSecondaryContainer
                colSymbol: Appearance.colors.colOnSecondaryContainer
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: meter.label
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer2
                        elide: Text.ElideRight
                    }
                    StyledText {
                        text: meter.value
                        font.family: Appearance.font.family.main
                        font.variableAxes: ({ "wght": 700, "wdth": 75, "ROND": 100 })
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colOnLayer2
                    }
                }
                StyledProgressBar {
                    Layout.fillWidth: true
                    visible: meter.fraction >= 0
                    valueBarHeight: 6
                    value: Math.max(0, Math.min(1, meter.fraction))
                    highlightColor: meter.alert ? Appearance.colors.colTertiary : Appearance.colors.colPrimary
                }
            }
        }
    }
}
