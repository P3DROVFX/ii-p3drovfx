import qs
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ToolTip {
    id: root
    property bool extraVisibleCondition: true
    property bool alternativeVisibleCondition: false
    // Tooltips started out as a sidebar-only thing, so they stay hidden unless
    // some overlay is open. Bar widgets, which are hovered with nothing else on
    // screen, opt out of that gate.
    property bool requireOverlay: true
    /** Widest the bubble's text may run before wrapping, inside its window; 0 keeps it on one line. */
    property real maxTextWidth: 400
    readonly property real windowWidth: parent?.Window.width ?? 0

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
        family: Appearance.font.family.main
        variableAxes: Appearance.font.variableAxes.main
        pixelSize: Appearance?.font.pixelSize.smaller ?? 14
        hintingPreference: Font.PreferNoHinting // Prevent shaky text
    }
    

    delay: 0
    enabled: Config.options.bar.tooltips.enableTooltips
    visible: internalVisibleCondition
    
    // Hundreds of tooltips exist per shell and almost none are ever on screen, so the
    // bubble (text layout, three animated Behaviors) is built on show and dropped once
    // its exit animation has settled. It is created hidden and revealed a turn later,
    // so the grow-in animation still plays on every show.
    // `lingering` mirrors the bubble's `isVisible` imperatively: read in the `active`
    // binding, it re-evaluated `active` while the Loader was creating or destroying
    // the bubble - a binding loop on every show and hide.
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
        sourceComponent: StyledToolTipContent {
            font: root.font
            text: root.text
            shown: root.visible && contentLoader.revealed
            horizontalPadding: root.horizontalPadding
            verticalPadding: root.verticalPadding
            maxTextWidth: root.maxTextWidth > 0 && root.windowWidth > 160
                ? Math.min(root.maxTextWidth, root.windowWidth - 48) : root.maxTextWidth
        }
    }
}
