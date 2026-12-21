import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: button
    property string day
    property int isToday
    property bool bold
    property var taskList
    readonly property int taskMargin: 5
    property bool showPopup: false
    property bool popupPinned: false
    property bool keyboardSelected: false
    property bool showShortcutHint: false
    signal popupRequested(var sourceButton, bool pinned)
    signal popupReleased(var sourceButton)

    function closePopup() {
        const wasOpen = button.showPopup || button.popupPinned;
        button.popupPinned = false;
        button.showPopup = false;
        if (wasOpen)
            button.popupReleased(button);
    }

    function togglePopup() {
        if (!button.taskList.length || button.isToday === -1 || button.bold) return;
        button.popupPinned = !button.popupPinned;
        button.showPopup = button.popupPinned;
        if (button.showPopup)
            button.popupRequested(button, true);
        else
            button.popupReleased(button);
    }

    colBackground: button.keyboardSelected ? Appearance.colors.colLayer2Hover : "transparent"
    onIsTodayChanged: button.closePopup()
    onDayChanged: button.closePopup()
    onTaskListChanged: { if (!button.taskList?.length) button.closePopup(); }
    readonly property bool compactCell: button.cellSize < 28

    Layout.fillWidth: false
    Layout.fillHeight: false
    // The grid is the tallest thing in the sidebar's bottom group, so the cell
    // shrinks with the space the calendar is given instead of being clipped.
    property real cellSize: 38
    implicitWidth: cellSize
    implicitHeight: cellSize
    toggled: (isToday == 1)
    buttonRadius: Appearance.rounding.small
    
    Rectangle {
        id: taskDot
        width: button.compactCell ? 4 : 8
        height: width
        radius: Appearance.rounding.full
        visible: taskList.length > 0 && isToday !== -1 && !bold
        color: toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
        x: button.compactCell ? Math.round((button.width - width) / 2) : 4
        y: button.compactCell ? button.height - height - 1 : 4
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: PanelFamily.touchFirst ? Qt.LeftButton : Qt.NoButton
        onEntered: {
            if (button.taskList.length > 0 && button.isToday !== -1 && !button.bold) {
                button.showPopup = true;
                button.popupRequested(button, false);
            }
        }
        onExited: {
            if (!button.popupPinned) {
                button.showPopup = false;
                button.popupReleased(button);
            }
        }
        onClicked: button.togglePopup()
    }
    
    StyledText {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: button.compactCell ? -2 : 0
        text: button.day
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: button.cellSize < 14
            ? Math.max(7, Math.round(button.cellSize * 0.6))
            : (button.compactCell ? Appearance.font.pixelSize.smallie : Appearance.font.pixelSize.normal)
        font.weight: button.bold ? Font.DemiBold : Font.Normal
        color: (isToday == 1) ? Appearance.m3colors.m3onPrimary : (isToday == 0) ? Appearance.colors.colOnLayer1 : Appearance.colors.colOutlineVariant
        opacity: 1 - dayHint.hintProgress
        transform: Translate { y: -dayHint.hintProgress * dayHint.iconSize / 3 }
    }

    TaskShortcutContent {
        id: dayHint
        anchors.fill: parent
        shortcut: "↵"
        showHint: button.showShortcutHint
        color: button.isToday === 1 ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer1
    }
}
