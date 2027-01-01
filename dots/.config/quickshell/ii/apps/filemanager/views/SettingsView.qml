pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Dedicated M3E Settings page (loc === "settings") mounted lazily in PanesHost.
 * Material 3 Expressive segmented grouped list: no borders, no nested cards,
 * expressive corner radii (outer 22px / inner 6px), aligned leading icons & trailing controls.
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0

    property int thumbBytes: 0
    property int thumbCount: 0
    property bool clearingCache: false
    property string helperMsg: ""
    // The service downloads a missing helper by itself, so its state, not a click, says busy.
    readonly property bool helperBusy: FileManagerService.helperBuilding || FileManagerService.helperFetching
    property bool sysIntBusy: false
    property var sysInt: FileManagerService.systemIntegrationStatus ?? ({})

    function refreshCacheStats(): void {
        FileManagerService.getThumbCacheStats(res => {
            if (res && res.ok) {
                root.thumbBytes = Number(res.bytes ?? 0);
                root.thumbCount = Number(res.count ?? 0);
            }
        });
    }

    function refreshSystemIntegration(): void {
        FileManagerService.loadSystemIntegrationStatus(res => {
            if (res && res.ok)
                root.sysInt = res.status || res;
        });
    }

    function applySystemIntegration(action: string, arg: string): void {
        if (root.sysIntBusy)
            return;
        root.sysIntBusy = true;
        FileManagerService.runSystemIntegration(action, arg || "", res => {
            root.sysIntBusy = false;
            if (res && res.ok) {
                if (res.status)
                    root.sysInt = res.status;
                if (res.message)
                    root.store.showToast(String(res.message), "check_circle", "", null);
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Integration update failed")), "error", "", null);
                root.refreshSystemIntegration();
            }
        });
    }

    Component.onCompleted: {
        root.refreshCacheStats();
        root.refreshSystemIntegration();
    }

    component ShortcutPill: Rectangle {
        required property var modelData
        readonly property string caption: String(modelData ?? "")
        implicitHeight: 28
        implicitWidth: pillText.implicitWidth + 18
        radius: Math.round(9 * Appearance.rounding.scale)
        color: FileManagerStyle.colSurfaceHigh

        StyledText {
            id: pillText
            anchors.centerIn: parent
            text: parent.caption
            font.pixelSize: 12
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesCondensed
            color: FileManagerStyle.colOnSurface
        }
    }

    component SettingsSectionHeader: RowLayout {
        property string label: ""
        property string icon: ""
        Layout.fillWidth: true
        Layout.topMargin: 8
        Layout.bottomMargin: 4
        Layout.leftMargin: 6
        spacing: 8

        MaterialSymbol {
            visible: parent.icon.length > 0
            text: parent.icon
            iconSize: 16
            color: FileManagerStyle.colPrimary
            Layout.alignment: Qt.AlignVCenter
        }

        StyledText {
            text: parent.label
            font.pixelSize: 12
            font.weight: Font.Bold
            font.letterSpacing: 0.6
            font.variableAxes: FileManagerStyle.axesRound
            color: FileManagerStyle.colPrimary
            Layout.alignment: Qt.AlignVCenter
        }
    }

    component SettingsRow: Rectangle {
        id: rowRoot
        property string icon: ""
        property string title: ""
        property string subtitle: ""
        property color subtitleColor: FileManagerStyle.colSubtext
        property string position: "single" // "single" | "top" | "middle" | "bottom"
        property bool accentIcon: false
        default property alias trailing: trailingSlot.data

        readonly property real outerR: Math.round(22 * Appearance.rounding.scale)
        readonly property real innerR: Math.round(6 * Appearance.rounding.scale)

        Layout.fillWidth: true
        implicitHeight: Math.max(64, rowLayout.implicitHeight + 24)
        topLeftRadius: (position === "single" || position === "top") ? outerR : innerR
        topRightRadius: (position === "single" || position === "top") ? outerR : innerR
        bottomLeftRadius: (position === "single" || position === "bottom") ? outerR : innerR
        bottomRightRadius: (position === "single" || position === "bottom") ? outerR : innerR
        color: FileManagerStyle.colSurface

        RowLayout {
            id: rowLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 14

            Rectangle {
                visible: rowRoot.icon.length > 0
                Layout.preferredWidth: 38
                Layout.preferredHeight: 38
                Layout.alignment: Qt.AlignVCenter
                radius: Math.round(13 * Appearance.rounding.scale)
                color: rowRoot.accentIcon
                    ? FileManagerStyle.colPrimaryContainer
                    : FileManagerStyle.colSurfaceHigh

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: rowRoot.icon
                    iconSize: 20
                    color: rowRoot.accentIcon
                        ? FileManagerStyle.colOnPrimaryContainer
                        : FileManagerStyle.colOnSurfaceVariant
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: rowRoot.title
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colOnSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    visible: rowRoot.subtitle.length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: rowRoot.subtitle
                    font.pixelSize: 12
                    color: rowRoot.subtitleColor
                }
            }

            RowLayout {
                id: trailingSlot
                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                spacing: 8
            }
        }
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentWrap.implicitHeight + 64
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        TouchpadScrollHandler {
            flickable: scroll
            forceEnabled: root.store ? root.store.smoothScroll : true
            bounce: true
        }

        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: contentWrap
            width: Math.min(820, parent.width - 56)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 28
            spacing: 14

            // ── Expressive Page Hero ────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: heroRow.implicitHeight + 36
                radius: Math.round(28 * Appearance.rounding.scale)
                color: FileManagerStyle.colSurfaceLow

                RowLayout {
                    id: heroRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 22
                    anchors.rightMargin: 22
                    spacing: 16

                    Item {
                        Layout.preferredWidth: 54
                        Layout.preferredHeight: 54
                        Layout.alignment: Qt.AlignVCenter

                        MaterialShape {
                            anchors.fill: parent
                            shape: MaterialShape.Shape.Cookie7Sided
                            color: FileManagerStyle.colPrimaryContainer
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "tune"
                            iconSize: 26
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Settings")
                            font.pixelSize: 28
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDisplay
                            color: FileManagerStyle.colOnSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: Translation.tr("Preferences, startup behavior, per-folder view memory, and backend tools")
                            font.pixelSize: 13
                            color: FileManagerStyle.colSubtext
                        }
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 30
                        implicitWidth: badgeRow.implicitWidth + 20
                        radius: 15
                        color: FileManagerService.usingNativeHelper
                            ? FileManagerStyle.colTertiaryContainer
                            : FileManagerStyle.colSurfaceHigh

                        Row {
                            id: badgeRow
                            anchors.centerIn: parent
                            spacing: 6

                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: FileManagerService.usingNativeHelper ? "bolt" : "terminal"
                                iconSize: 15
                                color: FileManagerService.usingNativeHelper
                                    ? FileManagerStyle.colOnTertiaryContainer
                                    : FileManagerStyle.colOnSurfaceVariant
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: FileManagerService.usingNativeHelper
                                    ? Translation.tr("C++17 Native")
                                    : Translation.tr("Python Fallback")
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerService.usingNativeHelper
                                    ? FileManagerStyle.colOnTertiaryContainer
                                    : FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }

            // ── Section: Startup & Navigation ───────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "explore"
                    label: Translation.tr("STARTUP & NAVIGATION")
                }

                SettingsRow {
                    position: "top"
                    icon: "history"
                    title: Translation.tr("Continue where you left off")
                    subtitle: Translation.tr("Reopen the last visited folder or page when launching File Manager")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.continueLastLocation
                        onClicked: {
                            root.store.continueLastLocation = checked;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "view_quilt"
                    title: Translation.tr("Remember view & sort per folder")
                    subtitle: Translation.tr("Each folder keeps its own grid/list mode, sort order, and item size")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.rememberFolderView
                        onClicked: {
                            root.store.rememberFolderView = checked;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "explore"
                    accentIcon: true
                    title: Translation.tr("Welcome popup & guided tour")
                    subtitle: Translation.tr("Turn on to show the first-run welcome card right now and on next launch")

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 10

                        RippleButtonWithIcon {
                            implicitHeight: 34
                            buttonRadius: Appearance.rounding.full
                            colBackground: FileManagerStyle.colSecondaryContainer
                            colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                            colRipple: FileManagerStyle.colSecondaryContainerActive
                            colText: FileManagerStyle.colOnSecondaryContainer
                            materialIcon: "play_arrow"
                            mainText: Translation.tr("Start tour")
                            textPixelSize: 12
                            iconPixelSize: 16
                            onClicked: root.store.startOnboardingTour()
                        }

                        StyledSwitch {
                            Layout.alignment: Qt.AlignVCenter
                            checked: !root.store.onboardingSeen || root.store.onboardingMode !== ""
                            onClicked: {
                                if (checked) {
                                    root.store.onboardingSeen = false;
                                    root.store.savePrefs();
                                    root.store.openOnboardingWelcome();
                                } else {
                                    root.store.dismissOnboarding(false);
                                }
                            }
                        }
                    }
                }
            }

            // ── Section: Display & Scaling ──────────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "aspect_ratio"
                    label: Translation.tr("DISPLAY & SCALING")
                }

                SettingsRow {
                    position: "top"
                    icon: "zoom_in"
                    title: Translation.tr("Interface scale")
                    subtitle: Translation.tr("Overall zoom for the File Manager window on top of automatic screen fit")

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 10

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitHeight: 28
                            implicitWidth: uiScaleLbl.implicitWidth + 16
                            radius: Math.round(9 * Appearance.rounding.scale)
                            color: FileManagerStyle.colSurfaceHigh

                            StyledText {
                                id: uiScaleLbl
                                anchors.centerIn: parent
                                text: `${Math.round(uiScaleSlider.value)}%`
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        M3ESplitTrackSlider {
                            id: uiScaleSlider
                            Layout.alignment: Qt.AlignVCenter
                            from: 75
                            to: 130
                            stepSize: 5
                            snapToStep: true
                            valueSuffix: "%"
                            leadingIcon: "text_decrease"
                            trailingIcon: "text_increase"
                            trackWidth: 160
                            value: Math.round(root.store.uiScale * 100)
                            onCommitted: v => root.store.setUiScale(v / 100)
                        }

                        Binding {
                            target: uiScaleSlider
                            property: "value"
                            value: Math.round(root.store.uiScale * 100)
                            when: !uiScaleSlider.dragging
                        }

                        RippleButton {
                            visible: Math.abs(root.store.uiScale - 1.0) >= 0.005
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: 17
                            padding: 0
                            colBackground: FileManagerStyle.colSurfaceHigh
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            onClicked: root.store.setUiScale(1.0)

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "restart_alt"
                                iconSize: 18
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                            StyledToolTip { text: Translation.tr("Reset to 100%") }
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "density_medium"
                    title: Translation.tr("Sidebar density")
                    subtitle: Translation.tr("Height of its rows. Drag its edge to change the width, double-click it to reset")

                    Repeater {
                        model: [
                            { id: "comfortable", label: Translation.tr("Comfortable"), icon: "density_large" },
                            { id: "compact", label: Translation.tr("Compact"), icon: "density_medium" },
                            { id: "dense", label: Translation.tr("Dense"), icon: "density_small" }
                        ]
                        M3EChip {
                            required property var modelData
                            Layout.alignment: Qt.AlignVCenter
                            label: modelData.label
                            symbol: modelData.icon
                            selected: root.store.sidebarDensity === modelData.id
                            onClicked: {
                                root.store.sidebarDensity = modelData.id;
                                root.store.scheduleSave();
                            }
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "content_paste"
                    title: Translation.tr("Clipboard in the sidebar")
                    subtitle: Translation.tr("Shows the files that were copied or cut, ready to paste")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.sidebarClipboard
                        onClicked: {
                            root.store.sidebarClipboard = checked;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "view_sidebar"
                    title: Translation.tr("Sidebars & details scale")
                    subtitle: Translation.tr("Adjust the size and proportion of the left sidebar and right details panel relative to content")

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 10

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitHeight: 28
                            implicitWidth: sidebarScaleLbl.implicitWidth + 16
                            radius: Math.round(9 * Appearance.rounding.scale)
                            color: FileManagerStyle.colSurfaceHigh

                            StyledText {
                                id: sidebarScaleLbl
                                anchors.centerIn: parent
                                text: `${Math.round(sidebarScaleSlider.value)}%`
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        M3ESplitTrackSlider {
                            id: sidebarScaleSlider
                            Layout.alignment: Qt.AlignVCenter
                            from: 85
                            to: 135
                            stepSize: 5
                            snapToStep: true
                            valueSuffix: "%"
                            leadingIcon: "remove"
                            trailingIcon: "add"
                            trackWidth: 160
                            value: Math.round(root.store.sidebarScale * 100)
                            onCommitted: v => root.store.setSidebarScale(v / 100)
                        }

                        Binding {
                            target: sidebarScaleSlider
                            property: "value"
                            value: Math.round(root.store.sidebarScale * 100)
                            when: !sidebarScaleSlider.dragging
                        }

                        RippleButton {
                            visible: Math.abs(root.store.sidebarScale - 1.0) >= 0.005
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: 17
                            padding: 0
                            colBackground: FileManagerStyle.colSurfaceHigh
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            onClicked: root.store.setSidebarScale(1.0)

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "restart_alt"
                                iconSize: 18
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                            StyledToolTip { text: Translation.tr("Reset to 100%") }
                        }
                    }
                }
            }

            // ── Section: Appearance & Files ─────────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "palette"
                    label: Translation.tr("APPEARANCE & FILES")
                }

                SettingsRow {
                    position: "top"
                    icon: "grid_view"
                    title: Translation.tr("Default folder view")
                    subtitle: Translation.tr("For every folder that has no layout of its own")

                    M3EChip {
                        Layout.alignment: Qt.AlignVCenter
                        label: Translation.tr("Grid")
                        symbol: "grid_view"
                        selected: root.store.defaultView === "grid"
                        onClicked: {
                            root.store.setDefaultView("grid");
                        }
                    }

                    M3EChip {
                        Layout.alignment: Qt.AlignVCenter
                        label: Translation.tr("List")
                        symbol: "view_list"
                        selected: root.store.defaultView === "list"
                        onClicked: {
                            root.store.setDefaultView("list");
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "category"
                    title: Translation.tr("Use Material Symbols icons")
                    subtitle: Translation.tr("Replace dedicated file and folder artwork with Material Symbols across all views")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.simpleIcons
                        onClicked: {
                            root.store.simpleIcons = checked;
                            if (checked)
                                root.store.packIcons = false;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "folder_special"
                    title: Translation.tr("Use my icon pack")
                    subtitle: FileManagerIcons.themeName.length > 0
                        ? Translation.tr("Drawing files and folders with %1").arg(FileManagerIcons.themeName)
                        : Translation.tr("Draw files and folders with the icon pack your desktop is using")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.packIcons
                        onClicked: {
                            root.store.packIcons = checked;
                            if (checked)
                                root.store.simpleIcons = false;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "swipe_vertical"
                    title: Translation.tr("Smooth kinetic scrolling")
                    subtitle: Translation.tr("Enable inertia and rubber-band bounce on touchpad and wheel scroll")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.smoothScroll
                        onClicked: {
                            root.store.smoothScroll = checked;
                            root.store.scheduleSave();
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "visibility"
                    title: Translation.tr("Show hidden files")
                    subtitle: Translation.tr("Display dotfiles and hidden directories by default")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.showHidden
                        onClicked: root.store.toggleHidden()
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "search"
                    title: Translation.tr("Search when typing")
                    subtitle: Translation.tr("Start searching immediately when typing in a folder, without pressing Ctrl+F")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        checked: root.store.searchOnType
                        onClicked: {
                            root.store.searchOnType = checked;
                            root.store.scheduleSave();
                        }
                    }
                }
            }

            // ── Section: Performance & Backend ──────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "speed"
                    label: Translation.tr("PERFORMANCE & BACKEND")
                }

                SettingsRow {
                    position: "top"
                    icon: "photo_library"
                    title: Translation.tr("Thumbnail cache")
                    subtitle: `${Fmt.fmtSize(root.thumbBytes)} · ${root.thumbCount} ${Translation.tr("files")}`

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 38
                        buttonRadius: 19
                        padding: 0
                        enabled: !root.clearingCache
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        onClicked: {
                            root.clearingCache = true;
                            FileManagerService.clearThumbCache(() => {
                                root.clearingCache = false;
                                root.refreshCacheStats();
                                root.store.showToast(Translation.tr("Thumbnail cache cleared"), "cleaning_services", "", null);
                            });
                        }
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.clearingCache ? Translation.tr("Clearing...") : Translation.tr("Clear cache")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "memory"
                    accentIcon: !!FileManagerService.usingNativeHelper
                    title: Translation.tr("Native C++ helper")
                    subtitle: root.helperMsg.length > 0
                        ? root.helperMsg
                        : (FileManagerService.usingNativeHelper
                            ? Translation.tr("Active (fast C++17 backend)")
                            : (FileManagerService.helperError.length > 0
                                ? `${Translation.tr("Python fallback active")} · ${FileManagerService.helperError}`
                                : Translation.tr("Python fallback active")))
                    subtitleColor: FileManagerService.usingNativeHelper
                        ? FileManagerStyle.colPrimary
                        : FileManagerStyle.colSubtext

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 38
                        buttonRadius: 19
                        padding: 0
                        enabled: !root.helperBusy
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        onClicked: {
                            root.helperMsg = "";
                            FileManagerService.getHelper("rebuild", res => {
                                root.helperMsg = res && res.ok ? Translation.tr("Built successfully") : "";
                            });
                        }
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: FileManagerService.helperBuilding ? Translation.tr("Building...") : Translation.tr("Build here")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }

                    RippleButton {
                        visible: FileManagerService.helperCanDownload
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 38
                        buttonRadius: 19
                        padding: 0
                        enabled: !root.helperBusy
                        colBackground: FileManagerStyle.colPrimaryContainer
                        colBackgroundHover: FileManagerStyle.colPrimaryContainerHover
                        onClicked: {
                            root.helperMsg = "";
                            FileManagerService.getHelper("fetch", res => {
                                root.helperMsg = res && res.ok ? Translation.tr("Downloaded successfully") : "";
                            });
                        }
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: FileManagerService.helperFetching ? Translation.tr("Downloading...") : Translation.tr("Download")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }
                }
            }

            // ── Section: System Integration (Phase 14 — all toggles opt-in & reversible) ─
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "desktop_windows"
                    label: Translation.tr("SYSTEM INTEGRATION")
                }

                SettingsRow {
                    position: "top"
                    icon: "apps"
                    accentIcon: !!root.sysInt.desktopInstalled
                    title: Translation.tr("Desktop launcher & .desktop entry")
                    subtitle: root.sysInt.desktopInstalled
                        ? Translation.tr("Installed (~/.local/share/applications/ii-filemanager.desktop & ~/.local/bin/ii-filemanager)")
                        : Translation.tr("Optional standalone desktop entry and CLI launcher (reversible)")

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        enabled: !root.sysIntBusy
                        checked: !!root.sysInt.desktopInstalled
                        onClicked: {
                            const want = !root.sysInt.desktopInstalled;
                            checked = Qt.binding(() => !!root.sysInt.desktopInstalled);
                            root.applySystemIntegration(want ? "install-desktop" : "uninstall-desktop", "");
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "folder_special"
                    accentIcon: !!root.sysInt.isDefaultFileManager
                    title: Translation.tr("Default file manager & Show in folder")
                    subtitle: {
                        if (root.sysInt.isDefaultFileManager) {
                            const prev = String(root.sysInt.savedPreviousMime || "");
                            return prev.length > 0
                                ? Translation.tr("Active (inode/directory + FileManager1 D-Bus · toggle off to restore %1)").arg(prev)
                                : Translation.tr("Active (inode/directory + FileManager1 D-Bus)");
                        }
                        const cur = String(root.sysInt.currentDefaultMime || "");
                        return cur.length > 0
                            ? Translation.tr("Currently %1 — toggle on to handle xdg-open & browser 'Show in folder'").arg(cur)
                            : Translation.tr("Handle inode/directory and org.freedesktop.FileManager1 D-Bus requests");
                    }

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        enabled: !root.sysIntBusy
                        checked: !!root.sysInt.isDefaultFileManager
                        onClicked: {
                            const want = !root.sysInt.isDefaultFileManager;
                            checked = Qt.binding(() => !!root.sysInt.isDefaultFileManager);
                            root.applySystemIntegration(want ? "enable-default-fm" : "disable-default-fm", "");
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "keyboard"
                    accentIcon: !!root.sysInt.hyprKeybindEnabled
                    title: Translation.tr("Hyprland Super + E keybind")
                    subtitle: {
                        if (root.sysInt.hyprKeybindEnabled)
                            return Translation.tr("Active in ~/.config/hypr/custom/variables.lua — works even when the ii shell is stopped");
                        const cur = String(root.sysInt.hyprCurrentFileManager || "");
                        return cur.length > 0
                            ? Translation.tr("Currently '%1' — toggle on to launch Files standalone with Super + E (reversible)").arg(cur)
                            : Translation.tr("Bind Super + E to Expressive File Manager standalone in custom/variables.lua");
                    }

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        enabled: !root.sysIntBusy
                        checked: !!root.sysInt.hyprKeybindEnabled
                        onClicked: {
                            const want = !root.sysInt.hyprKeybindEnabled;
                            checked = Qt.binding(() => !!root.sysInt.hyprKeybindEnabled);
                            root.applySystemIntegration(want ? "enable-hypr-keybind" : "disable-hypr-keybind", "");
                        }
                    }
                }

                SettingsRow {
                    position: "middle"
                    icon: "upload_file"
                    accentIcon: !!root.sysInt.portalEnabled
                    title: Translation.tr("XDG Desktop Portal (Open / Save dialogs)")
                    subtitle: {
                        if (root.sysInt.portalEnabled)
                            return Translation.tr("Active (org.freedesktop.impl.portal.FileChooser · rootless user override)");
                        const cur = String(root.sysInt.portalCurrentBackend || "gnome");
                        return Translation.tr("Currently '%1' — toggle on to use Files for app Open/Save dialogs").arg(cur);
                    }

                    StyledSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        enabled: !root.sysIntBusy
                        checked: !!root.sysInt.portalEnabled
                        onClicked: {
                            const want = !root.sysInt.portalEnabled;
                            checked = Qt.binding(() => !!root.sysInt.portalEnabled);
                            const fb = String(root.sysInt.portalSavedFallback || "gnome");
                            root.applySystemIntegration(want ? "enable-portal" : "disable-portal", fb);
                        }
                    }
                }

                SettingsRow {
                    position: "bottom"
                    icon: "restore"
                    title: Translation.tr("Portal fallback backend")
                    subtitle: Translation.tr("Portal restored when disabling Expressive File Manager's FileChooser")

                    Repeater {
                        model: (root.sysInt.portalAvailableFallbacks && root.sysInt.portalAvailableFallbacks.length > 0)
                            ? root.sysInt.portalAvailableFallbacks
                            : ["gnome", "gtk", "kde"]
                        delegate: M3EChip {
                            required property var modelData
                            readonly property string backendName: String(modelData || "")
                            Layout.alignment: Qt.AlignVCenter
                            label: backendName
                            selected: String(root.sysInt.portalSavedFallback || "") === backendName
                            enabled: !root.sysIntBusy
                            onClicked: root.applySystemIntegration("set-portal-fallback", backendName)
                        }
                    }
                }
            }

            // ── Section: Saved Network Servers ──────────────────────────
            ColumnLayout {
                visible: (root.store.savedServers ?? []).length > 0
                Layout.fillWidth: true
                spacing: 3

                SettingsSectionHeader {
                    icon: "dns"
                    label: Translation.tr("SAVED NETWORK SERVERS")
                }

                Repeater {
                    model: root.store.savedServers ?? []
                    delegate: SettingsRow {
                        required property var modelData
                        required property int index
                        readonly property int totalCount: (root.store.savedServers ?? []).length
                        position: totalCount <= 1 ? "single" : (index === 0 ? "top" : (index === totalCount - 1 ? "bottom" : "middle"))
                        icon: modelData.protocol === "sftp" ? "terminal" : "lan"
                        title: String(modelData.label || modelData.uri || "")
                        subtitle: String(modelData.uri || "")

                        RippleButton {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            buttonRadius: 19
                            padding: 0
                            colBackground: FileManagerStyle.colSurfaceHigh
                            colBackgroundHover: FileManagerStyle.colErrorContainer
                            onClicked: root.store.removeSavedServer(modelData.uri)
                            contentItem: MaterialSymbol {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: "delete"
                                iconSize: 18
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }

            // ── Section: Keyboard & mouse shortcuts (always last) ──────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Repeater {
                    model: [
                        {
                            header: "FILES & FOLDERS", icon: "folder_open", rows: [
                                { icon: "undo", title: "Undo last action", subtitle: "Reverses the last rename, move, copy, duplicate or trash action.", keys: ["Ctrl+Z"] },
                                { icon: "drive_file_rename_outline", title: "Rename", subtitle: "Rename the single selected item in place.", keys: ["F2", "Ctrl+R"] },
                                { icon: "file_copy", title: "Duplicate", subtitle: "Copy the selection next to the originals.", keys: ["Ctrl+D"] },
                                { icon: "delete", title: "Move to trash", subtitle: "Send the selection to XDG Trash (undoable).", keys: ["Delete"] },
                                { icon: "create_new_folder", title: "New folder", subtitle: "Create a folder in the current location.", keys: ["Ctrl+Shift+N"] },
                                { icon: "select_all", title: "Select all", subtitle: "Select every visible item.", keys: ["Ctrl+A"] },
                                { icon: "content_copy", title: "Copy", subtitle: "Copy the selection to the internal & system clipboard.", keys: ["Ctrl+C"] },
                                { icon: "link", title: "Copy path", subtitle: "Copy selected path(s) or current folder path.", keys: ["Ctrl+Shift+C"] },
                                { icon: "content_cut", title: "Cut", subtitle: "Cut the selection for a move on paste.", keys: ["Ctrl+X"] },
                                { icon: "content_paste", title: "Paste", subtitle: "Paste files or clipboard images into the current folder.", keys: ["Ctrl+V"] },
                                { icon: "open_in_new", title: "Open / Open in new tab", subtitle: "Open selected item, or open folder in a new tab.", keys: ["Enter", "Ctrl+Enter"] },
                                { icon: "open_with", title: "Move selection", subtitle: "Navigate items with arrows, Home/End; hold Shift for range.", keys: ["Arrows", "Shift+Arrows", "Home/End"] },
                                { icon: "close", title: "Clear selection", subtitle: "Deselect all items.", keys: ["Esc"] }
                            ]
                        },
                        {
                            header: "TABS, PANES & VIEW", icon: "tab", rows: [
                                { icon: "tab", title: "New / Reopen tab", subtitle: "Open a new tab or reopen the last closed tab.", keys: ["Ctrl+T", "Ctrl+Shift+T"] },
                                { icon: "tab_close", title: "Close tab", subtitle: "Close the current tab.", keys: ["Ctrl+W", "Middle click"] },
                                { icon: "swap_horiz", title: "Next / Previous tab", subtitle: "Cycle through open tabs.", keys: ["Ctrl+Tab", "Ctrl+Shift+Tab"] },
                                { icon: "pin", title: "Jump to tab 1–9", subtitle: "Switch directly to a tab by number.", keys: ["Alt+1…9"] },
                                { icon: "splitscreen_right", title: "Split view / Switch pane", subtitle: "Toggle dual-pane layout or move focus to the other pane.", keys: ["Ctrl+S", "F3", "Tab", "F6"] },
                                { icon: "grid_view", title: "Grid / List view", subtitle: "Switch between Grid and List layouts.", keys: ["Ctrl+1", "Ctrl+2"] },
                                { icon: "zoom_in", title: "Tile size", subtitle: "Increase, decrease, or reset grid tile size.", keys: ["Ctrl++", "Ctrl+-", "Ctrl+0"] },
                                { icon: "visibility", title: "Toggle hidden files", subtitle: "Show or hide dotfiles.", keys: ["Ctrl+H"] },
                                { icon: "dock_to_left", title: "Toggle sidebar", subtitle: "Collapse or expand the navigation rail.", keys: ["Ctrl+B"] },
                                { icon: "info", title: "Toggle details panel", subtitle: "Show or hide the contextual properties sheet.", keys: ["Ctrl+I", "Alt+Enter"] },
                                { icon: "arrow_back", title: "Go back / forward / up", subtitle: "Walk history or move to the parent folder.", keys: ["Alt+Left", "Alt+Right", "Alt+Up"] },
                                { icon: "home", title: "Go to Home", subtitle: "Jump to the Home dashboard.", keys: ["Alt+Home"] },
                                { icon: "refresh", title: "Reload folder", subtitle: "Refresh the current folder listing.", keys: ["F5"] },
                                { icon: "terminal", title: "Open terminal here", subtitle: "Launch your terminal in the current folder.", keys: ["F4"] },
                                { icon: "search", title: "Focus search", subtitle: "Jump to the search field.", keys: ["Ctrl+F"] },
                                { icon: "edit_location", title: "Edit location", subtitle: "Type a path directly in the breadcrumb (Tab completes).", keys: ["Ctrl+L"] },
                                { icon: "settings", title: "Open Settings", subtitle: "Jump directly to File Manager settings.", keys: ["Ctrl+,"] }
                            ]
                        },
                        {
                            header: "MOUSE & POINTER", icon: "mouse", rows: [
                                { icon: "menu", title: "Context menu", subtitle: "Open the grouped actions menu.", keys: ["Right click"] },
                                { icon: "select_all", title: "Marquee select", subtitle: "Drag on empty space to select a group of items.", keys: ["Left drag"] },
                                { icon: "add", title: "Add to selection", subtitle: "Hold Ctrl while clicking or dragging to extend the selection.", keys: ["Ctrl + click"] }
                            ]
                        }
                    ]

                    delegate: ColumnLayout {
                        required property var modelData
                        property var group: modelData
                        Layout.fillWidth: true
                        spacing: 3

                        SettingsSectionHeader {
                            icon: group.icon
                            label: Translation.tr(group.header)
                        }

                        Repeater {
                            model: group.rows

                            delegate: SettingsRow {
                                required property var modelData
                                required property int index
                                property var row: modelData
                                position: group.rows.length <= 1 ? "single" : (index === 0 ? "top" : (index === group.rows.length - 1 ? "bottom" : "middle"))
                                icon: row.icon
                                title: Translation.tr(row.title)
                                subtitle: Translation.tr(row.subtitle)

                                RowLayout {
                                    Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                                    spacing: 6

                                    Repeater {
                                        model: row.keys
                                        delegate: ShortcutPill {}
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
