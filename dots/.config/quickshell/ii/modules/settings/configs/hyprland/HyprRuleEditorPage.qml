pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * One rule, in full: what it selects, and every setting Hyprland will accept on it.
 *
 * Which rule is being edited comes from HyprlandRules rather than from a property, because a
 * sub-page is loaded by URL and there is nowhere to put an argument. The page is deliberately
 * one screen for all three kinds - a window rule, a layer rule and a workspace rule differ in
 * what they select and in their vocabulary, not in how you work on them.
 *
 * Every setting except a switch is a text box. Hyprland's own rule values are text - "0.9
 * override 0.8", "(monitor_w*0.5) (monitor_h*0.5)", "3 silent" - and a spin box cannot express
 * any of them. Numbers are converted on the way out so the Lua stays typed, and an empty box
 * means the setting is not in the rule at all.
 */
HyprSubPage {
    id: subPageRoot

    readonly property string kind: HyprlandRules.editKind
    readonly property string ruleId: HyprlandRules.editId
    readonly property var spec: HyprlandRules.find(subPageRoot.kind, subPageRoot.ruleId) ?? ({})
    readonly property var match: subPageRoot.spec.match ?? ({})
    readonly property var effects: HyprlandRules.effectsOf(subPageRoot.kind, subPageRoot.spec)
    readonly property var catalogue: HyprlandRules.effectsFor(subPageRoot.kind)

    /// Settings added on this visit but still empty. Without this an added text setting would
    /// vanish the moment it appeared, because nothing is written until you type into it.
    property var revealed: []

    readonly property var shownKeys: {
        const out = Object.keys(subPageRoot.effects);
        for (const key of Array.from(subPageRoot.revealed))
            if (!out.includes(key)) out.push(key);
        return out;
    }

    function entryFor(key: string): var {
        return subPageRoot.catalogue.find(effect => effect.key === key)
            ?? ({ "key": key, "type": "string", "icon": "code", "label": key });
    }

    property var _memo: ({})

    /// Kept by identity: these feed the Repeaters below, and typing a value into one field
    /// must not rebuild every other row on the page.
    readonly property var shownSwitches: ObjectUtils.keep(subPageRoot._memo, "shownSwitches",
        subPageRoot.shownKeys
            .filter(key => subPageRoot.entryFor(key).type === "bool")
            .map(key => subPageRoot.entryFor(key)))
    readonly property var shownFields: ObjectUtils.keep(subPageRoot._memo, "shownFields",
        subPageRoot.shownKeys
            .filter(key => subPageRoot.entryFor(key).type !== "bool")
            .map(key => subPageRoot.entryFor(key)))

    /// Whether one catalogue chip is offered right now. The chips are built once from the
    /// whole catalogue and hide themselves instead of being rebuilt: fifty buttons torn down
    /// per keystroke was what made typing in the add box stutter.
    function offerable(effect: var): bool {
        if (subPageRoot.shownKeys.includes(effect.key)) return false;
        const query = addSearch.text.trim().toLowerCase();
        if (query === "") return true;
        return effect.key.indexOf(query) >= 0 || effect.label.toLowerCase().indexOf(query) >= 0;
    }

    title: {
        if (subPageRoot.kind === "layerrule")
            return Translation.tr("Layer rule");
        if (subPageRoot.kind === "workspacerule")
            return Translation.tr("Workspace rule");
        const cls = HyprlandRules.patternLabel(String(subPageRoot.match.class ?? ""));
        return cls === "" ? Translation.tr("Window rule") : HyprlandRules.appLabel(cls);
    }

    // --------------------------------------------------------------------- writing

    function put(key: string, raw: var) {
        const effect = subPageRoot.entryFor(key);
        if (raw === undefined) {
            HyprlandRules.putEffect(subPageRoot.kind, subPageRoot.ruleId, key, undefined);
            return;
        }
        if (effect.type === "int") {
            const number = parseInt(raw, 10);
            HyprlandRules.putEffect(subPageRoot.kind, subPageRoot.ruleId, key,
                isNaN(number) ? undefined : number);
            return;
        }
        if (effect.type === "float") {
            const number = parseFloat(raw);
            HyprlandRules.putEffect(subPageRoot.kind, subPageRoot.ruleId, key,
                isNaN(number) ? undefined : number);
            return;
        }
        HyprlandRules.putEffect(subPageRoot.kind, subPageRoot.ruleId, key, raw);
    }

    function reveal(key: string) {
        const effect = subPageRoot.entryFor(key);
        if (effect.type === "bool") {
            HyprlandRules.putEffect(subPageRoot.kind, subPageRoot.ruleId, key, true);
            return;
        }
        subPageRoot.revealed = Array.from(subPageRoot.revealed).concat([key]);
    }

    function drop(key: string) {
        subPageRoot.revealed = Array.from(subPageRoot.revealed).filter(other => other !== key);
        HyprlandRules.putEffect(subPageRoot.kind, subPageRoot.ruleId, key, undefined);
    }

    function putMatch(key: string, newValue: var) {
        const next = Object.assign({}, subPageRoot.spec);
        const match = Object.assign({}, subPageRoot.match);
        if (newValue === undefined || newValue === "") delete match[key];
        else match[key] = newValue;
        next.match = match;
        HyprlandRules.save(subPageRoot.kind, subPageRoot.ruleId, next);
    }

    function putSelector(newValue: string) {
        const next = Object.assign({}, subPageRoot.spec);
        next.workspace = newValue;
        HyprlandRules.save(subPageRoot.kind, subPageRoot.ruleId, next);
    }

    /// The hint under a text setting: what it wants, and what it will accept.
    function hintFor(effect: var): string {
        if (effect.hint !== undefined) return effect.hint;
        if (effect.type === "enum") return Translation.tr("One of: %1").arg(effect.values.join(", "));
        if (effect.type === "int") return Translation.tr("A whole number.");
        if (effect.type === "float") return Translation.tr("A number, decimals allowed.");
        if (effect.type === "vec2") return Translation.tr("Two values separated by a space.");
        if (effect.type === "gradient") return Translation.tr("A colour like rgba(ff0000ff).");
        return "";
    }

    appIcon: {
        const cls = HyprlandRules.patternLabel(String(subPageRoot.match.class ?? ""));
        return subPageRoot.kind === "windowrule" && cls !== "" ? AppSearch.guessIcon(cls) : "";
    }
    subtitle: Translation.tr("%1 of %2 settings in use")
        .arg(Object.keys(subPageRoot.effects).length).arg(subPageRoot.catalogue.length)

    GridLayout {
        Layout.fillWidth: true
        visible: subPageRoot.kind === "windowrule"
        columns: subPageRoot.wide ? 2 : 1
        columnSpacing: 12
        rowSpacing: 20
        uniformCellWidths: true

        AppSettingsSection {
            Layout.alignment: Qt.AlignTop
            title: Translation.tr("What it matches")
            symbol: "filter_alt"

            Repeater {
                model: HyprlandRules.windowMatchFields.filter(field => field.type === "regex")

                delegate: HyprField {
                    required property var modelData

                    icon: modelData.icon
                    text: modelData.label
                    placeholderText: modelData.placeholder ?? Translation.tr("Any")
                    value: String(subPageRoot.match[modelData.key] ?? "")
                    onEdited: text => subPageRoot.putMatch(modelData.key, text)
                }
            }
        }

        AppSettingsSection {
            Layout.alignment: Qt.AlignTop
            title: Translation.tr("Only when the window is")
            symbol: "select_window"

            Repeater {
                model: HyprlandRules.windowMatchFields.filter(field => field.type === "tri")

                delegate: HyprSelect {
                    required property var modelData

                    title: modelData.label
                    icon: modelData.icon
                    currentOverride: subPageRoot.match[modelData.key] === undefined
                        ? "" : String(subPageRoot.match[modelData.key])
                    options: [
                        { "label": Translation.tr("Either"), "value": "" },
                        { "label": Translation.tr("Yes"), "value": "1" },
                        { "label": Translation.tr("No"), "value": "0" }
                    ]
                    onSelected: newValue => subPageRoot.putMatch(modelData.key,
                        newValue === "" ? undefined : Number(newValue))
                }
            }

            HyprMatchPreview {
                match: subPageRoot.match
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Which layer")
        symbol: "layers"
        visible: subPageRoot.kind === "layerrule"

        HyprField {
            icon: "label"
            text: Translation.tr("Namespace")
            placeholderText: "^(waybar)$"
            tooltip: Translation.tr("A regular expression over the layer surface's namespace.")
            value: String(subPageRoot.match.namespace ?? "")
            onEdited: text => subPageRoot.putMatch("namespace", text)
        }

        HyprOptionNote {
            notes: {
                const pattern = String(subPageRoot.match.namespace ?? "");
                if (pattern === "") return [];
                const out = [];
                if (HyprlandGui.shellOwnedNamespace(pattern))
                    out.push({ "icon": "lock", "text": Translation.tr("This shell re-applies its own rules for quickshell: namespaces after every reload, so anything set here is overwritten within the second. Change these on the shell's own pages instead.") });
                const regex = HyprlandRules.compile(pattern);
                if (regex === null) {
                    out.push({ "icon": "error", "text": Translation.tr("That is not a valid pattern.") });
                    return out;
                }
                const hits = HyprlandRules.liveNamespaces.filter(name => regex.test(name));
                out.push(hits.length === 0
                    ? { "icon": "search",
                        "text": Translation.tr("No layer on screen right now has a matching namespace.") }
                    : { "icon": "check",
                        "text": Translation.tr("Matches on screen now: %1").arg(hits.join(", ")) });
                return out;
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Which workspace")
        symbol: "space_dashboard"
        visible: subPageRoot.kind === "workspacerule"

        HyprField {
            icon: "tag"
            text: Translation.tr("Workspace")
            placeholderText: "3"
            tooltip: Translation.tr("A number, a name, or special:magic.")
            value: String(subPageRoot.spec.workspace ?? "")
            onEdited: text => subPageRoot.putSelector(text)
        }

        HyprOptionNote {
            notes: HyprlandRules.workspaceIsMapped(String(subPageRoot.spec.workspace ?? ""))
                && subPageRoot.effects.monitor !== undefined
                ? [{ "icon": "info", "text": Translation.tr("hyprland/lib/init.lua already writes a screen for workspaces 1 to 100 on every start. This rule loads afterwards, so the screen chosen here wins - but both are setting it.") }]
                : []
        }
    }

    // ── Settings ──────────────────────────────────────────────────────────
    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Settings in use")
        symbol: "tune"

        StyledText {
            Layout.fillWidth: true
            visible: subPageRoot.shownKeys.length === 0
            text: Translation.tr("This rule does nothing yet. Add a setting below.")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: subPageRoot.shownSwitches

            delegate: HyprToggle {
                required property var modelData

                buttonIcon: modelData.icon
                text: modelData.label
                switchOn: subPageRoot.effects[modelData.key] === true
                onRequested: wanted => {
                    if (wanted) subPageRoot.put(modelData.key, true);
                    else subPageRoot.drop(modelData.key);
                }
            }
        }

        Repeater {
            model: subPageRoot.shownFields

            /// A rule setting as a text box. Empty takes the setting out of the rule entirely.
            delegate: HyprField {
                id: effectField

                required property var modelData

                icon: modelData.icon
                text: modelData.label
                placeholderText: modelData.placeholder ?? Translation.tr("Not set")
                tooltip: subPageRoot.hintFor(modelData)
                value: String(subPageRoot.effects[modelData.key] ?? "")
                onEdited: text => subPageRoot.put(modelData.key, text === "" ? undefined : text)

                RippleButton {
                    Accessible.name: Translation.tr("Remove")
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer1Hover
                    onClicked: subPageRoot.drop(effectField.modelData.key)

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 18
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("Add a setting")
        symbol: "add"

        HyprSearchField {
            id: addSearch
            Layout.bottomMargin: 8
            placeholderText: Translation.tr("Search %1 settings").arg(subPageRoot.catalogue.length)
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: subPageRoot.catalogue

                delegate: RippleButton {
                    required property var modelData

                    visible: subPageRoot.offerable(modelData)
                    implicitHeight: 36
                    implicitWidth: addRow.implicitWidth + 22
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer1Hover
                    colRipple: Appearance.colors.colLayer1Active
                    onClicked: subPageRoot.reveal(modelData.key)

                    contentItem: RowLayout {
                        id: addRow
                        spacing: 5

                        MaterialSymbol {
                            Layout.leftMargin: 11
                            text: modelData.icon
                            iconSize: 18
                            color: Appearance.colors.colSubtext
                        }

                        StyledText {
                            Layout.rightMargin: 11
                            text: modelData.label
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }
            }
        }
    }

    // ── The rule itself ───────────────────────────────────────────────────
    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("This rule")
        symbol: "code"
        description: Translation.tr("Written to the block at the end of ~/.config/hypr/custom/rules.lua, which loads after the shell's own rules and after anything you wrote above it.")

        AppSettingRow {
            symbol: "delete"
            title: Translation.tr("Delete this rule")
            clickable: true
            onClicked: {
                HyprlandRules.remove(subPageRoot.kind, subPageRoot.ruleId);
                subPageRoot.goBack();
            }
        }
    }
}
