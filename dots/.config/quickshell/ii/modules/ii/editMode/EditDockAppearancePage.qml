import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The dock's own quick settings, as a page of Edit Mode's panel.
 *
 * The dock was the one panel the mode let you rearrange without letting you
 * say anything about how it is drawn: pinning was the whole vocabulary. These
 * are the keys from Settings' "Placement & Size" and "Dock appearance" that
 * change its shape - where it sits, how tall it is, which silhouette, how the
 * icons are treated - and nothing deeper.
 *
 * Preferences, not layout edits: no history entries, same as the bar's page.
 */
StyledFlickable {
    id: root

    contentHeight: column.implicitHeight
    clip: true

    readonly property string dockStyle: {
        const stored = Config.options.dock.dockStyle;
        if (stored === "islands" || stored === "dynamic_island" || stored === "hug" || stored === "floating" || stored === "transparent" || stored === "full_width" || stored === "full_width_concave")
            return stored;
        return (Config.options.dock.islandsStyle ?? false) ? "islands" : "floating";
    }

    ColumnLayout {
        id: column
        width: root.width
        spacing: 4

        // No standalone heading above a group that already names itself.
        EditOptionChips {
            label: Translation.tr("Position")
            currentValue: Config.options.dock.position
            options: [
                { "displayName": Translation.tr("Auto"), "icon": "auto_awesome", "value": "auto" },
                { "displayName": Translation.tr("Bottom"), "icon": "border_bottom", "value": "bottom" },
                { "displayName": Translation.tr("Top"), "icon": "border_top", "value": "top" },
                { "displayName": Translation.tr("Left"), "icon": "border_left", "value": "left" },
                { "displayName": Translation.tr("Right"), "icon": "border_right", "value": "right" }
            ]
            onSelected: value => Config.options.dock.position = value
        }

        EditPanelRow {
            Layout.fillWidth: true
            Layout.topMargin: 6
            first: true
            last: true
            symbol: "height"
            title: Translation.tr("Dock height")
            trailingKind: "stepper"
            valueText: Config.options.dock.height + " px"
            stepDownEnabled: Config.options.dock.height > 20
            stepUpEnabled: Config.options.dock.height < 200
            onStepDown: Config.options.dock.height = Math.max(20, Config.options.dock.height - 2)
            onStepUp: Config.options.dock.height = Math.min(200, Config.options.dock.height + 2)
        }

        EditOptionChips {
            Layout.topMargin: 10
            label: Translation.tr("Dock style")
            currentValue: root.dockStyle
            options: [
                { "displayName": Translation.tr("Floating"), "icon": "dock", "value": "floating" },
                { "displayName": Translation.tr("Islands"), "icon": "grid_view", "value": "islands" },
                { "displayName": Translation.tr("Hug"), "icon": "line_curve", "value": "hug" },
                { "displayName": Translation.tr("Island"), "icon": "dock_to_bottom", "value": "dynamic_island" },
                { "displayName": Translation.tr("Full width"), "icon": "width_full", "value": "full_width" },
                { "displayName": Translation.tr("Full width · rounded"), "icon": "rounded_corner", "value": "full_width_concave" },
                { "displayName": Translation.tr("Transparent"), "icon": "opacity", "value": "transparent" }
            ]
            onSelected: value => {
                Config.options.dock.dockStyle = value;
                Config.options.dock.islandsStyle = (value === "islands");
            }
        }

        EditPanelRow {
            Layout.fillWidth: true
            Layout.topMargin: 6
            visible: root.dockStyle === "islands"
            first: true
            last: false
            symbol: "space_bar"
            title: Translation.tr("Island spacing")
            trailingKind: "stepper"
            valueText: String(Config.options.dock.islandSpacing ?? 8)
            stepDownEnabled: (Config.options.dock.islandSpacing ?? 8) > 4
            stepUpEnabled: (Config.options.dock.islandSpacing ?? 8) < 32
            onStepDown: Config.options.dock.islandSpacing = Math.max(4, (Config.options.dock.islandSpacing ?? 8) - 1)
            onStepUp: Config.options.dock.islandSpacing = Math.min(32, (Config.options.dock.islandSpacing ?? 8) + 1)
        }

        EditPanelRow {
            Layout.fillWidth: true
            Layout.topMargin: root.dockStyle === "islands" ? 0 : 6
            first: root.dockStyle !== "islands"
            last: false
            symbol: "rounded_corner"
            title: Translation.tr("Dock corner radius")
            trailingKind: "stepper"
            valueText: Config.options.dock.dockRadius < 0 ? Translation.tr("Auto") : String(Config.options.dock.dockRadius)
            stepDownEnabled: Config.options.dock.dockRadius > 0
            stepUpEnabled: Config.options.dock.dockRadius < 40
            onStepDown: {
                const next = (Config.options.dock.dockRadius < 0 ? 0 : Config.options.dock.dockRadius) - 2;
                Config.options.dock.dockRadius = next <= 0 ? -1 : next;
            }
            onStepUp: {
                const next = (Config.options.dock.dockRadius < 0 ? 0 : Config.options.dock.dockRadius) + 2;
                Config.options.dock.dockRadius = Math.min(40, next);
            }
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "crop_square"
            title: Translation.tr("Widget corner radius")
            trailingKind: "stepper"
            valueText: Config.options.dock.widgetRadius < 0 ? Translation.tr("Auto") : String(Config.options.dock.widgetRadius)
            stepDownEnabled: Config.options.dock.widgetRadius > 0
            stepUpEnabled: Config.options.dock.widgetRadius < Appearance.sizes.dockMaxWidgetRadius
            onStepDown: {
                const next = (Config.options.dock.widgetRadius < 0 ? 0 : Config.options.dock.widgetRadius) - 2;
                Config.options.dock.widgetRadius = next <= 0 ? -1 : next;
            }
            onStepUp: {
                const next = (Config.options.dock.widgetRadius < 0 ? 0 : Config.options.dock.widgetRadius) + 2;
                Config.options.dock.widgetRadius = Math.min(Appearance.sizes.dockMaxWidgetRadius, next);
            }
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "layers"
            title: Translation.tr("Square widget backgrounds")
            trailingKind: "switch"
            switchChecked: Config.options.dock.squareWidgetBackgrounds
            onActivated: Config.options.dock.squareWidgetBackgrounds = !Config.options.dock.squareWidgetBackgrounds
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "water_drop"
            title: Translation.tr("Glass widgets")
            trailingKind: "switch"
            switchChecked: Config.options.dock.glass.widgets
            onActivated: Config.options.dock.glass.widgets = !Config.options.dock.glass.widgets
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "apps"
            title: Translation.tr("Glass app icons")
            trailingKind: "switch"
            switchChecked: Config.options.dock.glass.icons
            onActivated: Config.options.dock.glass.icons = !Config.options.dock.glass.icons
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "blur_on"
            title: Translation.tr("Blur gradient under dock")
            subtitle: Translation.tr("Progressive blur fade behind the dock")
            trailingKind: "switch"
            switchChecked: Config.options.dock.gradientBlur ?? false
            onActivated: Config.options.dock.gradientBlur = !(Config.options.dock.gradientBlur ?? false)
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: true
            symbol: "gradient"
            title: Translation.tr("Soft shadow under dock")
            subtitle: Translation.tr("Subtle ambient shadow behind the dock")
            trailingKind: "switch"
            switchChecked: Config.options.dock.edgeShadow ?? false
            onActivated: Config.options.dock.edgeShadow = !(Config.options.dock.edgeShadow ?? false)
        }

        EditPanelSectionLabel {
            text: Translation.tr("Icons")
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: true
            last: false
            symbol: "invert_colors"
            title: Translation.tr("Tint dock icons")
            trailingKind: "switch"
            switchChecked: Config.options.dock.monochromeIcons
            onActivated: Config.options.dock.monochromeIcons = !Config.options.dock.monochromeIcons
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            rowEnabled: !Config.options.dock.monochromeIcons
            symbol: "filter_b_and_w"
            title: Translation.tr("Dim inactive icons")
            subtitle: Translation.tr("Pinned apps that are not running")
            trailingKind: "switch"
            switchChecked: Config.options.dock.dimInactiveIcons
            onActivated: Config.options.dock.dimInactiveIcons = !Config.options.dock.dimInactiveIcons
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "shapes"
            title: Translation.tr("Adaptive icon shape")
            trailingKind: "switch"
            switchChecked: Config.options.dock.enableShapeMask
            onActivated: Config.options.dock.enableShapeMask = !Config.options.dock.enableShapeMask
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "zoom_out_map"
            title: Translation.tr("macOS magnification")
            trailingKind: "switch"
            switchChecked: Config.options.dock.enableMagnification ?? false
            onActivated: Config.options.dock.enableMagnification = !(Config.options.dock.enableMagnification ?? false)
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: true
            symbol: "space_bar"
            title: Translation.tr("Icon spacing")
            trailingKind: "stepper"
            // Below zero the slots overlap by the air each one carries.
            readonly property int spacing: Math.round(Appearance.sizes.dockIconSpacing)
            valueText: String(spacing)
            stepDownEnabled: spacing > Appearance.sizes.dockMinIconSpacing
            stepUpEnabled: spacing < 24
            onStepDown: Config.options.dock.iconSpacing = Math.max(Appearance.sizes.dockMinIconSpacing, spacing - 1)
            onStepUp: Config.options.dock.iconSpacing = Math.min(24, spacing + 1)
        }

        EditPanelSectionLabel {
            text: Translation.tr("Running indicator")
        }

        EditOptionChips {
            currentValue: Config.options.dock.runningIndicatorStyle
            options: [
                { "displayName": Translation.tr("Dot"), "icon": "circle", "value": "dot" },
                { "displayName": Translation.tr("Pill"), "icon": "more_horiz", "value": "pill" }
            ]
            onSelected: value => Config.options.dock.runningIndicatorStyle = value
        }

        EditPanelRow {
            Layout.fillWidth: true
            Layout.topMargin: 6
            first: true
            last: false
            symbol: "height"
            title: Translation.tr("Thickness")
            trailingKind: "stepper"
            valueText: Config.options.dock.runningIndicatorThickness + " px"
            stepDownEnabled: Config.options.dock.runningIndicatorThickness > 2
            stepUpEnabled: Config.options.dock.runningIndicatorThickness < 12
            onStepDown: Config.options.dock.runningIndicatorThickness = Math.max(2, Config.options.dock.runningIndicatorThickness - 1)
            onStepUp: {
                const next = Math.min(12, Config.options.dock.runningIndicatorThickness + 1);
                Config.options.dock.runningIndicatorThickness = next;
                // Same floor the Settings slider keeps: length >= thickness.
                if (Config.options.dock.runningIndicatorLength < next)
                    Config.options.dock.runningIndicatorLength = next;
            }
        }

        EditPanelRow {
            Layout.fillWidth: true
            visible: Config.options.dock.runningIndicatorStyle === "pill"
            first: false
            last: false
            symbol: "straighten"
            title: Translation.tr("Length")
            trailingKind: "stepper"
            valueText: Config.options.dock.runningIndicatorLength + " px"
            stepDownEnabled: Config.options.dock.runningIndicatorLength > Config.options.dock.runningIndicatorThickness
            stepUpEnabled: Config.options.dock.runningIndicatorLength < 32
            onStepDown: Config.options.dock.runningIndicatorLength = Math.max(Config.options.dock.runningIndicatorThickness, Config.options.dock.runningIndicatorLength - 1)
            onStepUp: Config.options.dock.runningIndicatorLength = Math.min(32, Config.options.dock.runningIndicatorLength + 1)
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "filter_list"
            title: Translation.tr("Slots")
            subtitle: Translation.tr("Marks shown before they collapse to circles")
            trailingKind: "stepper"
            valueText: String(Config.options.dock.runningIndicatorMaxVisible)
            stepDownEnabled: Config.options.dock.runningIndicatorMaxVisible > 1
            stepUpEnabled: Config.options.dock.runningIndicatorMaxVisible < 5
            onStepDown: Config.options.dock.runningIndicatorMaxVisible = Math.max(1, Config.options.dock.runningIndicatorMaxVisible - 1)
            onStepUp: Config.options.dock.runningIndicatorMaxVisible = Math.min(5, Config.options.dock.runningIndicatorMaxVisible + 1)
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "aspect_ratio"
            title: Translation.tr("Scale with dock height")
            trailingKind: "switch"
            switchChecked: Config.options.dock.runningIndicatorScaleWithDock
            onActivated: Config.options.dock.runningIndicatorScaleWithDock = !Config.options.dock.runningIndicatorScaleWithDock
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: true
            symbol: "contrast"
            title: Translation.tr("Neutral focus color")
            subtitle: Translation.tr("Text color instead of the accent")
            trailingKind: "switch"
            switchChecked: Config.options.dock.runningIndicatorNeutralColor
            onActivated: Config.options.dock.runningIndicatorNeutralColor = !Config.options.dock.runningIndicatorNeutralColor
        }

        EditPanelSectionLabel {
            text: Translation.tr("Behaviour")
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: true
            last: false
            symbol: "push_pin"
            title: Translation.tr("Pinned on startup")
            subtitle: Translation.tr("Keep the dock out instead of hiding it")
            trailingKind: "switch"
            switchChecked: Config.options.dock.pinnedOnStartup
            onActivated: Config.options.dock.pinnedOnStartup = !Config.options.dock.pinnedOnStartup
        }

        EditPanelRow {
            Layout.fillWidth: true
            visible: !Config.options.dock.pinnedOnStartup
            first: false
            last: false
            symbol: "visibility_off"
            title: Translation.tr("Hide on empty workspace")
            subtitle: Translation.tr("Keep the dock hidden on the desktop too")
            trailingKind: "switch"
            switchChecked: Config.options.dock.hideOnEmptyWorkspace
            onActivated: Config.options.dock.hideOnEmptyWorkspace = !Config.options.dock.hideOnEmptyWorkspace
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "highlight_mouse_cursor"
            title: Translation.tr("Hover to reveal")
            trailingKind: "switch"
            switchChecked: Config.options.dock.hoverToReveal
            onActivated: Config.options.dock.hoverToReveal = !Config.options.dock.hoverToReveal
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "group_work"
            title: Translation.tr("Smart auto-grouping")
            subtitle: Translation.tr("Arrange by category, keeping what you moved by hand")
            trailingKind: "switch"
            switchChecked: Config.options.dock.smartGrouping
            onActivated: Config.options.dock.smartGrouping = !Config.options.dock.smartGrouping
        }

        EditPanelRow {
            Layout.fillWidth: true
            first: false
            last: true
            symbol: Config.options.dock.lockReorder ? "lock" : "lock_open"
            title: Translation.tr("Lock arrangement")
            subtitle: Translation.tr("Nothing can be dragged to a new place")
            trailingKind: "switch"
            switchChecked: Config.options.dock.lockReorder
            onActivated: Config.options.dock.lockReorder = !Config.options.dock.lockReorder
        }

        // Live previews, the workspace strip, the presets manager: pages of
        // forms rather than a handful of switches, the way the bar's own page
        // points at its Settings page instead of mirroring it.
        EditPanelRow {
            Layout.fillWidth: true
            Layout.topMargin: 10
            symbol: "settings"
            title: Translation.tr("All dock settings")
            subtitle: Translation.tr("Leaves Edit Mode")
            trailingKind: "chevron"
            onActivated: GlobalStates.openSettingsFromEditMode("dock")
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: 8
        }
    }
}
