pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.widgets
import qs.services

Item {
    id: root
    anchors.fill: parent
    property bool showBackButton: false
    signal goBack()
    property alias activeSubPage: subPageOverlay.activeSubPage

    property int tab: 0
    property bool sizeTools: false
    readonly property bool wide: width >= 1060
    readonly property var tabs: [
        { label: Translation.tr("Results"), icon: "view_list" },
        { label: Translation.tr("On open"), icon: "start" },
        { label: Translation.tr("Layout"), icon: "aspect_ratio" },
        { label: Translation.tr("Panels"), icon: "widgets" }
    ]

    onTabChanged: controls.contentY = 0

    // Search can open this page directly at a section, including a hidden size group.
    function reveal(target) {
        if (!target)
            return;
        const matches = item => item.title === target || item.text === target;
        for (const group of [searchSize, toolSize]) {
            if (matches(group) || Array.from(group.children).some(matches)) {
                tab = 2;
                sizeTools = group === toolSize;
                return;
            }
        }
        const sections = [results, opening, geometry, panels, motion];
        for (let i = 0; i < sections.length; ++i) {
            const section = sections[i];
            if (matches(section) || target === tabs[i]?.label || Array.from(section.contentData).some(matches)) {
                tab = section === motion ? 0 : i;
                return;
            }
        }
        if (Array.from(suggestions.children).some(matches))
            tab = 1;
    }
    Component.onCompleted: reveal(SearchRegistry.currentSearch)
    Connections {
        target: SearchRegistry
        function onCurrentSearchChanged() {
            if (root.visible)
                root.reveal(SearchRegistry.currentSearch);
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 14
        opacity: subPageOverlay.slideProgress
        enabled: !subPageOverlay.isOpen

        RowLayout {
            Layout.fillWidth: true
            visible: root.showBackButton
            WidgetPageHeader {
                title: Translation.tr("Panel appearance")
                onBack: root.goBack()
            }
            Item { Layout.fillWidth: true }
            RippleButtonWithIcon {
                visible: root.tab === 0 || root.tab === 1
                enabled: Config.options.overview.animationStyle !== "none" && !Appearance.reducedMotion
                materialIcon: "replay"
                mainText: root.width < 540 ? "" : Translation.tr("Replay animation")
                Accessible.name: Translation.tr("Replay opening animation")
                implicitWidth: mainText ? contentImplicitWidth + 32 : 40
                implicitHeight: 40
                centerContent: true
                horizontalPadding: 16
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colRipple: Appearance.colors.colSecondaryContainerActive
                onClicked: stage.item?.replay()
            }
        }

        RowLayout {
            id: navigation
            Layout.fillWidth: true
            uniformCellSizes: true
            spacing: 4

            Repeater {
                model: root.tabs
                delegate: RippleButton {
                    id: sectionButton
                    required property int index
                    required property var modelData
                    readonly property bool compact: navigation.width < 600
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: compact ? 62 : 46
                    toggled: root.tab === index
                    Accessible.name: modelData.label
                    Accessible.role: Accessible.PageTab
                    Accessible.selected: toggled
                    buttonRadius: toggled ? height / 2 : Appearance.rounding.small
                    topLeftRadius: index === 0 ? height / 2 : buttonEffectiveRadius
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: index === 3 ? height / 2 : buttonEffectiveRadius
                    bottomRightRadius: topRightRadius
                    colBackground: visualFocus ? Appearance.colors.colLayer1Active : Appearance.colors.colLayer1Base
                    onClicked: root.tab = index

                    contentItem: Item {
                        GridLayout {
                            anchors.centerIn: parent
                            columns: sectionButton.compact ? 1 : 2
                            rowSpacing: 2
                            columnSpacing: 8
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                text: sectionButton.modelData.icon
                                iconSize: 20
                                fill: sectionButton.toggled ? 1 : 0
                                color: sectionButton.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: sectionButton.modelData.label
                                font.pixelSize: sectionButton.compact ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: sectionButton.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }
            }
        }

        // Only the controls scroll. The effect of a drag or a toggle stays in view.
        GridLayout {
            id: workspace
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            columns: root.wide ? 2 : 1
            columnSpacing: 16
            rowSpacing: 10

            Loader {
                id: stage
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: root.width * 0.57
                Layout.preferredHeight: root.wide ? Math.min(workspace.height, width * 0.76)
                    : Math.min(390, Math.max(140, workspace.height * 0.52))
                Layout.minimumHeight: 0
                Layout.alignment: Qt.AlignTop
                active: root.Window.window !== null
                source: "LauncherPreview.qml"
                onLoaded: item.scene = Qt.binding(() => ["results", "opening", root.sizeTools ? "toolSize" : "searchSize", "tools"][root.tab])
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: root.width * 0.43
                Layout.minimumHeight: 0
                // Keep labels readable over the user's wallpaper, even with
                // highly transparent Settings surfaces.
                Rectangle {
                    width: parent.width
                    height: Math.min(parent.height, controls.flickable.contentHeight)
                    color: Appearance.colors.colLayer1Base
                    radius: Appearance.rounding.verylarge
                }
                ContentPage {
                    id: controls
                    anchors.fill: parent
                    bottomContentPadding: 12

                    ContentSection {
                        id: results
                        visible: root.tab === 0
                        customBackgroundColor: "transparent"
                        icon: "interests"
                        title: Translation.tr("Result style")
                        ConfigSelectionArray {
                            property string text
                            text: Translation.tr("Expressive results")
                            Accessible.name: text
                            currentValue: Config.options.search.appearance.resultsStyle
                            options: [
                                { displayName: Translation.tr("Classic"), icon: "view_list", value: "classic" },
                                { displayName: Translation.tr("Expressive"), icon: "interests", value: "expressive" }
                            ]
                            onSelected: value => Config.options.search.appearance.resultsStyle = value
                        }
                    }

                    ContentSection {
                        id: motion
                        visible: root.tab === 0
                        customBackgroundColor: "transparent"
                        icon: "motion_mode"
                        title: Translation.tr("Search & Overview motion")
                        ConfigSelectionArray {
                            property string text
                            text: Translation.tr("Animation style")
                            Accessible.name: text
                            currentValue: Config.options.overview.animationStyle
                            options: [
                                { displayName: Translation.tr("Slide + Bounce"), icon: "animation", value: "bounce" },
                                { displayName: Translation.tr("Smooth Slide"), icon: "swipe", value: "smooth" },
                                { displayName: Translation.tr("Zoom In"), icon: "zoom_in", value: "zoom" },
                                { displayName: Translation.tr("None"), icon: "block", value: "none" }
                            ]
                            onSelected: value => Config.options.overview.animationStyle = value
                        }
                        StyledText {
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            visible: (Config.options.search.positionStyle === "center" || Config.options.search.suggestions.enable)
                                && ["bounce", "smooth"].includes(Config.options.overview.animationStyle)
                            text: Translation.tr("Centered search and suggestions use Zoom In even when a slide is selected.")
                            color: Appearance.colors.colOnLayer0
                            wrapMode: Text.Wrap
                        }
                    }

                    ContentSection {
                        id: opening
                        visible: root.tab === 1
                        customBackgroundColor: "transparent"
                        icon: "start"
                        title: Translation.tr("Before you type")

                        ConfigSwitch {
                            buttonIcon: "apps"
                            text: Translation.tr("Always list apps on empty query")
                            description: Translation.tr("Show all apps instead of suggestions. This turns off the workspace Overview.")
                            checked: Config.options.search.alwaysListApps
                            onCheckedChanged: {
                                Config.options.search.alwaysListApps = checked;
                                if (checked)
                                    Config.options.overview.enable = false;
                            }
                        }
                        NoticeBox {
                            Layout.fillWidth: true
                            visible: Config.options.search.alwaysListApps
                            materialIcon: "apps"
                            text: Translation.tr("Search now opens directly with applications. The workspace Overview has been disabled and remains locked until this option is turned off.")
                        }
                        ColumnLayout {
                            id: suggestions
                            Layout.fillWidth: true
                            visible: !Config.options.search.alwaysListApps
                            spacing: 4
                            ConfigSwitch {
                                buttonIcon: "auto_awesome"
                                text: Translation.tr("Empty-query suggestions")
                                description: Translation.tr("Show frequently used apps and actions before you type.")
                                checked: Config.options.search.suggestions.enable
                                onCheckedChanged: Config.options.search.suggestions.enable = checked
                            }
                            ConfigSubpageRow {
                                buttonIcon: "tune"
                                title: Translation.tr("Choose suggestion sections")
                                configPage: Qt.resolvedUrl("LauncherSuggestionsConfig.qml")
                            }
                        }
                    }

                    ContentSection {
                        id: geometry
                        visible: root.tab === 2
                        customBackgroundColor: "transparent"
                        icon: "center_focus_strong"
                        title: Translation.tr("Position & size")
                        ConfigSwitch {
                            buttonIcon: "center_focus_strong"
                            text: Translation.tr("Center Search on Screen")
                            description: Config.options.search.positionStyle === "center"
                                ? Translation.tr("Drag the preview up or down, or use the slider.")
                                : Translation.tr("Search follows the position of the workspace Overview.")
                            checked: Config.options.search.positionStyle === "center"
                            onCheckedChanged: Config.options.search.positionStyle = checked ? "center" : "default"
                        }
                        ConfigSlider {
                            visible: Config.options.search.positionStyle === "center"
                            buttonIcon: "vertical_align_center"
                            text: Translation.tr("Centered search vertical position")
                            badgeText: Math.round(value) + "%"
                            tooltipContent: badgeText
                            value: Config.options.search.centerVerticalRatio * 100
                            from: 10
                            to: 90
                            stepSize: 1
                            onValueChanged: Config.options.search.centerVerticalRatio = value / 100
                        }

                        ConfigSelectionArray {
                            Layout.topMargin: 10
                            Layout.bottomMargin: 6
                            currentValue: root.sizeTools
                            options: [
                                { displayName: Translation.tr("Search results"), icon: "search", value: false },
                                { displayName: Translation.tr("Tool panels"), icon: "widgets", value: true }
                            ]
                            onSelected: value => root.sizeTools = value
                        }
                        ColumnLayout {
                            id: searchSize
                            visible: !root.sizeTools
                            Layout.fillWidth: true
                            spacing: 4
                            readonly property string title: Translation.tr("Search results")

                            ConfigSlider {
                                buttonIcon: "width"
                                text: Translation.tr("Search base width")
                                badgeText: Math.round(value) + " px"
                                value: Config.options.search.baseWidth
                                from: 360
                                to: 1000
                                stepSize: 10
                                usePercentTooltip: false
                                onValueChanged: Config.options.search.baseWidth = value
                            }

                            ConfigSlider {
                                buttonIcon: "height"
                                text: Translation.tr("Search max height")
                                badgeText: Math.round(value) + " px"
                                value: Config.options.search.baseHeight
                                from: 300
                                to: 900
                                stepSize: 10
                                usePercentTooltip: false
                                onValueChanged: Config.options.search.baseHeight = value
                            }
                        }

                        ColumnLayout {
                            id: toolSize
                            visible: root.sizeTools
                            Layout.fillWidth: true
                            spacing: 4
                            readonly property string title: Translation.tr("Tool panels")

                            ConfigSlider {
                                buttonIcon: "width"
                                text: Translation.tr("Tool panel width")
                                badgeText: Math.round(value) + " px"
                                value: Config.options.search.appearance.panelWidth
                                from: 720
                                to: 1200
                                stepSize: 20
                                usePercentTooltip: false
                                onValueChanged: Config.options.search.appearance.panelWidth = value
                            }

                            ConfigSlider {
                                buttonIcon: "height"
                                text: Translation.tr("Tool panel content height")
                                badgeText: Math.round(value) + " px"
                                value: Config.options.search.appearance.panelBodyHeight
                                from: 320
                                to: 640
                                stepSize: 20
                                usePercentTooltip: false
                                onValueChanged: Config.options.search.appearance.panelBodyHeight = value
                            }
                        }
                    }

                    ContentSection {
                        id: panels
                        visible: root.tab === 3
                        customBackgroundColor: "transparent"
                        icon: "palette"
                        title: Translation.tr("Panel color & shortcuts")
                        ConfigSwitch {
                            buttonIcon: "format_paint"
                            text: Translation.tr("Tint tool panels")
                            description: Translation.tr("Add the theme color to the panel background.")
                            checked: Config.options.search.appearance.accentPanels
                            onCheckedChanged: Config.options.search.appearance.accentPanels = checked
                        }
                        ConfigSlider {
                            visible: Config.options.search.appearance.accentPanels
                            buttonIcon: "opacity"
                            text: Translation.tr("Accent strength")
                            badgeText: Math.round(value) + "%"
                            tooltipContent: badgeText
                            value: Config.options.search.appearance.accentStrength * 100
                            from: 0
                            to: 30
                            stepSize: 1
                            onValueChanged: Config.options.search.appearance.accentStrength = value / 100
                        }
                        ConfigSwitch {
                            buttonIcon: "space_bar"
                            text: Translation.tr("Show hint bar")
                            description: Translation.tr("List available actions at the bottom of tool panels.")
                            checked: Config.options.search.appearance.showKeyHintBar
                            onCheckedChanged: Config.options.search.appearance.showKeyHintBar = checked
                        }
                        ConfigSwitch {
                            buttonIcon: "keyboard"
                            text: Translation.tr("Show keyboard hints")
                            description: Translation.tr("Show the keys next to each action.")
                            checked: Config.options.search.appearance.showKeyHints
                            onCheckedChanged: Config.options.search.appearance.showKeyHints = checked
                            // Key hints also apply to actions outside the panel footer.
                            extraComponent: RowLayout {
                                spacing: 6
                                StyledText {
                                    text: Translation.tr("Actions")
                                    color: Appearance.colors.colOnLayer2
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                }
                                ConfiguredKeyHint {
                                    visible: Config.options.search.appearance.showKeyHints
                                    actionId: "actions"
                                    fallbackKeys: ["Ctrl", "K"]
                                    pixelSize: Appearance.font.pixelSize.smallest
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
