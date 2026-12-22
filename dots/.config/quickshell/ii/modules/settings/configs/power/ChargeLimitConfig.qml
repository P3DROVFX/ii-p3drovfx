import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors

/**
 * Power & Battery → Charge limit. Where charging stops as the hero, the pack with a draggable
 * limit as the main pane, the one-off full charge and the notification as tiles. ii-charge
 * (scripts/battery/) writes the firmware; see services/ChargeLimit.qml.
 */
ContentPage {
    id: root
    forceWidth: false
    property bool showBackButton: false
    signal goBack()

    Component.onCompleted: ChargeLimit.watchers += 1
    Component.onDestruction: ChargeLimit.watchers -= 1

    // ── header ──
    RowLayout {
        visible: root.showBackButton
        spacing: 12

        RippleButton {
            implicitWidth: implicitHeight
            implicitHeight: 40
            buttonRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            onClicked: root.goBack()

            MaterialSymbol {
                anchors.centerIn: parent
                text: "arrow_back"
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnSecondaryContainer
            }
        }

        StyledText {
            text: Translation.tr("Charge limit")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }

    // ── install invitation (until the helper is there, or after it changed) ──
    Rectangle {
        Layout.fillWidth: true
        visible: ChargeLimit.supported && (!ChargeLimit.installed || ChargeLimit.outdated)
        implicitHeight: inviteRow.implicitHeight + 40
        radius: Appearance.rounding.verylarge
        color: inviteHover.hovered ? Appearance.colors.colLayer1Hover : Appearance.colors.colLayer1
        Behavior on color { animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this) }

        HoverHandler { id: inviteHover }

        RowLayout {
            id: inviteRow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: 20
            }
            spacing: 16

            MaterialShapeWrappedMaterialSymbol {
                text: "download"
                iconSize: 24
                padding: 12
                shape: inviteHover.hovered ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie7Sided
                color: Appearance.colors.colPrimaryContainer
                colSymbol: Appearance.colors.colOnPrimaryContainer
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    text: ChargeLimit.outdated ? Translation.tr("Update the charge helper") : Translation.tr("Install the charge helper")
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Changing the limit needs root. ii-charge writes it to the firmware and puts it back after a reboot or a resume. You are asked for your password once.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.WordWrap
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: ChargeLimit.lastError.length > 0
                    text: ChargeLimit.lastError
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colError
                    wrapMode: Text.WordWrap
                }
            }

            RippleButton {
                implicitHeight: 40
                implicitWidth: installRow.implicitWidth + 32
                buttonRadius: height / 2
                buttonRadiusPressed: Appearance.rounding.small
                enabled: !ChargeLimit.busy
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colRipple: Appearance.colors.colPrimaryActive
                onClicked: ChargeLimit.install()
                contentItem: Item {
                    RowLayout {
                        id: installRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "admin_panel_settings"; iconSize: Appearance.font.pixelSize.normal; color: Appearance.colors.colOnPrimary }
                        StyledText { text: ChargeLimit.busy ? Translation.tr("Installing…") : ChargeLimit.outdated ? Translation.tr("Update") : Translation.tr("Install"); font.weight: Font.DemiBold; color: Appearance.colors.colOnPrimary }
                    }
                }
            }
        }
    }

    // ── nothing to write to ──
    Rectangle {
        Layout.fillWidth: true
        visible: ChargeLimit.ready && !ChargeLimit.supported
        implicitHeight: missingRow.implicitHeight + 40
        radius: Appearance.rounding.verylarge
        color: Appearance.colors.colLayer1

        RowLayout {
            id: missingRow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: 20
            }
            spacing: 16

            MaterialShapeWrappedMaterialSymbol {
                text: "battery_unknown"
                iconSize: 24
                padding: 12
                shape: MaterialShape.Shape.Cookie7Sided
                color: Appearance.colors.colSecondaryContainer
                colSymbol: Appearance.colors.colOnSecondaryContainer
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("No charge limit on this machine")
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnLayer1
                    wrapMode: Text.WordWrap
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("The kernel offers no control for this battery. Dell needs Linux 6.12 or newer and Samsung Galaxy Book 6.15; on other laptops the BIOS setup may have the option.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    ChargeLimitHero {
        Layout.fillWidth: true
        visible: Battery.available
        shownLimit: ChargeLimit.fullOnce ? 100 : pane.shownLimit
    }

    ChargeLimitPane {
        id: pane
        Layout.fillWidth: true
        visible: ChargeLimit.supported
    }

    // ── tiles ──
    GridLayout {
        id: tiles
        Layout.fillWidth: true
        readonly property int tileHeight: 200
        columns: ChargeLimit.supported && width >= 600 ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12

        ColorsFeatureTile {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: tiles.tileHeight
            visible: ChargeLimit.supported
            enabled: ChargeLimit.canApply && !ChargeLimit.busy && (ChargeLimit.fullOnce || (ChargeLimit.limitOn && Battery.onAc))
            opacity: enabled ? 1 : 0.6
            symbol: "battery_charging_full"
            shapeOn: MaterialShape.Shape.SoftBurst
            title: Translation.tr("Charge to 100 % once")
            checked: ChargeLimit.fullOnce
            summary: ChargeLimit.fullOnce ? Translation.tr("Filling up. The limit returns when you unplug the charger.")
                : !ChargeLimit.limitOn ? Translation.tr("Nothing to lift: charging already goes to 100 %.")
                : !Battery.onAc ? Translation.tr("Plug the charger in to use it before a trip.")
                : Translation.tr("Before a trip: lifts the limit until you unplug the charger.")
            onToggled: value => ChargeLimit.chargeFullOnce(value)
        }

        ColorsFeatureTile {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: tiles.tileHeight
            symbol: "battery_status_good"
            shapeOn: MaterialShape.Shape.Clover4Leaf
            title: Translation.tr("Charge finished")
            checked: Config.options.battery.notifyCharged ?? true
            summary: {
                if (ChargeLimit.kind === "toggle" && ChargeLimit.limitOn && !ChargeLimit.fullOnce && !Battery.chargeLimitActive)
                    return Translation.tr("The firmware doesn't say where it stops, so a limited charge ends without a notice.");
                const end = Battery.chargeLimitActive ? Translation.tr("at the %1 % limit").arg(Battery.chargeLimit) : Translation.tr("at 100 %");
                return checked ? Translation.tr("Notifies once per charge, %1.").arg(end)
                               : Translation.tr("Off. Charging ends quietly %1.").arg(end);
            }
            onToggled: value => Config.options.battery.notifyCharged = value
        }
    }

    // ── details ──
    AppSettingsSection {
        Layout.topMargin: 12
        visible: ChargeLimit.supported
        title: Translation.tr("Details")
        symbol: "tune"

        AppStepperRow {
            visible: ChargeLimit.hasStart
            symbol: "replay"
            title: Translation.tr("Resume charging below (%)")
            description: Translation.tr("While plugged in, the level may drift down to here before charging starts again. A wider gap means fewer short top-ups")
            enabled: ChargeLimit.canApply && ChargeLimit.limitOn && !ChargeLimit.fullOnce
            value: ChargeLimit.start
            from: Math.max(ChargeLimit.minStart, 20)
            to: ChargeLimit.chosenEnd - ChargeLimit.gap
            onMoved: v => ChargeLimit.setStart(v)
        }
        AppSettingRow {
            visible: ChargeLimit.managedBy.length > 0
            symbol: "warning"
            title: Translation.tr("%1 also sets a charge limit").arg(ChargeLimit.managedBy.join(", "))
            description: ChargeLimit.managedBy.includes("ii-fand")
                ? Translation.tr("Turn off the limit on the Framework Laptop page, or the two will overwrite each other")
                : Translation.tr("Remove its charge thresholds, or the two will overwrite each other")
        }
        AppSettingRow {
            symbol: "developer_board"
            title: Translation.tr("Control method")
            description: ChargeLimit.kind === "toggle"
                ? (ChargeLimit.caps?.backend === "samsung"
                    ? Translation.tr("Battery life extender: on or off, fixed at 80 %")
                    : Translation.tr("Conservation mode: on or off, the firmware picks the level"))
                : ChargeLimit.hasStart
                    ? Translation.tr("Start and stop levels, held by the firmware")
                    : Translation.tr("Stop level, held by the firmware")
            StyledText {
                text: (ChargeLimit.caps?.batteries ?? []).join(", ")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }
}
