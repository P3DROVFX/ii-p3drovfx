import QtQuick
import QtTest
import qs.modules.common
import qs.modules.ii.cheatsheet

Item {
    id: root
    width: 600
    height: 400

    QtObject {
        id: mockCheatsheetRoot
        property string filter: ""
        property var categoryIcons: ({ "Media": "music_note" })
        property var sectionShapes: ["Circle"]
        property var keyBlacklist: ["Super_L"]
        property var keySubstitutions: ({})
        property real cardPadding: 12
        property real cardInnerSpacing: 6
        property real cardBindSpacing: 2

        function bindMatches(kb, sectionName) {
            return true;
        }
    }

    CheatsheetKeybindsCategory {
        id: category
        cardWidth: 320
        sectionIndex: 0
        cheatsheetRoot: mockCheatsheetRoot
        sectionData: ({
            name: "Media",
            defaultCount: 5,
            keybinds: [
                { mods: ["\ue7d9 SHIFT N"], key: "N", comment: "Media: Next track" },
                { mods: ["L\ue7d9"], key: "Super_L", comment: "Shell: Launcher" },
                { mods: ["\u{f08c7} ALT M"], key: "M", comment: "Media: Toggle mic" },
                { mods: ["CTRL + Z"], key: "Z", comment: "Edit: Undo" },
                { mods: ["\ue7d9"], key: "Super_L", comment: "Shell: Super only" }
            ]
        })
    }

    function findKeyChips(item, acc) {
        if (!item)
            return acc;
        if (item.hasOwnProperty("chipText") && item.hasOwnProperty("segments"))
            acc.push(item);
        const kids = item.children || [];
        for (let i = 0; i < kids.length; ++i)
            findKeyChips(kids[i], acc);
        return acc;
    }

    function chipLabels(chip) {
        const out = [];
        const row = chip.children[0];
        for (let i = 0; i < row.children.length; ++i) {
            const c = row.children[i];
            if (c.text !== undefined) {
                out.push({
                    text: c.text,
                    family: c.font.family,
                    weight: c.font.weight,
                    renderType: c.renderType
                });
            }
        }
        return out;
    }

    TestCase {
        name: "KeyChipTypography"
        when: windowShown

        function test_mixed_super_and_latin() {
            const chips = root.findKeyChips(category, []).filter(c => c.visible);
            compare(chips.length, 5);

            // Combined chip: Super glyph (BMP PUA) + Latin text (" SHIFT N")
            const mixed = root.chipLabels(chips[0]);
            compare(mixed.length, 2);
            compare(mixed[0].text, "\ue7d9");
            compare(mixed[0].family, Appearance.font.family.iconNerd);
            compare(mixed[0].weight, Font.Normal);
            compare(mixed[0].renderType, Text.CurveRendering);
            compare(mixed[1].text, " SHIFT N");
            compare(mixed[1].family, Appearance.font.family.monospace);
            compare(mixed[1].weight, Font.Bold);
            compare(mixed[1].renderType, Text.QtRendering);

            // Prefix Latin + trailing Super glyph ("L\ue7d9")
            const prefixed = root.chipLabels(chips[1]);
            compare(prefixed.length, 2);
            compare(prefixed[0].text, "L");
            compare(prefixed[0].family, Appearance.font.family.monospace);
            compare(prefixed[0].weight, Font.Bold);
            compare(prefixed[0].renderType, Text.QtRendering);
            compare(prefixed[1].text, "\ue7d9");
            compare(prefixed[1].family, Appearance.font.family.iconNerd);
            compare(prefixed[1].weight, Font.Normal);
            compare(prefixed[1].renderType, Text.CurveRendering);

            // Supplementary PUA glyph (surrogate pair) + Latin text
            const supp = root.chipLabels(chips[2]);
            compare(supp.length, 2);
            compare(supp[0].text, "\u{f08c7}");
            compare(supp[0].family, Appearance.font.family.iconNerd);
            compare(supp[0].weight, Font.Normal);
            compare(supp[0].renderType, Text.CurveRendering);
            compare(supp[1].text, " ALT M");
            compare(supp[1].family, Appearance.font.family.monospace);
            compare(supp[1].weight, Font.Bold);
            compare(supp[1].renderType, Text.QtRendering);

            // Plain Latin chord stays single bold monospace QtRendering run
            const plain = root.chipLabels(chips[3]);
            compare(plain.length, 1);
            compare(plain[0].text, "CTRL + Z");
            compare(plain[0].family, Appearance.font.family.monospace);
            compare(plain[0].weight, Font.Bold);
            compare(plain[0].renderType, Text.QtRendering);

            // Standalone Super icon chip stays iconNerd + CurveRendering
            const iconOnly = root.chipLabels(chips[4]);
            compare(iconOnly.length, 1);
            compare(iconOnly[0].text, "\ue7d9");
            compare(iconOnly[0].family, Appearance.font.family.iconNerd);
            compare(iconOnly[0].weight, Font.Normal);
            compare(iconOnly[0].renderType, Text.CurveRendering);

            verify(chips[0].implicitWidth > 40);
            verify(chips[0].implicitHeight > 15);
        }
    }
}
