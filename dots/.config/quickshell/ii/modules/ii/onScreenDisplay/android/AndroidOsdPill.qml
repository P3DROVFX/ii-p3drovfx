import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The collapsed OSD: mode button, slider, "more" button. Stacked from the bottom up, so the
 * ringer drawer opens over the top without moving anything else.
 */
Item {
    id: root

    required property var osd
    property real sliderHeight: 254
    property bool drawerOpen: false
    property real drawerProgress: 0

    signal drawerToggled()
    signal drawerDismissed()
    signal expandRequested()

    readonly property bool dragging: slider.pressed
    readonly property real drawerExtent: osd.isAudioIndicator ? ringer.drawerExtent : 0
    /** The drawer's top option is a circle when selected, and the pill keeps round for it. */
    readonly property bool roundTop: ringer.current === 0

    /** How far a drag has gone past the end of the track, damped; the window moves by it. */
    readonly property real overscroll: {
        if (!slider.pressed || !dragPoint.active)
            return 0;
        const y = dragPoint.point.position.y;
        const past = y < 0 ? y : Math.max(0, y - slider.height);
        const max = AndroidOsdStyle.maxOverscroll;
        return Math.sign(past) * max * (1 - Math.exp(-Math.abs(past) / (max * 4)));
    }

    implicitWidth: AndroidOsdStyle.pillWidth

    AndroidOsdRinger {
        id: ringer
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: slider.top
        anchors.bottomMargin: AndroidOsdStyle.gap
        visible: root.osd.isAudioIndicator
        open: root.drawerOpen
        progress: root.drawerProgress
        onToggleRequested: {
            root.drawerToggled();
            root.osd.keepOpen();
        }
        onModePicked: {
            root.drawerDismissed();
            root.osd.keepOpen();
        }
    }

    AndroidOsdButton {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: slider.top
        anchors.bottomMargin: AndroidOsdStyle.gap
        visible: !root.osd.isAudioIndicator
        readonly property bool keyboard: root.osd.currentIndicator === "keyboardBrightness"
        toggled: keyboard ? GlobalStates.oskOpen : Appearance.m3colors.darkmode
        iconName: keyboard ? "keyboard" : (toggled ? "dark_mode" : "light_mode")
        tooltip: keyboard
            ? (toggled ? Translation.tr("Close keyboard") : Translation.tr("Open keyboard"))
            : Translation.tr("Dark mode")
        onClicked: {
            if (keyboard)
                GlobalStates.oskOpen = !GlobalStates.oskOpen;
            else if (toggled)
                DarkModeService.disableDarkMode();
            else
                DarkModeService.enableDarkMode();
            root.osd.keepOpen();
        }
    }

    StyledVerticalSlider {
        id: slider
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: more.top
        anchors.bottomMargin: AndroidOsdStyle.gap
        width: AndroidOsdStyle.thumbLength
        height: root.sliderHeight
        trackColor: AndroidOsdStyle.track
        trackContentColor: AndroidOsdStyle.trackContent
        value: Math.min(1, root.osd.currentValue)
        rawValue: root.osd.currentValue
        materialSymbol: root.osd.currentIcon
        showValueLabel: Config.options.osd.showValues
        // A new indicator starts on its own value instead of sweeping over from the last one's.
        animateValue: root.osd.indicatorSettled
        onMoved: root.osd.updateIndicatorValue(value)

        PointHandler {
            id: dragPoint
        }
    }

    AndroidOsdButton {
        id: more
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: AndroidOsdStyle.gap
        plain: true
        tooltip: Translation.tr("Expand OSD")
        onClicked: root.expandRequested()

        contentItem: Item {
            AndroidOsdMediaBars {
                anchors.centerIn: parent
                playing: root.osd.isAudioIndicator && (MprisController.activePlayer?.isPlaying ?? false)
            }
        }
    }
}
