pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RowLayout {
    id: toolbar
    required property var dashboard
    implicitHeight: toolbar.dashboard.editBarHeight
    spacing: 8

    GridStepper {
        icon: "view_column"
        label: Translation.tr("Columns")
        value: toolbar.dashboard.columns
        canDecrease: toolbar.dashboard.canShrinkColumns
        canIncrease: toolbar.dashboard.canGrowColumns
        onDecrease: toolbar.dashboard.setColumns(toolbar.dashboard.columns - 1)
        onIncrease: toolbar.dashboard.setColumns(toolbar.dashboard.columns + 1)
    }

    GridStepper {
        icon: "table_rows"
        label: Translation.tr("Rows")
        value: toolbar.dashboard.rows
        canDecrease: toolbar.dashboard.canShrinkRows
        canIncrease: toolbar.dashboard.canGrowRows
        onDecrease: toolbar.dashboard.setRows(toolbar.dashboard.rows - 1)
        onIncrease: toolbar.dashboard.setRows(toolbar.dashboard.rows + 1)
    }

    Item {
        Layout.fillWidth: true
    }

    RippleButton {
        Layout.preferredHeight: toolbar.dashboard.segmentHeight
        Layout.preferredWidth: doneRow.implicitWidth + 28
        buttonRadius: Appearance.rounding.full
        buttonRadiusPressed: Appearance.rounding.small
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover
        onClicked: toolbar.dashboard.editMode = false
        contentItem: RowLayout {
            id: doneRow
            anchors.centerIn: parent
            spacing: 6
            MaterialSymbol {
                text: "check"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnPrimary
            }
            StyledText {
                text: Translation.tr("Done")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Bold
                color: Appearance.colors.colOnPrimary
            }
        }
    }
    component GridStepper: RowLayout {
        id: stepper
        required property string icon
        required property string label
        required property int value
        property bool canDecrease: true
        property bool canIncrease: true
        signal decrease()
        signal increase()

        spacing: 2

        RippleButton {
            id: decreaseButton
            Layout.preferredWidth: toolbar.dashboard.segmentHeight + 6
            Layout.preferredHeight: toolbar.dashboard.segmentHeight
            enabled: stepper.canDecrease
            opacity: enabled ? 1 : 0.4
            topLeftRadius: Appearance.rounding.full
            bottomLeftRadius: Appearance.rounding.full
            topRightRadius: Appearance.rounding.verysmall
            bottomRightRadius: Appearance.rounding.verysmall
            buttonRadiusPressed: toolbar.dashboard.segmentHeight / 2
            colBackground: Appearance.colors.colSurfaceContainerHigh
            colBackgroundHover: Appearance.colors.colSurfaceContainerHighest
            onClicked: stepper.decrease()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "remove"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnSurface
            }
        }

        Rectangle {
            Layout.preferredHeight: toolbar.dashboard.segmentHeight
            Layout.preferredWidth: valueRow.implicitWidth + 24
            radius: Appearance.rounding.verysmall
            color: Appearance.colors.colSurfaceContainerHigh

            RowLayout {
                id: valueRow
                anchors.centerIn: parent
                spacing: 6
                MaterialSymbol {
                    text: stepper.icon
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    text: stepper.label
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                }
                StyledText {
                    text: stepper.value
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnSurface
                }
            }
        }

        RippleButton {
            Layout.preferredWidth: toolbar.dashboard.segmentHeight + 6
            Layout.preferredHeight: toolbar.dashboard.segmentHeight
            enabled: stepper.canIncrease
            opacity: enabled ? 1 : 0.4
            topLeftRadius: Appearance.rounding.verysmall
            bottomLeftRadius: Appearance.rounding.verysmall
            topRightRadius: Appearance.rounding.full
            bottomRightRadius: Appearance.rounding.full
            buttonRadiusPressed: toolbar.dashboard.segmentHeight / 2
            colBackground: Appearance.colors.colPrimary
            colBackgroundHover: Appearance.colors.colPrimaryHover
            onClicked: stepper.increase()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "add"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnPrimary
            }
        }
    }
}
