pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.utility
import qs.modules.settings.configs.widgets

// Settings and the canvas open this same page with the selected catalogue id.
ContentPage {
    id: root
    forceWidth: false
    signal goBack()

    property string desktopWidgetId: ""
    readonly property var metadata: WidgetsRegistry.getWidgetMetadata(desktopWidgetId)
    readonly property var options: Config.options.background.widgets[desktopWidgetId]
    readonly property var water: Config.options.background.widgets.water_reminder

    WidgetPageHeader {
        title: root.metadata?.name ?? ""
        onBack: root.goBack()
    }
    Item {
        Layout.fillWidth: true
        implicitHeight: preview.implicitHeight * preview.scale + 40
        Loader {
            id: preview
            objectName: "neuralPreview"
            anchors.centerIn: parent
            scale: Math.min(1, Math.max(0, parent.width - 44) / Math.max(1, implicitWidth), 340 / Math.max(1, implicitHeight))
            property var entry: root.metadata
            onEntryChanged: {
                if (entry)
                    setSource(entry.qmlPath, { isPreview: true, styleOverride: entry.styleOverride ?? "" });
                else
                    source = "";
            }
        }
    }
    WidgetPlacementNote { widgetId: root.desktopWidgetId }
    WidgetSizeSlider { options: root.options }
    ConfigSwitch {
        objectName: "showBackground"
        buttonIcon: "format_color_fill"
        text: Translation.tr("Show Background")
        Binding on checked { value: root.options?.showBackground ?? true }
        onCheckedChanged: if (root.options && root.options.showBackground !== checked)
            root.options.showBackground = checked
    }
    ConfigSwitch {
        visible: !!root.options && root.options.useSchemeBackground !== undefined
        enabled: root.options?.showBackground ?? true
        buttonIcon: "palette"
        text: Translation.tr("Use color scheme background")
        Binding on checked { value: root.options?.useSchemeBackground ?? false }
        onCheckedChanged: if (root.options?.useSchemeBackground !== undefined && root.options.useSchemeBackground !== checked)
            root.options.useSchemeBackground = checked
    }

    Loader {
        Layout.fillWidth: true
        active: root.desktopWidgetId.startsWith("neural_water_")
        sourceComponent: ColumnLayout {
            spacing: 4
            ContentSubsectionLabel { text: Translation.tr("Water Reminder Settings") }
            ConfigSpinBox {
                icon: "flag"
                text: Translation.tr("Glasses per day")
                from: 1
                to: 12
                stepSize: 1
                value: root.water.dailyGoal
                onValueChanged: if (value >= from && value !== root.water.dailyGoal) root.water.dailyGoal = value
            }
            ConfigSwitch {
                buttonIcon: "notifications"
                text: Translation.tr("Enable Water Reminders")
                checked: root.water.enable
                onCheckedChanged: if (root.water.enable !== checked) root.water.enable = checked
            }
            ConfigSpinBox {
                enabled: root.water.enable
                icon: "schedule"
                text: Translation.tr("Reminder interval (hours)")
                from: 1
                to: 12
                stepSize: 1
                value: root.water.intervalHours
                onValueChanged: if (value >= from && value !== root.water.intervalHours) root.water.intervalHours = value
            }
        }
    }
    Loader {
        Layout.fillWidth: true
        active: root.desktopWidgetId === "neural_search"
        sourceComponent: ColumnLayout {
            id: search
            spacing: 4
            property SearchActions actions: SearchActions {}
            Repeater {
                model: 3
                delegate: ColumnLayout {
                    id: shortcut
                    required property int index
                    readonly property string key: "shortcut" + (index + 1)
                    ContentSubsectionLabel { text: Translation.tr("Shortcut %1").arg(shortcut.index + 1) }
                    ConfigSelectionArray {
                        options: search.actions.catalog.filter(entry => entry.value !== "search")
                        currentValue: root.options?.[shortcut.key] ?? ""
                        onSelected: newValue => root.options[shortcut.key] = newValue
                    }
                }
            }
        }
    }
    DesktopWidgetVisualOptions { Layout.fillWidth: true }
}
