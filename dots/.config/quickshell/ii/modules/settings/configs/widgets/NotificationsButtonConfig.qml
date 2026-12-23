import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

ContentPage {
    id: root

    signal goBack()

    forceWidth: false

    RowLayout {
        spacing: 12

        RippleButton {
            implicitWidth: implicitHeight
            implicitHeight: 40
            buttonRadius: Appearance.rounding.full
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            onClicked: root.goBack()

            MaterialSymbol {
                anchors.centerIn: parent
                text: "arrow_back"
                iconSize: Appearance.font.pixelSize.large
                color: Appearance.colors.colOnSecondaryContainer
            }
        }

        StyledText {
            text: Translation.tr("Notifications widget")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }

    ContentSection {
        icon: "palette"
        title: Translation.tr("Design")

        ContentSubsection {
            title: Translation.tr("Visual style")

            ConfigSelectionArray {
                currentValue: Config.options.bar.styles.notification
                onSelected: newValue => Config.options.bar.styles.notification = String(newValue)
                options: [
                    { displayName: Translation.tr("Default"), icon: "style", value: "default" },
                    { displayName: Translation.tr("Expressive"), icon: "fluid_med", value: "expressive" }
                ]
            }
        }

        ExpressiveColorModeSubsection {
            visible: Config.options.bar.styles.notification === "expressive"
            currentValue: Config.options.bar.notificationButton.colorMode
            onSelected: newValue => Config.options.bar.notificationButton.colorMode = String(newValue)
        }
    }

    ContentSection {
        icon: "notifications_unread"
        title: Translation.tr("Recent notifications")

        ConfigSwitch {
            buttonIcon: "apps"
            text: Translation.tr("Show app icons instead of the bell")
            checked: Config.options.bar.notificationButton.recentIcons
            onCheckedChanged: Config.options.bar.notificationButton.recentIcons = checked
            StyledToolTip {
                text: Translation.tr("Like Android's status bar: one flat icon for each app that notified last. The bell comes back when there is nothing to show. The best icons come from ii-icon-pack, when it is installed")
            }
        }

        ConfigSlider {
            visible: Config.options.bar.notificationButton.recentIcons
            buttonIcon: "format_list_numbered"
            text: Translation.tr("Icons shown")
            value: Config.options.bar.notificationButton.recentCount
            usePercentTooltip: false
            tooltipContent: String(Math.round(value))
            from: 1
            to: 6
            stepSize: 1
            onValueChanged: Config.options.bar.notificationButton.recentCount = Math.round(value)
            StyledToolTip {
                text: Translation.tr("A dot after the icons means more apps are waiting")
            }
        }
    }
}
