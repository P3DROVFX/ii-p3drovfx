import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.popups.portWatcher
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * Port Watcher — default bar style.
 *
 * Deliberately plain: the glyph and the number of ports currently being
 * served, nothing else. The BarGroup around it supplies padding and
 * background, exactly like the default Weather and Resources widgets.
 *
 * No `activated` property on purpose: the popup opens on hover, so a group
 * highlight driven by it would just be a hover colour change.
 */
MouseArea {
    id: root

    property bool vertical: false

    readonly property int portCount: PortWatcher.enabled ? PortWatcher.count : 0
    readonly property bool shown: PortWatcher.enabled
        && (!(Config.options.bar.portWatcher.hideWhenEmpty ?? false) || root.portCount > 0)

    readonly property color contentColor: Appearance.colors.colOnLayer1

    visible: root.shown
    // Tight: the side inset is the bar's (BarWidgetRegistry.widgetInset).
    implicitWidth: root.shown ? content.implicitWidth + (root.vertical ? 10 : 0) : 0
    // Blank sides at rest, for the bar to space the ink (BarComponent bearings).
    readonly property real barBearingLeft: Appearance.font.pixelSize.larger * 3 / 24
    readonly property real barBearingTop: Appearance.font.pixelSize.large * 4 / 24
    readonly property real barBearingBottom: 3
    implicitHeight: root.vertical ? (root.shown ? content.implicitHeight : 0) : Appearance.sizes.baseBarHeight
    hoverEnabled: !BarInteraction.clickToShow

    Behavior on implicitWidth {
        animation: Appearance.animation.barResize.numberAnimation.createObject(this)
    }

    onClicked: PortWatcher.refresh()

    GridLayout {
        id: content

        anchors.centerIn: parent
        columns: root.vertical ? 1 : 2
        rows: root.vertical ? 2 : 1
        columnSpacing: 5
        rowSpacing: 0

        MaterialSymbol {
            text: "lan"
            iconSize: root.vertical ? Appearance.font.pixelSize.large : Appearance.font.pixelSize.larger
            color: root.contentColor
            Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        AnimatedStyledText {
            text: String(root.portCount)
            font.pixelSize: root.vertical ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small
            font.weight: Font.Bold
            color: root.contentColor
            animateChange: true
            Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }
    }

    // Lazy: popup controller is only built on approach (same as ExpressiveSports).
    PopupLoader {
        active: BarInteraction.enablePopups
            && (BarInteraction.clickToShow || root.containsMouse || held)
        sourceComponent: PortWatcherPopup {
            hoverTarget: root
        }
    }
}
