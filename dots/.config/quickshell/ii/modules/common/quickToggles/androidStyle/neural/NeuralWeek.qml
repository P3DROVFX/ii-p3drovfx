pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.services
import qs.modules.common

// One moving light, seven stable targets. Changing weeks keeps keyboard
// focus on the same weekday and never rebuilds the delegate under a press.
Item {
    id: root

    required property date first
    required property int selected
    required property int today
    required property bool vertical
    required property bool live
    signal stepped(int days)

    readonly property real slotW: vertical ? width : width / 7
    readonly property real slotH: vertical ? height / 7 : height
    readonly property bool stacked: !vertical && height >= 37
    readonly property bool animate: live && !Appearance.reducedMotion

    Rectangle {
        anchors.fill: parent
        radius: Math.min(Appearance.rounding.normal, height / 2, width / 2)
        color: Qt.alpha(Appearance.colors.colOnSurface, 0.045)
    }
    NeuralInset {
        id: lens
        width: root.slotW - 2
        height: root.slotH - 2
        x: 1 + (root.vertical ? 0 : root.selected * root.slotW)
        y: 1 + (root.vertical ? root.selected * root.slotH : 0)
        radius: Math.min(width / 2, height / 2, Appearance.rounding.normal)
        fill: Appearance.colors.colPrimary
        ink: Appearance.colors.colOnPrimary
        light: Appearance.colors.colOnSurface
        Behavior on x {
            enabled: root.animate
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
        Behavior on y {
            enabled: root.animate
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }
    Repeater {
        model: 7
        delegate: AbstractButton {
            id: day
            required property int index
            readonly property date date: new Date(root.first.getFullYear(), root.first.getMonth(), root.first.getDate() + index)
            readonly property bool chosen: index === root.selected
            readonly property bool current: index === root.today
            readonly property bool marked: root.live && (CalendarService.eventsForDay(date)?.length ?? 0) > 0
            readonly property color ink: chosen ? lens.ink : current ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
            readonly property bool hot: hovered || visualFocus

            x: root.vertical ? 0 : index * root.slotW
            y: root.vertical ? index * root.slotH : 0
            width: root.slotW
            height: root.slotH
            hoverEnabled: true
            padding: 0
            Accessible.name: Qt.locale(Translation.languageCode).toString(date, "dddd, d MMMM yyyy")
            Accessible.selected: chosen
            onClicked: root.stepped(index - root.selected)
            Keys.onLeftPressed: root.stepped(-1)
            Keys.onRightPressed: root.stepped(1)
            Keys.onUpPressed: root.stepped(root.vertical ? -1 : -7)
            Keys.onDownPressed: root.stepped(root.vertical ? 1 : 7)
            HoverHandler { cursorShape: Qt.PointingHandCursor }

            background: Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: lens.radius
                color: Qt.alpha(day.ink, day.down ? 0.19 : day.hot && !day.chosen ? 0.1 : 0)
                border.width: day.visualFocus ? 1 : 0
                border.color: day.ink
            }
            contentItem: Item {
                TileLabel {
                    id: weekday
                    visible: root.vertical || root.stacked
                    width: root.vertical ? parent.width / 2 : parent.width
                    height: root.vertical ? parent.height : parent.height * 0.41
                    y: root.vertical ? 0 : 1
                    horizontalAlignment: Text.AlignHCenter
                    text: {
                        const locale = Qt.locale(Translation.languageCode);
                        const d = day.date.getDay() || 7;
                        return locale.standaloneDayName(d, width >= 37 ? Locale.ShortFormat : Locale.NarrowFormat).replace(".", "");
                    }
                    color: day.ink
                    opacity: day.chosen ? 1 : 0.75
                    fontSizeMode: Text.HorizontalFit
                    font.pixelSize: Math.min(14, Math.max(10, Math.round(height * 0.55)))
                }
                TileLabel {
                    x: root.vertical ? parent.width * 0.46 : 0
                    y: root.stacked ? weekday.height - 1 : 0
                    width: root.vertical ? parent.width * 0.44 : parent.width
                    height: parent.height - y - (root.vertical ? 0 : 5)
                    horizontalAlignment: Text.AlignHCenter
                    display: true
                    text: day.date.getDate()
                    stretch: 98
                    color: day.ink
                    weight: day.current || day.chosen ? 850 : 610
                    font.pixelSize: Math.max(10, Math.round(Math.min(24, height * 0.69, width * 0.65)))
                    scale: day.hot && root.animate ? 1.1 : 1
                    Behavior on scale {
                        enabled: root.animate
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }
                }
                Rectangle {
                    visible: day.marked || day.current
                    x: (root.vertical ? parent.width - 6 : parent.width / 2) - width / 2
                    y: (root.vertical ? parent.height / 2 : parent.height - 6) - height / 2
                    width: day.current ? 7 : 3
                    height: 3
                    radius: 1.5
                    color: day.ink
                }
            }
        }
    }
}
