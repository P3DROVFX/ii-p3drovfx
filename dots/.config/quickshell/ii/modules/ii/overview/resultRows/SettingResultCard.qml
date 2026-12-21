pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.functions
import ".."

// Loader owns this item's explicit width and
// resizes it to the delegate. The card must be a
// child instead: a direct child gets stretched
// back to full width after its x inset is applied.
Item {
    required property var host
    required property var rowDelegate
    required property var results
    required property var searchField
    implicitHeight: settingCardItem.implicitHeight
    readonly property bool supportsHorizontalNavigation: settingCardItem.item?.supportsHorizontalNavigation ?? false

    function activate(): bool {
        return settingCardItem.item?.activate() ?? false;
    }

    function clicked(): bool {
        return settingCardItem.item?.clicked() ?? false;
    }

    function navigateLeft(): bool {
        return settingCardItem.item?.navigateLeft() ?? false;
    }

    function navigateRight(): bool {
        return settingCardItem.item?.navigateRight() ?? false;
    }

    Loader {
        id: settingCardItem
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Appearance.sizes.elevationMargin
        anchors.leftMargin: host.rowInset
        anchors.rightMargin: host.rowInset
        height: implicitHeight
        Component.onCompleted: setSource(Quickshell.shellPath("services/ai/blocks/AiSettingResultCard.qml"), {
            setting: Qt.binding(() => rowDelegate.rowData?.modelRef?.settingRef ?? null),
            compact: true,
            launcherStyle: true,
            listIndex: Qt.binding(() => rowDelegate.index),
            listCount: Qt.binding(() => results.count),
            listCurrentIndex: Qt.binding(() => results.currentIndex),
            groupFirst: Qt.binding(() => rowDelegate.rowData?.isFirst === true),
            groupLast: Qt.binding(() => rowDelegate.rowData?.isLast === true)
        })
    }
}
