import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.music
import QtQuick
import QtQuick.Controls

ToolTip {
    id: root
    property bool extraVisibleCondition: true
    property bool alternativeVisibleCondition: false
    // Matches StyledToolTip's overlay gate so music tooltips share the same policy.
    property bool requireOverlay: true
    /** Widest the bubble's text may run before wrapping; 0 keeps it on one line. */
    property real maxTextWidth: 400
    // Follows MusicStyle.dynamic in cover style and falls back to the shell theme otherwise.
    property color backgroundColor: MusicStyle.colSurfaceHigh
    property color textColor: MusicStyle.colOnSurface

    readonly property bool sidebarOpen: !GlobalStates || GlobalStates.sidebarRightOpen || GlobalStates.sidebarLeftOpen || GlobalStates.settingsOpen || GlobalStates.osdVolumeOpen || GlobalStates.wallpaperSelectorOpen || GlobalStates.cheatsheetOpen || GlobalStates.notesAppOpen || GlobalStates.clockAppOpen || GlobalStates.healthAppOpen || GlobalStates.vitalsAppOpen || GlobalStates.sessionOpen || GlobalStates.usageOpen || GlobalStates.overviewOpen || GlobalStates.modesOpen || GlobalStates.editMode || GlobalStates.islandDashboardOpen || GlobalStates.overlayOpen
    readonly property bool parentHovered: {
        if (!parent)
            return false;
        if (parent.hovered !== undefined)
            return Boolean(parent.hovered);
        if (parent.containsMouse !== undefined)
            return Boolean(parent.containsMouse);
        return true;
    }

    readonly property bool internalVisibleCondition: Config.options.bar.tooltips.enableTooltips
        && ((extraVisibleCondition && root.parentHovered) || alternativeVisibleCondition)
        && parent?.visible !== false
        && (!requireOverlay || sidebarOpen)

    verticalPadding: 5
    horizontalPadding: 10
    background: null
    font {
        family: MusicStyle.fontMain
        variableAxes: Appearance.font.variableAxes.main
        pixelSize: Appearance?.font.pixelSize.smaller ?? 14
        hintingPreference: Font.PreferNoHinting
    }

    delay: 0
    enabled: Config.options.bar.tooltips.enableTooltips
    visible: internalVisibleCondition

    contentItem: Loader {
        id: contentLoader
        property bool revealed: false
        property bool lingering: false
        active: root.visible || lingering
        onActiveChanged: if (!active) {
            revealed = false;
            lingering = false;
        }
        onLoaded: Qt.callLater(() => contentLoader.revealed = contentLoader.active)
        Connections {
            target: contentLoader.item
            function onIsVisibleChanged() {
                contentLoader.lingering = contentLoader.item?.isVisible ?? false;
            }
        }
        sourceComponent: Item {
            id: bubble
            readonly property bool shown: root.visible && contentLoader.revealed
            readonly property real textWidth: root.maxTextWidth > 0
                ? Math.min(tooltipTextObject.implicitWidth, root.maxTextWidth)
                : tooltipTextObject.implicitWidth
            readonly property bool isVisible: backgroundRectangle.implicitHeight > 0

            implicitWidth: bubble.textWidth + 2 * root.horizontalPadding
            implicitHeight: tooltipTextObject.height + 2 * root.verticalPadding

            Rectangle {
                id: backgroundRectangle
                anchors {
                    bottom: bubble.bottom
                    horizontalCenter: bubble.horizontalCenter
                }
                color: root.backgroundColor
                radius: MusicStyle.radiusTiny
                opacity: bubble.shown ? 1 : 0
                implicitWidth: bubble.shown ? (bubble.textWidth + 2 * root.horizontalPadding) : 0
                implicitHeight: bubble.shown ? (tooltipTextObject.height + 2 * root.verticalPadding) : 0
                clip: true

                Behavior on implicitWidth {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                Behavior on implicitHeight {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }

                StyledText {
                    id: tooltipTextObject
                    anchors.centerIn: parent
                    width: bubble.textWidth
                    text: root.text
                    font: root.font
                    color: root.textColor
                    wrapMode: Text.Wrap

                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation {
                            duration: MusicStyle.motionFast.duration
                            easing.type: MusicStyle.motionFast.type
                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                        }
                    }
                }
            }
        }
    }
}
