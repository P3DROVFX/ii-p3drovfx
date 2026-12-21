import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import "TimetableHelpers.js" as H

RippleButton {
    id: root

    property var nextEventData
    property real contentY
    property real flickableHeight
    property real pixelsPerMinute
    property int startHour
    property int startMinute
    property real cornerInset
    property bool showShortcutHints: false

    signal scrollRequested(real targetY)

    readonly property real nextEventY: nextEventData
        ? H.minutesToY(nextEventData.startMinutes, startHour, startMinute, pixelsPerMinute) : -1
    readonly property bool isAbove: nextEventData !== null && nextEventY + 20 < contentY
    readonly property bool isBelow: nextEventData !== null && nextEventY > contentY + flickableHeight - 40

    visible: isAbove || isBelow
    x: cornerInset
    y: isAbove ? cornerInset : parent.height - height - cornerInset
    z: 4
    width: 40
    height: width
    buttonRadius: Appearance.rounding.normal
    colBackground: Appearance.colors.colSecondaryContainer
    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
    colBackgroundActive: Appearance.colors.colSecondaryContainerActive
    Accessible.name: Translation.tr("Jump to event")
    onClicked: root.scrollRequested(Math.max(0, root.nextEventY - root.flickableHeight / 3))

    contentItem: TaskShortcutContent {
        anchors.centerIn: parent
        symbol: root.isAbove ? "arrow_upward" : "arrow_downward"
        shortcut: "Ctrl\nJ"
        showHint: root.showShortcutHints
        iconSize: Appearance.font.pixelSize.large
        color: Appearance.colors.colOnSecondaryContainer
    }

    StyledToolTip {
        requireOverlay: false
        extraVisibleCondition: root.hovered
        text: Translation.tr("Jump to event") + " (Ctrl+J)"
    }
}
