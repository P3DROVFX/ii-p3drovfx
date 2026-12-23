pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Settings -> Hyprland -> App rules.
 *
 * One card per application that behaves differently: what it is and what its rule does. The card
 * opens the rule's controls on a page of its own. Everything a class cannot select - titles,
 * layers, workspaces - is a plain list under the cards, in advanced mode.
 */
HyprSubPage {
    id: page

    title: Translation.tr("App rules")
    subtitle: Translation.tr("Apps that open or look different")

    readonly property bool advanced: Config.options.hyprland.advancedSettings

    function edit(kind: string, id: string) {
        HyprlandRules.beginEdit(kind, id);
        HyprNavigation.open(page, Qt.resolvedUrl("HyprRuleEditorPage.qml"));
    }

    function editApp(id: string) {
        HyprlandRules.beginEdit("windowrule", id);
        HyprNavigation.open(page, Qt.resolvedUrl("HyprAppRulePage.qml"));
    }

    function addRule(kind: string, prefix: string, spec: var) {
        const id = HyprlandRules.freeId(kind, prefix);
        HyprlandRules.save(kind, id, spec);
        page.edit(kind, id);
    }

    GridLayout {
        Layout.fillWidth: true
        columns: page.wide ? 4 : 2
        columnSpacing: 8
        rowSpacing: 8
        uniformCellWidths: true

        Repeater {
            model: HyprlandRules.appIds

            delegate: AppCard {
                required property var modelData

                readonly property var spec: HyprlandRules.find("windowrule", modelData) ?? ({})
                readonly property string windowClass:
                    HyprlandRules.patternLabel(String((spec.match ?? {}).class ?? ""))
                readonly property var entry: HyprlandRules.appEntry(windowClass)

                name: entry?.name ?? (windowClass === "" ? Translation.tr("New rule") : windowClass)
                appIcon: entry?.icon || AppSearch.guessIcon(windowClass)
                effects: {
                    const held = HyprlandRules.effectsOf("windowrule", spec);
                    return Object.keys(held).map(key => {
                        const label = HyprlandRules.effectInfo("windowrule", key)?.label ?? key;
                        return held[key] === true ? label : `${label} ${held[key]}`;
                    });
                }
                onClicked: page.editApp(modelData)
            }
        }

        AppCard {
            name: Translation.tr("Add an app")
            hint: Translation.tr("Pick an open window or an installed app")
            onClicked: HyprNavigation.open(page, Qt.resolvedUrl("HyprAppPickerPage.qml"))
        }

        // Keeps a lone card at its own width.
        Repeater {
            model: Math.max(0, parent.columns - 1 - HyprlandRules.appIds.length)
            delegate: Item {
                Layout.fillWidth: true
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Window rules")
        symbol: "filter_alt"
        description: Translation.tr("For everything the app cards do not cover: matching on a title, a tag or a state instead of a class, and the settings that are too rare to put on a card.")

        Repeater {
            model: HyprlandRules.rawWindowRuleIds

            delegate: RuleRow {
                required property var modelData

                ruleKind: "windowrule"
                ruleId: modelData
            }
        }

        HyprNavRow {
            buttonIcon: "add"
            text: Translation.tr("Add a window rule")
            value: HyprlandRules.rawWindowRules.length === 0 ? Translation.tr("None yet") : ""
            onOpenSubPage: page.addRule("windowrule", "win:", { "match": {} })
        }

        HyprOptionNote {
            notes: {
                const hand = HyprlandRules.inheritedRules.filter(rule => rule.kind === "windowrule");
                if (hand.length === 0) return [];
                return [{ "icon": "edit_note", "text": Translation.tr("%1 window rules are written by hand higher up in custom/rules.lua. They are left exactly as they are; anything set here loads afterwards and wins.").arg(hand.length) }];
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Layer rules")
        symbol: "layers"
        description: Translation.tr("Layers are the surfaces that are not windows: this shell's own panels, a launcher, a notification. A layer rule decides how one of them is blurred, ordered or animated.")

        Repeater {
            model: HyprlandRules.layerRuleIds

            delegate: RuleRow {
                required property var modelData

                ruleKind: "layerrule"
                ruleId: modelData
            }
        }

        HyprNavRow {
            buttonIcon: "add"
            text: Translation.tr("Add a layer rule")
            value: HyprlandRules.layerRules.length === 0 ? Translation.tr("None yet") : ""
            onOpenSubPage: page.addRule("layerrule", "layer:", { "match": {} })
        }

        HyprOptionNote {
            notes: {
                const out = [{ "icon": "lock", "text": Translation.tr("Namespaces starting with quickshell: belong to this shell. It re-applies its own blur, order and animation for them after every reload, so a rule written here for one of them is overwritten within the second.") }];
                const hand = HyprlandRules.inheritedRules.filter(rule => rule.kind === "layerrule");
                if (hand.length > 0)
                    out.push({ "icon": "edit_note", "text": Translation.tr("%1 layer rules are written by hand higher up in custom/rules.lua, and are left alone.").arg(hand.length) });
                if (HyprlandRules.liveNamespaces.length > 0)
                    out.push({ "icon": "search", "text": Translation.tr("On screen right now: %1")
                        .arg(HyprlandRules.liveNamespaces.join(", ")) });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Workspace rules")
        symbol: "space_dashboard"
        description: Translation.tr("Settings that belong to one workspace rather than to one window: which screen it lives on, whether it stays when empty, its own gaps or its own tiling engine.")

        Repeater {
            model: HyprlandRules.workspaceRuleIds

            delegate: RuleRow {
                required property var modelData

                ruleKind: "workspacerule"
                ruleId: modelData
            }
        }

        HyprNavRow {
            buttonIcon: "add"
            text: Translation.tr("Add a workspace rule")
            value: HyprlandRules.workspaceRules.length === 0 ? Translation.tr("None yet") : ""
            onOpenSubPage: page.addRule("workspacerule", "ws:", {})
        }

        HyprOptionNote {
            notes: [{ "icon": "info", "text": Translation.tr("Workspaces 1 to 100 are already given a screen on every start by hyprland/lib/init.lua, from the workspace map. Rules written here load afterwards and win, but both are setting it.") }]
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: page.advanced
        title: Translation.tr("Related settings")
        symbol: "link"
        description: Translation.tr("Opacity, blur, gaps and borders for every window at once live on the shell's own pages, not here. This page is for the exceptions.")

        Flow {
            Layout.fillWidth: true
            spacing: 6

            RelatedChip {
                pageId: "windows"
                label: Translation.tr("Windows")
            }

            RelatedChip {
                pageId: "tiling"
                label: Translation.tr("Window tiling")
            }

            RelatedChip {
                pageId: "workspaces"
                label: Translation.tr("Workspaces")
            }

            RelatedChip {
                pageId: "overlays"
                label: Translation.tr("Overlays")
            }
        }
    }

    HyprFooter {}

    /// One row per rule: what it selects, what it does, and a way in. Looked up by id so a
    /// change to one rule leaves every other row alone.
    component RuleRow: HyprNavRow {
        id: ruleRow

        required property string ruleKind
        required property string ruleId

        readonly property var spec: HyprlandRules.find(ruleRow.ruleKind, ruleRow.ruleId) ?? ({})

        buttonIcon: ruleRow.ruleKind === "layerrule" ? "layers"
            : (ruleRow.ruleKind === "workspacerule" ? "space_dashboard" : "filter_alt")
        text: HyprlandRules.matchSummary(ruleRow.ruleKind, ruleRow.spec)
        value: HyprlandRules.effectSummary(ruleRow.ruleKind, ruleRow.spec)
        onOpenSubPage: page.edit(ruleRow.ruleKind, ruleRow.ruleId)
    }

    /// One app and what its rule does. Without an icon it is the card that adds one.
    component AppCard: RippleButton {
        id: card

        property string name: ""
        property string appIcon: ""
        property string hint: ""
        property var effects: []

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 172
        padding: 18
        buttonRadius: Appearance.rounding.verylarge
        colBackground: Appearance.colors.colLayer1
        colBackgroundHover: Appearance.colors.colLayer1Hover
        colRipple: Appearance.colors.colLayer1Active
        Accessible.name: card.name

        contentItem: ColumnLayout {
            spacing: 0

            Item {
                implicitWidth: 44
                implicitHeight: 44

                IconImage {
                    anchors.fill: parent
                    visible: card.appIcon !== ""
                    source: card.appIcon === "" ? "" : Quickshell.iconPath(card.appIcon, "application-x-executable")
                }
                MaterialShapeWrappedMaterialSymbol {
                    anchors.centerIn: parent
                    visible: card.appIcon === ""
                    text: "add"
                    iconSize: 24
                    padding: 10
                    shape: MaterialShape.Shape.Cookie7Sided
                    color: Appearance.colors.colPrimary
                    colSymbol: Appearance.colors.colOnPrimary
                }
            }

            StyledText {
                Layout.topMargin: 10
                Layout.fillWidth: true
                text: card.name
                elide: Text.ElideRight
                font.family: Appearance.font.family.title
                font.variableAxes: Appearance.font.variableAxes.titleRounded
                font.pixelSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer1
            }

            Item {
                Layout.fillHeight: true
            }

            StyledText {
                Layout.fillWidth: true
                visible: card.effects.length === 0
                text: card.hint !== "" ? card.hint : Translation.tr("Does nothing yet")
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            // Two lines of chips at most: the rest are counted, not cut off.
            Flow {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: card.effects.length > 2 ? [card.effects[0], Translation.tr("%1 more").arg(card.effects.length - 1)]
                        : card.effects

                    delegate: Rectangle {
                        required property string modelData

                        implicitHeight: 24
                        implicitWidth: Math.min(effect.implicitWidth + 18, parent.width)
                        radius: height / 2
                        color: Appearance.colors.colSecondaryContainer

                        StyledText {
                            id: effect
                            anchors.fill: parent
                            anchors.leftMargin: 9
                            anchors.rightMargin: 9
                            verticalAlignment: Text.AlignVCenter
                            text: parent.modelData
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }
            }
        }
    }
}
