import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: root

    required property var birthdayData
    property bool compact: false

    signal activated(var birthday)

    buttonRadius: Appearance.rounding.verysmall
    colBackground: Appearance.colors.colTertiaryContainer
    colBackgroundHover: Appearance.colors.colTertiaryContainerHover
    onClicked: root.activated(root.birthdayData)

    // The default padding would push the label out of the month's short chips.
    padding: 0
    // The plain Item keeps the label out of the chip's implicit width. A Row here
    // fed it back (label = chip - icon, chip = label + icon + padding), and in a
    // layout that is not shown the chip grew 3px per polish pass, without end.
    contentItem: Item {
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 7
            spacing: 4

            MaterialSymbol {
                text: root.birthdayData?.icon ?? "cake"
                iconSize: root.compact ? Appearance.font.pixelSize.smallest : Appearance.font.pixelSize.small
                color: Appearance.colors.colOnTertiaryContainer
            }

            StyledText {
                Layout.fillWidth: true
                text: root.birthdayData?.content ?? ""
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pixelSize: root.compact ? Appearance.font.pixelSize.smallest : Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnTertiaryContainer
            }
        }
    }

    StyledToolTip {
        extraVisibleCondition: root.hovered
        text: root.birthdayData?.content ?? ""
    }
}
