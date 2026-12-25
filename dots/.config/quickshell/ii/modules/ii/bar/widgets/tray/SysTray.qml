import qs
import qs.modules.ii.bar.shared
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: sysTrayRoot
    implicitWidth: hasItems ? gridLayout.implicitWidth : 0
    // Blank sides at rest, for the bar to space the ink: the overflow chevron is 12 of
    // its glyph's 24 units inside a wider button; a circled item has 3 px around a 20 px icon.
    readonly property real _chevronBearing: trayOverflowButton.visible
        ? (trayOverflowButton.width - Appearance.font.pixelSize.larger * 12 / 24) / 2 : 0
    readonly property real _itemBearing: sysTrayRoot.circleItems ? 3 : 0
    readonly property real barBearingLeft: trayOverflowButton.visible && !sysTrayRoot.invertSide ? _chevronBearing : _itemBearing
    readonly property real barBearingRight: trayOverflowButton.visible && (sysTrayRoot.invertSide || sysTrayRoot.pinnedItems.length === 0) ? _chevronBearing : _itemBearing
    // Vertical: the chevron is turned a quarter, so its 12 units run along the bar.
    readonly property real _chevronBearingV: trayOverflowButton.visible
        ? (trayOverflowButton.height - Appearance.font.pixelSize.larger * 12 / 24) / 2 : 0
    readonly property real barBearingTop: trayOverflowButton.visible && !sysTrayRoot.invertSide ? _chevronBearingV : _itemBearing
    readonly property real barBearingBottom: trayOverflowButton.visible && (sysTrayRoot.invertSide || sysTrayRoot.pinnedItems.length === 0) ? _chevronBearingV : _itemBearing
    implicitHeight: hasItems ? gridLayout.implicitHeight : 0
    property bool vertical: false
    property bool invertSide: false
    property bool trayOverflowOpen: false
    property bool showSeparator: true
    property bool showOverflowMenu: true
    property bool circleItems: false
    property var activeMenu: null

    property var pinnedItems: TrayService.pinnedItems
    property var unpinnedItems: TrayService.unpinnedItems
    readonly property bool hasItems: pinnedItems.length > 0 || unpinnedItems.length > 0
    // Read by BarComponent, which cannot measure this while it keeps it hidden.
    readonly property bool barHasContent: hasItems
    visible: hasItems

    onUnpinnedItemsChanged: {
        if (unpinnedItems.length === 0)
            closeOverflowMenu();
    }

    readonly property var overflowWindow: overflowPopupLoader.item?.item ?? null
    // overflowPopup's id lives inside the Loader's component, out of scope here.
    readonly property bool overflowIpcActive: overflowPopupLoader.item?._ipcActive ?? false

    function grabFocus() {
        focusGrab.wanted = true;
    }

    function closeActiveMenu() {
        if (!sysTrayRoot.activeMenu)
            return;
        if (typeof sysTrayRoot.activeMenu.close === "function")
            sysTrayRoot.activeMenu.close();
        sysTrayRoot.activeMenu = null;
    }

    function setExtraWindowAndGrabFocus(window) {
        if (sysTrayRoot.activeMenu && sysTrayRoot.activeMenu !== window)
            sysTrayRoot.closeActiveMenu();
        sysTrayRoot.activeMenu = window;
        sysTrayRoot.grabFocus();
    }

    function releaseFocus() {
        if (!sysTrayRoot.trayOverflowOpen)
            focusGrab.wanted = false;
    }

    function closeOverflowMenu() {
        sysTrayRoot.closeActiveMenu();
        sysTrayRoot.trayOverflowOpen = false;
        focusGrab.wanted = false;
    }

    onTrayOverflowOpenChanged: {
        if (sysTrayRoot.trayOverflowOpen) {
            if (overflowPopupLoader.item)
                overflowPopupLoader.item._clickActive = true;
        } else {
            sysTrayRoot.closeActiveMenu();
            if (overflowPopupLoader.item)
                overflowPopupLoader.item.close();
            if (GlobalStates.isBarPopupOpen("tray"))
                GlobalStates.closeBarPopup("tray");
            focusGrab.wanted = false;
        }
    }

    Connections {
        target: GlobalStates
        function onOpenBarPopupsChanged() {
            if (GlobalStates.isBarPopupOpen("tray")) {
                sysTrayRoot.trayOverflowOpen = true;
            } else if (!focusGrab.wanted) {
                sysTrayRoot.closeOverflowMenu();
            }
        }
    }

    HyprlandFocusGrab {
        id: focusGrab
        property bool wanted: false

        // The popup window only exists a moment after trayOverflowOpen flips, so grabbing
        // eagerly would start a grab with no windows in it — Hyprland clears those
        // immediately and the popup would snap shut before it finished opening.
        // The overflow panel dismisses itself like other bar popups. Keep this
        // grab for the nested app menus, which need their own window list.
        active: wanted && !sysTrayRoot.overflowIpcActive && sysTrayRoot.activeMenu !== null
        // A menu's cascaded submenus are popups of their own; a click in one
        // must not read as a click away from the menu.
        windows: [sysTrayRoot.overflowWindow, sysTrayRoot.activeMenu].concat(sysTrayRoot.activeMenu?.cascadeWindows ?? [])
        onCleared: {
            if (sysTrayRoot.overflowIpcActive)
                return;
            // Close the menu before collapsing the overflow popup: the menu window is
            // anchored to an item living inside that popup, so tearing the popup down
            // first leaves the anchor pointing into a destroyed window.
            sysTrayRoot.closeActiveMenu();
            sysTrayRoot.trayOverflowOpen = false;
        }
    }

    GridLayout {
        id: gridLayout
        columns: sysTrayRoot.vertical ? 1 : -1
        anchors.fill: parent
        rowSpacing: sysTrayRoot.circleItems ? 4 : 8
        columnSpacing: sysTrayRoot.circleItems ? 4 : 15

        RippleButton {
            id: trayOverflowButton
            visible: sysTrayRoot.showOverflowMenu && sysTrayRoot.unpinnedItems.length > 0
            toggled: sysTrayRoot.trayOverflowOpen
            property bool containsMouse: hovered

            downAction: () => sysTrayRoot.trayOverflowOpen = !sysTrayRoot.trayOverflowOpen

            Layout.fillHeight: !sysTrayRoot.vertical
            Layout.fillWidth: sysTrayRoot.vertical
            background.implicitWidth: 24
            background.implicitHeight: 24
            background.anchors.centerIn: this
            colBackgroundToggled: Appearance.colors.colSecondaryContainer
            colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
            colRippleToggled: Appearance.colors.colSecondaryContainerActive

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                iconSize: Appearance.font.pixelSize.larger
                text: "expand_more"
                horizontalAlignment: Text.AlignHCenter
                color: sysTrayRoot.trayOverflowOpen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                rotation: (sysTrayRoot.trayOverflowOpen ? 180 : 0) - (90 * sysTrayRoot.vertical) + (180 * sysTrayRoot.invertSide)
                Behavior on rotation {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            Loader {
                id: overflowPopupLoader
                active: sysTrayRoot.unpinnedItems.length > 0 && (sysTrayRoot.trayOverflowOpen || GlobalStates.isBarPopupOpen("tray") || (item?.active ?? false))
                sourceComponent: StyledPopup {
                    id: overflowPopup
                    popupId: "tray"
                    hoverTarget: trayOverflowButton
                    forceClick: true
                    touchToggle: false
                    selfDismiss: sysTrayRoot.activeMenu === null
                    // Mirror dismissal back to the button's state. Avoid binding
                    // _clickActive because StyledPopup clears it on dismissal.
                    on_ClickActiveChanged: {
                        if (!_clickActive && sysTrayRoot.trayOverflowOpen && !_ipcActive)
                            sysTrayRoot.trayOverflowOpen = false;
                    }
                    Component.onCompleted: {
                        if (sysTrayRoot.trayOverflowOpen)
                            _clickActive = true;
                    }
                    active: sysTrayRoot.unpinnedItems.length > 0 && (_computedActive || _isClosing)

                    GridLayout {
                        id: trayOverflowLayout
                        anchors.centerIn: parent
                        columns: Math.ceil(Math.sqrt(sysTrayRoot.unpinnedItems.length))
                        columnSpacing: 10
                        rowSpacing: 10

                        Repeater {
                            model: ScriptModel {
                                values: sysTrayRoot.unpinnedItems
                            }

                            delegate: SysTrayItem {
                                required property SystemTrayItem modelData
                                item: modelData
                                Layout.fillHeight: !sysTrayRoot.vertical
                                Layout.fillWidth: sysTrayRoot.vertical
                                onMenuClosed: sysTrayRoot.releaseFocus()
                                onMenuOpened: qsWindow => sysTrayRoot.setExtraWindowAndGrabFocus(qsWindow)
                            }
                        }
                    }
                }
            }
        }

        Repeater {
            model: ScriptModel {
                values: sysTrayRoot.pinnedItems
            }

            delegate: Item {
                id: circleDelegate
                required property SystemTrayItem modelData
                property bool useCircle: sysTrayRoot.circleItems
                Layout.fillHeight: !sysTrayRoot.vertical && !useCircle
                Layout.fillWidth: sysTrayRoot.vertical && !useCircle
                implicitWidth: useCircle ? 26 : trayItem.implicitWidth
                implicitHeight: useCircle ? 26 : trayItem.implicitHeight

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: parent.height
                    radius: Appearance.rounding.full
                    color: Appearance.colors.colPrimaryContainer
                    visible: circleDelegate.useCircle
                }

                SysTrayItem {
                    id: trayItem
                    anchors.centerIn: parent
                    item: circleDelegate.modelData
                    onMenuClosed: sysTrayRoot.releaseFocus()
                    onMenuOpened: qsWindow => {
                        sysTrayRoot.setExtraWindowAndGrabFocus(qsWindow);
                    }
                }
            }
        }
    }
}
