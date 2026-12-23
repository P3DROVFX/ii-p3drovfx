pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * The windows a rule's match catches right now.
 *
 * A window rule is the one setting in Hyprland with no feedback loop: you write a pattern, reload,
 * open the app, and find out. This row closes that loop while you type - the regex mistake people
 * actually make shows up as an empty list instead of as a rule that silently never fires.
 *
 * It is honest about its limits. This is JavaScript's regex engine reading `hyprctl clients`, not
 * Hyprland matching a window, so it can say "this pattern catches these three windows" and it
 * cannot say "Hyprland will therefore apply the rule".
 */
AppSettingRow {
    id: root

    /// The rule's match table.
    property var match: ({})

    readonly property var report: HyprlandRules.matchReport(root.match)
    readonly property int total: HyprlandData.windowList?.length ?? 0

    property var _memo: ({})

    /// The matched windows as plain rows, kept by identity: the report is a fresh object on
    /// every window event the compositor sends, and this list is what the Repeater runs on.
    readonly property var matched: ObjectUtils.keep(root._memo, "matched",
        root.report.windows.map(window => ({
            "class": String(window.class ?? ""),
            "title": String(window.title ?? "")
        })))

    readonly property string headline: {
        if (root.report.broken.length > 0)
            return Translation.tr("That pattern is not valid, so nothing can be matched against it.");
        if (root.report.empty)
            return Translation.tr("Nothing to match on yet.");
        if (root.report.usable === 0)
            return Translation.tr("Nothing here can be checked against your open windows.");
        if (root.report.windows.length === 0)
            return Translation.tr("No window open right now matches this.");
        return Translation.tr("Matches %1 of your %2 open windows.")
            .arg(root.report.windows.length).arg(root.total);
    }

    symbol: root.report.broken.length > 0 ? "error" : "search"
    title: root.headline

    below: ColumnLayout {
        Layout.fillWidth: true
        visible: root.matched.length > 0 || root.report.unknown.length > 0
        spacing: 6

        Repeater {
            model: root.matched

            delegate: RowLayout {
                required property var modelData

                Layout.fillWidth: true
                Layout.leftMargin: 34
                spacing: 8

                MaterialSymbol {
                    text: "check"
                    iconSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    text: String(modelData.class ?? "")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: String(modelData.title ?? "")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.report.unknown.length > 0
            text: Translation.tr("This page cannot check %1 against your open windows, so the list above ignores it. Hyprland still applies it.")
                .arg(root.report.unknown.join(", "))
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.WordWrap
        }
    }
}
