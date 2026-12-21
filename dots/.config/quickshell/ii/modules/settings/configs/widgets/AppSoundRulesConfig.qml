import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root
    forceWidth: false

    property bool showBackButton: false
    signal goBack()

    readonly property var conf: Config.options.sounds
    readonly property string query: searchField.text.trim()

    function ruleFor(name) {
        const lower = name.toLowerCase();
        if (conf.neverPlayApps.some(app => app.toLowerCase() === lower))
            return "mute";
        if (conf.alwaysPlayApps.some(app => app.toLowerCase() === lower))
            return "play";
        return "default";
    }

    function setRule(name, rule) {
        const lower = name.toLowerCase();
        conf.alwaysPlayApps = conf.alwaysPlayApps.filter(app => app.toLowerCase() !== lower);
        conf.neverPlayApps = conf.neverPlayApps.filter(app => app.toLowerCase() !== lower);
        if (rule === "play")
            conf.alwaysPlayApps = [...conf.alwaysPlayApps, name];
        else if (rule === "mute")
            conf.neverPlayApps = [...conf.neverPlayApps, name];
    }

    // Apps with explicit rules, then (while searching) installed apps and the raw query
    // as a free-text fallback, since notification app names can differ from any desktop entry
    readonly property var displayedApps: {
        const lowerQuery = query.toLowerCase();
        const taken = new Set();
        const result = [];
        const add = (name, icon) => {
            if (!name || taken.has(name.toLowerCase()))
                return;
            taken.add(name.toLowerCase());
            result.push({
                name: name,
                icon: icon
            });
        };
        const matches = name => lowerQuery === "" || name.toLowerCase().includes(lowerQuery);

        [...conf.alwaysPlayApps, ...conf.neverPlayApps].filter(matches).forEach(name => add(name, ""));
        if (lowerQuery !== "") {
            AppSearch.fuzzyQuery(query).slice(0, 8).forEach(entry => add(entry.name, entry.icon));
            add(query, "");
        }
        return result;
    }

    RowLayout {
        visible: root.showBackButton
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
            text: Translation.tr("App notifications")
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            color: Appearance.colors.colOnLayer0
        }
    }

    ContentSection {
        icon: "apps"
        title: Translation.tr("Per-app notification sounds")
        tooltip: Translation.tr("Choose which apps may play notification sounds. Apps can also be muted straight from an expanded notification popup.")

        ConfigSelectionArray {
            currentValue: root.conf.notificationDefaultPolicy
            onSelected: newValue => {
                root.conf.notificationDefaultPolicy = newValue;
            }
            options: [
                {
                    displayName: Translation.tr("Play by default"),
                    icon: "volume_up",
                    value: "play"
                },
                {
                    displayName: Translation.tr("Mute by default"),
                    icon: "volume_off",
                    value: "mute"
                }
            ]
        }

        MaterialTextField {
            id: searchField
            Layout.fillWidth: true
            placeholderText: Translation.tr("Search apps or type a name")
        }

        StyledText {
            visible: root.displayedApps.length === 0
            Layout.fillWidth: true
            text: Translation.tr("No rules yet. Search to pick an installed app, or type any name a notification reports.")
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }

        Repeater {
            model: root.displayedApps
            delegate: RowLayout {
                id: appRow
                required property var modelData
                readonly property string rule: root.ruleFor(modelData.name)

                Layout.fillWidth: true
                spacing: 10

                IconImage {
                    implicitSize: 28
                    source: Quickshell.iconPath(appRow.modelData.icon !== "" ? appRow.modelData.icon : AppSearch.guessIcon(appRow.modelData.name), "image-missing")
                }

                StyledText {
                    Layout.fillWidth: true
                    text: appRow.modelData.name
                    elide: Text.ElideRight
                    color: Appearance.colors.colOnLayer1
                }

                SelectionGroupButton {
                    leftmost: true
                    buttonIcon: "remove"
                    toggled: appRow.rule === "default"
                    onClicked: root.setRule(appRow.modelData.name, "default")
                    StyledToolTip {
                        text: Translation.tr("Follow default")
                    }
                }
                SelectionGroupButton {
                    buttonIcon: "volume_up"
                    toggled: appRow.rule === "play"
                    onClicked: root.setRule(appRow.modelData.name, "play")
                    StyledToolTip {
                        text: Translation.tr("Always play")
                    }
                }
                SelectionGroupButton {
                    rightmost: true
                    buttonIcon: "volume_off"
                    toggled: appRow.rule === "mute"
                    onClicked: root.setRule(appRow.modelData.name, "mute")
                    StyledToolTip {
                        text: Translation.tr("Never play")
                    }
                }
            }
        }
    }
}
