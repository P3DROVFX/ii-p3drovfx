import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A row that opens a sub-page, showing what it would take you to: a value on the right when the
 * page is about one thing, a line under the title when it holds several, and a count of how many
 * of those have been changed - so a closed door still says whether there is anything behind it.
 */
AppSettingRow {
    id: root

    property string text: ""
    property string buttonIcon: ""
    /// The real icon of an application, in place of the glyph.
    property string appIcon: ""
    /// Shown on the right, before the chevron. The current setting, in words.
    property string value: ""
    /// The option keys behind the door. The badge counts how many of them this page or a
    /// hand-written line has set.
    property var keys: []
    property url configPage: ""

    signal openSubPage

    readonly property int changedCount: HyprOrigin.changedCount(root.keys)
    /// Defaults to how many of `keys` are set, and a row with something better to say about
    /// itself - a device that has its own settings, say - replaces it.
    property string badgeText: root.changedCount > 0
        ? Translation.tr("%1 changed").arg(root.changedCount) : ""

    title: root.text
    symbol: root.appIcon === "" ? root.buttonIcon : ""
    navigation: true
    onClicked: {
        root.openSubPage();
        if (root.configPage.toString() !== "")
            HyprNavigation.open(root, root.configPage);
    }

    StyledText {
        Layout.maximumWidth: root.width * 0.45
        visible: root.value.length > 0
        text: root.value
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        font.pixelSize: Appearance.font.pixelSize.small
        color: root.navigationHover ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
    }

    HyprBadge {
        text: root.badgeText
    }

    IconImage {
        visible: root.appIcon.length > 0
        implicitSize: 28
        source: root.appIcon.length > 0 ? Quickshell.iconPath(root.appIcon, "application-x-executable") : ""
    }
}
