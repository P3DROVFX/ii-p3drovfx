import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../../../services/windowSwitcher/WindowSwitcherLogic.js" as Logic

/**
 * The quiet line under the switcher: where the selection is in a list too long to see at once
 * ("4 / 17", `showPosition`), and - unless turned off (windowSwitcher.showKeyHints) - the keys
 * that do something right now. Shared by the island and the panel.
 */
Item {
    id: hints

    property bool showPosition: false

    readonly property var keys: {
        if (WindowSwitcher.released)
            return [["Enter", Translation.tr("switch")], ["Tab", Translation.tr("next")], ["Esc", Translation.tr("cancel")]];
        if (WindowSwitcher.query.length > 0)
            return [["Enter", Translation.tr("switch")], [Translation.tr("Let go of Alt"), Translation.tr("keep typing")],
                ["Esc", Translation.tr("clear")]];
        return [["Tab", Translation.tr("next")], ["1–9", Translation.tr("pick")], ["Del", Translation.tr("close")],
            [Translation.tr("Type"), Translation.tr("search")]];
    }
    readonly property string positionLabel: hints.showPosition
        ? Logic.positionText(WindowSwitcher.selectedIndex, WindowSwitcher.count)
        : ""
    readonly property var parts: {
        const out = [];
        if (hints.positionLabel.length > 0)
            out.push(hints.positionLabel);
        if (WindowSwitcher.showKeyHints)
            for (const [key, what] of hints.keys)
                out.push(`${key} ${what}`);
        return out.filter(part => part.length > 0);
    }

    visible: hints.parts.length > 0
    clip: true
    implicitWidth: hintsRow.implicitWidth
    implicitHeight: Math.max(20, hintsRow.implicitHeight)

    Row {
        id: hintsRow
        anchors.centerIn: parent
        spacing: 12

        Rectangle {
            visible: hints.positionLabel.length > 0
            anchors.verticalCenter: parent.verticalCenter
            radius: Appearance.rounding.full
            color: Appearance.colors.colLayer2
            implicitWidth: posText.implicitWidth + 12
            implicitHeight: posText.implicitHeight + 4

            StyledText {
                id: posText
                anchors.centerIn: parent
                text: hints.positionLabel
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.Medium
                color: Appearance.colors.colSubtext
            }
        }

        Repeater {
            model: WindowSwitcher.showKeyHints ? hints.keys : []

            Row {
                required property var modelData
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    radius: Appearance.rounding.verysmall
                    color: Appearance.colors.colLayer2
                    implicitWidth: keyText.implicitWidth + 10
                    implicitHeight: keyText.implicitHeight + 3

                    StyledText {
                        id: keyText
                        anchors.centerIn: parent
                        text: modelData[0]
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                    }
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData[1]
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}
