import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.widgets

ContentPage {
    id: page
    forceWidth: false

    readonly property var importanceConf: Config.options.notifications.importance
    readonly property string importanceQuery: importanceSearchField.text.trim()

    function normalizeRuleKey(name) {
        return String(name ?? "").trim().toLowerCase();
    }

    function ruleKeysFor(item) {
        if (typeof item === "string")
            return [item];
        const raw = Array.from(item?.keys ?? []);
        if (raw.length > 0)
            return raw;
        const out = [];
        if (item?.name)
            out.push(item.name);
        if (item?.desktopId && page.normalizeRuleKey(item.desktopId) !== page.normalizeRuleKey(item.name))
            out.push(item.desktopId);
        return out;
    }

    function importanceRuleFor(item) {
        const keys = page.ruleKeysFor(item).map(page.normalizeRuleKey).filter(k => k !== "");
        const conf = page.importanceConf;
        if (keys.length === 0 || !conf)
            return "auto";
        const has = list => (list ?? []).some(app => keys.indexOf(page.normalizeRuleKey(app)) !== -1);
        if (has(conf.priorityApps))
            return "priority";
        if (has(conf.generalApps))
            return "general";
        if (has(conf.silentApps))
            return "silent";
        return "auto";
    }

    function setImportanceRule(item, rule) {
        const rawKeys = page.ruleKeysFor(item).map(k => String(k ?? "").trim()).filter(k => k !== "");
        const normSet = new Set(rawKeys.map(page.normalizeRuleKey));
        const conf = page.importanceConf;
        if (normSet.size === 0 || !conf)
            return;
        const keep = arr => Array.from(arr ?? []).filter(app => !normSet.has(page.normalizeRuleKey(app)));
        const nextPriority = keep(conf.priorityApps);
        const nextGeneral = keep(conf.generalApps);
        const nextSilent = keep(conf.silentApps);
        if (rule === "priority")
            rawKeys.forEach(k => nextPriority.push(k));
        else if (rule === "general")
            rawKeys.forEach(k => nextGeneral.push(k));
        else if (rule === "silent")
            rawKeys.forEach(k => nextSilent.push(k));
        conf.priorityApps = nextPriority;
        conf.generalApps = nextGeneral;
        conf.silentApps = nextSilent;
    }

    function dndBypassFor(item) {
        const keys = page.ruleKeysFor(item).map(page.normalizeRuleKey).filter(k => k !== "");
        const conf = page.importanceConf;
        if (keys.length === 0 || !conf)
            return false;
        return (conf.dndBypassApps ?? []).some(app => keys.indexOf(page.normalizeRuleKey(app)) !== -1);
    }

    function toggleDndBypass(item) {
        const rawKeys = page.ruleKeysFor(item).map(k => String(k ?? "").trim()).filter(k => k !== "");
        const normSet = new Set(rawKeys.map(page.normalizeRuleKey));
        const conf = page.importanceConf;
        if (normSet.size === 0 || !conf)
            return;
        const has = page.dndBypassFor(item);
        const next = Array.from(conf.dndBypassApps ?? []).filter(app => !normSet.has(page.normalizeRuleKey(app)));
        if (!has)
            rawKeys.forEach(k => next.push(k));
        conf.dndBypassApps = next;
    }

    function resolveDesktopEntry(nameOrId) {
        const needle = page.normalizeRuleKey(nameOrId);
        if (!needle)
            return null;
        const list = AppSearch.list ?? [];
        for (let i = 0; i < list.length; i++) {
            const e = list[i];
            if (!e)
                continue;
            const idNorm = page.normalizeRuleKey(e.id);
            const nameNorm = page.normalizeRuleKey(e.name);
            if (idNorm === needle || (idNorm && idNorm.replace(/\.desktop$/, "") === needle) || nameNorm === needle)
                return e;
        }
        return null;
    }

    readonly property var displayedImportanceApps: {
        const lowerQuery = page.importanceQuery.toLowerCase();
        const byCanonical = new Map();
        const result = [];
        const addEntry = (name, icon, desktopId) => {
            const cleanName = String(name ?? "").trim();
            const cleanId = String(desktopId ?? "").trim();
            if (!cleanName && !cleanId)
                return;
            const label = cleanName || cleanId;
            const keyList = [];
            const pushKey = k => {
                const c = String(k ?? "").trim();
                if (c && !keyList.some(x => page.normalizeRuleKey(x) === page.normalizeRuleKey(c)))
                    keyList.push(c);
            };
            pushKey(cleanName);
            pushKey(cleanId);
            const canonical = page.normalizeRuleKey(cleanId || cleanName);
            if (byCanonical.has(canonical)) {
                const existing = byCanonical.get(canonical);
                keyList.forEach(k => {
                    if (!existing.keys.some(x => page.normalizeRuleKey(x) === page.normalizeRuleKey(k)))
                        existing.keys.push(k);
                });
                if (!existing.icon && icon)
                    existing.icon = icon;
                return;
            }
            const row = { name: label, icon: icon || "", desktopId: cleanId, keys: keyList };
            byCanonical.set(canonical, row);
            if (cleanName)
                byCanonical.set(page.normalizeRuleKey(cleanName), row);
            result.push(row);
        };
        const matches = (name, desktopId) => lowerQuery === ""
            || String(name ?? "").toLowerCase().includes(lowerQuery)
            || String(desktopId ?? "").toLowerCase().includes(lowerQuery);

        const existing = [
            ...(page.importanceConf?.priorityApps ?? []),
            ...(page.importanceConf?.generalApps ?? []),
            ...(page.importanceConf?.silentApps ?? []),
            ...(page.importanceConf?.dndBypassApps ?? [])
        ];
        existing.forEach(saved => {
            const entry = page.resolveDesktopEntry(saved);
            if (entry) {
                if (matches(entry.name, entry.id))
                    addEntry(entry.name, entry.icon, entry.id);
            } else if (matches(saved, "")) {
                addEntry(saved, "", "");
            }
        });
        if (lowerQuery !== "") {
            AppSearch.fuzzyQuery(page.importanceQuery).slice(0, 8).forEach(entry => addEntry(entry.name, entry.icon, entry.id));
            if (!byCanonical.has(lowerQuery))
                addEntry(page.importanceQuery, "", "");
        }
        return result;
    }

    ContentSection {
        title: Translation.tr("Importance & Sections")
        icon: "low_priority"
        tooltip: Translation.tr("Groups notifications into Live, Priority, General, and Silent. Silent notifications stay collapsed with no popup or sound. Alarms, incoming calls, and apps marked below can break through Do Not Disturb.")

        ConfigSwitch {
            buttonIcon: "view_agenda"
            text: Translation.tr("Group notifications by importance")
            checked: Config.options.notifications.importance.enable
            onCheckedChanged: {
                Config.options.notifications.importance.enable = checked;
            }
        }

        ColumnLayout {
            visible: Config.options.notifications.importance.enable
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Alarms and incoming calls always break through Do Not Disturb. Add per-app or website rules below to override the section or allow DND bypass.")
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            MaterialTextField {
                id: importanceSearchField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Search apps or type an app / website (e.g. web.whatsapp.com)")
            }

            StyledText {
                visible: page.displayedImportanceApps.length === 0
                Layout.fillWidth: true
                text: Translation.tr("No custom rules yet. Search an installed app, type any notification app or site name, or pick Priority / General / Silent directly from an expanded notification card.")
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            Repeater {
                model: page.displayedImportanceApps
                delegate: RowLayout {
                    id: ruleRow
                    required property var modelData
                    readonly property string rule: page.importanceRuleFor(modelData)
                    readonly property bool bypass: page.dndBypassFor(modelData)

                    Layout.fillWidth: true
                    spacing: 8

                    IconImage {
                        implicitSize: 28
                        source: Quickshell.iconPath(ruleRow.modelData.icon !== "" ? ruleRow.modelData.icon : AppSearch.guessIcon(ruleRow.modelData.name), "image-missing")
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: ruleRow.modelData.name
                            elide: Text.ElideRight
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: (ruleRow.modelData.desktopId ?? "") !== "" && page.normalizeRuleKey(ruleRow.modelData.desktopId) !== page.normalizeRuleKey(ruleRow.modelData.name)
                            text: ruleRow.modelData.desktopId ?? ""
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                    }

                    Row {
                        spacing: 2

                        SelectionGroupButton {
                            leftmost: true
                            buttonIcon: "auto_awesome"
                            toggled: ruleRow.rule === "auto"
                            onClicked: page.setImportanceRule(ruleRow.modelData, "auto")
                            StyledToolTip {
                                text: Translation.tr("Automatic")
                            }
                        }
                        SelectionGroupButton {
                            buttonIcon: "priority_high"
                            toggled: ruleRow.rule === "priority"
                            onClicked: page.setImportanceRule(ruleRow.modelData, "priority")
                            StyledToolTip {
                                text: Translation.tr("Priority")
                            }
                        }
                        SelectionGroupButton {
                            buttonIcon: "notifications"
                            toggled: ruleRow.rule === "general"
                            onClicked: page.setImportanceRule(ruleRow.modelData, "general")
                            StyledToolTip {
                                text: Translation.tr("General")
                            }
                        }
                        SelectionGroupButton {
                            rightmost: true
                            buttonIcon: "notifications_paused"
                            toggled: ruleRow.rule === "silent"
                            onClicked: page.setImportanceRule(ruleRow.modelData, "silent")
                            StyledToolTip {
                                text: Translation.tr("Silent")
                            }
                        }
                    }

                    SelectionGroupButton {
                        leftmost: true
                        rightmost: true
                        buttonIcon: ruleRow.bypass ? "notifications_active" : "do_not_disturb_off"
                        toggled: ruleRow.bypass
                        onClicked: page.toggleDndBypass(ruleRow.modelData)
                        StyledToolTip {
                            text: ruleRow.bypass
                                ? Translation.tr("Breaks through Do Not Disturb")
                                : Translation.tr("Allow breaking through Do Not Disturb")
                        }
                    }
                }
            }

            ConfigSwitch {
                buttonIcon: "bug_report"
                text: Translation.tr("Log classification metadata locally (app, category, urgency; never message text)")
                checked: Config.options.notifications.importance.logClassification
                onCheckedChanged: {
                    Config.options.notifications.importance.logClassification = checked;
                }
            }
        }
    }

    ContentSection {
        title: Translation.tr("Popups & Behavior")
        icon: "notifications"

        ConfigSpinBox {
            icon: "timer"
            text: Translation.tr("Timeout duration (ms)")
            value: Config.options.notifications.timeout
            from: 1000
            to: 10000
            stepSize: 500
            onValueChanged: {
                Config.options.notifications.timeout = value;
            }
        }

        ConfigSpinBox {
            icon: "zoom_in"
            text: Translation.tr("Notification size (%)")
            value: Config.options.notifications.zoomPercent
            from: 50
            to: 200
            stepSize: 10
            onValueChanged: {
                Config.options.notifications.zoomPercent = value;
            }
        }

        ConfigSwitch {
            buttonIcon: "fullscreen"
            text: Translation.tr("Do not disturb when focused app is fullscreen")
            checked: Config.options.notifications.autoDndFullscreen
            onCheckedChanged: {
                Config.options.notifications.autoDndFullscreen = checked;
            }
        }

        ConfigSwitch {
            buttonIcon: "desktop_windows"
            text: Translation.tr("Force specific monitor")
            checked: Config.options.notifications.monitor.enable
            onCheckedChanged: {
                Config.options.notifications.monitor.enable = checked;
            }
        }

        ContentSubsection {
            visible: Config.options.notifications.monitor.enable
            title: Translation.tr("Target monitor")
            icon: "tv"
            Layout.fillWidth: true

            MonitorPicker {
                currentValue: Config.options.notifications.monitor.name
                onSelected: (newValue) => {
                    Config.options.notifications.monitor.name = newValue;
                }
            }
        }
    }

    ContentSection {
        title: Translation.tr("Position")
        icon: "place"

        NotificationPositionPicker {
            Layout.fillWidth: true
        }
    }

    ContentSection {
        title: Translation.tr("Status Bar Indicator")
        icon: "notifications_active"

        ConfigSwitch {
            buttonIcon: "counter_2"
            text: Translation.tr("Show unread count")
            checked: Config.options.bar.indicators.notifications.showUnreadCount
            onCheckedChanged: {
                Config.options.bar.indicators.notifications.showUnreadCount = checked;
            }
        }
    }

    ContentSection {
        icon: "link"
        title: Translation.tr("Related settings")

        Flow {
            Layout.fillWidth: true
            spacing: 8

            RelatedChip {
                pageId: "lockScreen"
                label: Translation.tr("Lock screen")
            }

            RelatedChip {
                pageId: "dock"
                label: Translation.tr("Dock badges")
            }

            RelatedChip {
                pageId: "dynamicIsland"
                label: Translation.tr("Island notch")
            }

            RelatedChip {
                pageId: "soundAlerts"
                label: Translation.tr("Alert sounds")
            }
        }
    }
}
