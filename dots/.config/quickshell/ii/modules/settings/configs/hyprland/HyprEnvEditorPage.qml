pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * One environment variable.
 *
 * A variable already written by hand is edited here too, and the edit does not touch that line:
 * it writes one into the block at the end of the same file, which runs afterwards and wins. That
 * keeps the promise the rest of this hub makes - nothing outside the block is ever rewritten -
 * and it is why a hand-written line stays visible underneath after a change.
 */
HyprSubPage {
    id: subPageRoot

    readonly property string original: HyprlandEnv.editName
    readonly property string name: String(HyprlandEnv.draft.name ?? "")
    readonly property bool isNew: subPageRoot.original === ""
    readonly property string source: subPageRoot.name === "" ? ""
        : HyprlandEnv.envSource(subPageRoot.name)
    readonly property var below: HyprlandGui.inheritedEnv[subPageRoot.name]
        ?? HyprlandEnv.upstreamMap[subPageRoot.name] ?? null
    readonly property int generation: HyprlandEnv.editGeneration

    /// Fill the fields from the draft. Called when the editor is pointed at something, never in
    /// response to the draft changing - the fields are what changes it.
    function seed() {
        nameField.inputText = String(HyprlandEnv.draft.name ?? "");
        valueField.inputText = String(HyprlandEnv.draft.value ?? "");
    }

    onGenerationChanged: subPageRoot.seed()
    Component.onCompleted: subPageRoot.seed()

    function save() {
        if (!HyprlandEnv.commitDraft()) return;
        subPageRoot.goBack();
    }

    function remove() {
        if (subPageRoot.original !== "") HyprlandEnv.clearVariable(subPageRoot.original);
        subPageRoot.goBack();
    }

    title: subPageRoot.isNew ? Translation.tr("New variable") : subPageRoot.original
    subtitle: Translation.tr("Written into custom/env.lua")
    headerActions: HyprPill {
        prominent: true
        enabled: HyprlandEnv.draftProblems.length === 0
        materialIcon: "check"
        mainText: subPageRoot.isNew ? Translation.tr("Add it") : Translation.tr("Save it")
        onClicked: subPageRoot.save()
    }

    // ── The variable ──────────────────────────────────────────────────────
    AppSettingsSection {
        title: Translation.tr("Variable")
        symbol: "code"

        HyprField {
            id: nameField
            icon: "label"
            text: Translation.tr("Name")
            placeholderText: "EDITOR"
            // Written on every keystroke rather than when the field is left, so that what is
            // wrong with a name is said while it is being typed and the save button below
            // means what it says by the time it is reached.
            textField.onTextChanged: HyprlandEnv.putDraft("name", nameField.textField.text)
        }

        HyprField {
            id: valueField
            icon: "edit"
            text: Translation.tr("Value")
            placeholderText: "nvim"
            textField.onTextChanged: HyprlandEnv.putDraft("value", valueField.textField.text)
        }

        HyprOptionNote {
            notes: {
                const out = [];
                for (const problem of HyprlandEnv.draftProblems)
                    out.push({ "icon": "error", "text": problem });
                if (subPageRoot.below !== null)
                    out.push({ "icon": "edit_note", "text": Translation.tr("%1 is already set to %2 at line %3 of a file that loads first. What you write here runs after it and replaces it.")
                        .arg(subPageRoot.name)
                        .arg(HyprlandEnv.plainValue(subPageRoot.below.value) || Translation.tr("nothing"))
                        .arg(subPageRoot.below.line ?? 0) });
                if (HyprlandEnv.claimedNames[subPageRoot.name] === true)
                    out.push({ "icon": "widgets", "text": Translation.tr("A control on the Cursor & icons page also sets %1. Both write the same line, and whichever you touch last is what is there.")
                        .arg(subPageRoot.name) });
                out.push({ "icon": "schedule", "text": Translation.tr("Programs already running keep the value they were started with. This reaches whatever you open next, and the whole session after a re-login.") });
                return out;
            }
        }
    }

    // ── Doing it ──────────────────────────────────────────────────────────
    AppSettingsSection {
        Layout.topMargin: 12
        // Empty for a new variable, and for one the sentence below has nothing to say about.
        visible: subPageRoot.source !== ""
        title: Translation.tr("This variable")
        symbol: "code"

        AppSettingRow {
            visible: subPageRoot.source === "managed"
            symbol: "delete"
            title: Translation.tr("Remove it")
            description: subPageRoot.below !== null
                ? Translation.tr("The older line takes over again")
                : Translation.tr("Nothing sets it afterwards")
            clickable: true
            onClicked: subPageRoot.remove()
        }

        HyprOptionNote {
            notes: {
                if (subPageRoot.source === "hand")
                    return [{ "icon": "shield", "text": Translation.tr("This one was written by hand. Saving leaves that line exactly where it is and adds one below it — this page never edits anything outside its own block.") }];
                if (subPageRoot.source === "upstream")
                    return [{ "icon": "inventory", "text": Translation.tr("This one comes from hyprland/env.lua, which every update replaces. That is why the new value goes into custom/env.lua instead.") }];
                return [];
            }
        }
    }
}
