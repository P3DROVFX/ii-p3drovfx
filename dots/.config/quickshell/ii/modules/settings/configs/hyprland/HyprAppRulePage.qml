pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets

/**
 * Settings -> Hyprland -> App rules -> one app.
 *
 * Everything the hub can do to one application's windows. The page is one `hl.window_rule` call:
 * one match, and every setting turned on for it. Hyprland takes several settings in a single
 * call, so the file gets one readable line per app rather than one per switch, and the whole
 * page is undone by deleting that line.
 *
 * Turning a switch off removes its setting instead of writing `false`. The two are not the same
 * thing in Hyprland - `float = false` forces a window to tile, which is a different intention
 * from not having an opinion - and a page whose switches are all off should leave nothing behind.
 * The full vocabulary, including the explicit `false`, is a tap away in the rule editor.
 */
HyprSubPage {
    id: page

    /// Set by the App rules page before it opens this, the same way the full rule editor is.
    readonly property string ruleId: HyprlandRules.editId
    readonly property var spec: HyprlandRules.find("windowrule", page.ruleId) ?? ({})
    readonly property var match: page.spec.match ?? ({})
    readonly property string windowClass: HyprlandRules.patternLabel(String(page.match.class ?? ""))

    title: HyprlandRules.appEntry(page.windowClass)?.name
        ?? (page.windowClass === "" ? Translation.tr("New rule") : page.windowClass)
    subtitle: HyprlandRules.effectSummary("windowrule", page.spec)
    appIcon: page.windowClass === "" ? "" : AppSearch.guessIcon(page.windowClass)

    /// `undefined` takes the field out of the rule. Off means "no opinion" here rather than
    /// "false": a rule that says `float = false` is not the same as one that says nothing.
    function put(key: string, newValue: var) {
        HyprlandRules.putEffect("windowrule", page.ruleId, key, newValue);
    }

    function putMatch(key: string, newValue: string) {
        const next = Object.assign({}, page.spec);
        const match = Object.assign({}, page.match);
        if (newValue === "") delete match[key];
        else match[key] = newValue;
        next.match = match;
        HyprlandRules.save("windowrule", page.ruleId, next);
    }

    /// A setting that is only written while it is on.
    component RuleSwitch: HyprToggle {
        id: ruleSwitch

        required property string settingKey

        switchOn: page.spec[ruleSwitch.settingKey] === true
        onRequested: wanted => page.put(ruleSwitch.settingKey, wanted ? true : undefined)
    }

    /// A setting that is only written while it holds something.
    component RuleField: HyprField {
        id: ruleField

        required property string settingKey

        value: String(page.spec[ruleField.settingKey] ?? "")
        onEdited: text => page.put(ruleField.settingKey, text === "" ? undefined : text)
    }

    AppSettingsSection {
        title: Translation.tr("What it matches")
        symbol: "filter_alt"

        HyprField {
            icon: "widgets"
            text: Translation.tr("Window class")
            placeholderText: "^(firefox)$"
            tooltip: Translation.tr("A regular expression. Anchoring it with ^( )$ is what stops \"code\" from also catching \"codium\".")
            value: String(page.match.class ?? "")
            onEdited: text => page.putMatch("class", text)
        }

        HyprField {
            icon: "title"
            text: Translation.tr("Only when the title matches")
            placeholderText: Translation.tr("Any title")
            value: String(page.match.title ?? "")
            onEdited: text => page.putMatch("title", text)
        }

        HyprMatchPreview {
            match: page.match
        }
    }

    GridLayout {
        Layout.topMargin: 12
        Layout.fillWidth: true
        columns: page.wide ? 2 : 1
        columnSpacing: 12
        rowSpacing: 20
        uniformCellWidths: true

        AppSettingsSection {
            Layout.alignment: Qt.AlignTop
            title: Translation.tr("Where it opens")
            symbol: "open_in_new"

            RuleSwitch {
                settingKey: "float"
                buttonIcon: "picture_in_picture"
                text: Translation.tr("Always float")
            }

            RuleSwitch {
                settingKey: "tile"
                buttonIcon: "grid_view"
                text: Translation.tr("Always tile")
            }

            RuleSwitch {
                settingKey: "center"
                buttonIcon: "center_focus_weak"
                text: Translation.tr("Open centred")
                help: Translation.tr("Only does anything to a floating window.")
            }

            RuleField {
                settingKey: "workspace"
                icon: "space_dashboard"
                text: Translation.tr("Always open on workspace")
                placeholderText: Translation.tr("Wherever it is")
                tooltip: Translation.tr("A number, a name, or special:magic. Add \" silent\" to send it there without following it.")
            }

            RuleField {
                settingKey: "size"
                icon: "resize"
                text: Translation.tr("Size")
                placeholderText: "1200 800"
                tooltip: Translation.tr("Width then height, separated by a space. Pixels, percentages, or an expression like (monitor_w*0.5).")
            }

            RuleField {
                settingKey: "move"
                icon: "drag_pan"
                text: Translation.tr("Position")
                placeholderText: Translation.tr("Wherever it lands")
                tooltip: Translation.tr("Only applies to a floating window.")
            }
        }

        AppSettingsSection {
            Layout.alignment: Qt.AlignTop
            title: Translation.tr("How it looks and behaves")
            symbol: "visibility"

            RuleSwitch {
                settingKey: "no_blur"
                buttonIcon: "blur_off"
                text: Translation.tr("No blur behind it")
            }

            RuleSwitch {
                settingKey: "no_anim"
                buttonIcon: "animation"
                text: Translation.tr("No open or close animation")
            }

            RuleSwitch {
                settingKey: "immediate"
                buttonIcon: "bolt"
                text: Translation.tr("Allow tearing")
                help: Translation.tr("Lets a frame reach the screen mid-refresh. Lower latency in a game, visible tearing in anything else.")
            }

            HyprToggle {
                buttonIcon: "bedtime_off"
                text: Translation.tr("Keep the screen awake while it is focused")
                help: Translation.tr("The rule editor also offers \"always\" and \"only while fullscreen\".")
                switchOn: String(page.spec.idle_inhibit ?? "none") !== "none"
                onRequested: wanted => page.put("idle_inhibit", wanted ? "focus" : undefined)
            }

            RuleField {
                settingKey: "opacity"
                icon: "opacity"
                text: Translation.tr("Opacity")
                placeholderText: "0.9"
                tooltip: Translation.tr("One number for every state, or three for active, inactive and fullscreen. Put \"override\" after a number to ignore the shell's own opacity.")
            }
        }
    }

    AppSettingsSection {
        Layout.topMargin: 12
        title: Translation.tr("This rule")
        symbol: "code"

        HyprNavRow {
            buttonIcon: "tune"
            text: Translation.tr("All window rule settings")
            value: Translation.tr("%1 set").arg(Object.keys(HyprlandRules.effectsOf("windowrule", page.spec)).length)
            onOpenSubPage: {
                HyprlandRules.beginEdit("windowrule", page.ruleId);
                page.activeSubPage = Qt.resolvedUrl("HyprRuleEditorPage.qml");
            }
        }

        AppSettingRow {
            symbol: "delete"
            title: Translation.tr("Remove every rule for this app")
            clickable: true
            onClicked: {
                HyprlandRules.remove("windowrule", page.ruleId);
                page.goBack();
            }
        }
    }
}
