const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

function loadSearchRanking() {
    const filePath = path.join(__dirname, "..", "modules", "common", "functions", "search_ranking.js");
    const raw = fs.readFileSync(filePath, "utf8").replace(/^\.pragma library\s*/, "");
    const factory = new Function(
        raw +
            "\nreturn { TIER_NONE, TIER_FUZZY, TIER_KEYWORD_PREFIX, TIER_KEYWORD_EXACT, TIER_NAME_WORD_PREFIX, TIER_NAME_PREFIX, TIER_EXACT, normalizeText, wordTokens, nameMatchTier, shellActionMatchTier, frecencyScore, shellActionScore, itemMatchTier, effectiveSectionOrder };"
    );
    return factory();
}

const SR = loadSearchRanking();

test("single-letter query 'f' matches File Manager shell app by name prefix, not non-app actions", () => {
    const fmKeywords = ["filemanager", "file manager", "files", "arquivos", "gerenciador de arquivos", "folders"];
    const tier = SR.shellActionMatchTier("File Manager", "File Manager", fmKeywords, "f", true);
    assert.equal(tier, SR.TIER_NAME_PREFIX);

    // Localized Portuguese name also matches 'g' and English name still matches 'f'
    assert.equal(
        SR.shellActionMatchTier("File Manager", "Gerenciador de Arquivos", fmKeywords, "f", true),
        SR.TIER_NAME_PREFIX
    );
    assert.equal(
        SR.shellActionMatchTier("File Manager", "Gerenciador de Arquivos", fmKeywords, "g", true),
        SR.TIER_NAME_PREFIX
    );

    // Non-app shell actions do not spam single-letter queries
    assert.equal(
        SR.shellActionMatchTier("Focus Bar", "Focus Bar", ["focus bar", "bar"], "f", false),
        SR.TIER_NONE
    );
});

test("query 'ed' does not match Calendar ('schedule') or Gallery ('media') via mid-word keyword substrings", () => {
    const calendarKeywords = [
        "calendar", "calendario", "calendário", "timetable", "agenda",
        "schedule", "events", "eventos", "horario", "horário"
    ];
    const galleryKeywords = [
        "gallery", "galeria", "photos", "fotos", "images", "imagens",
        "videos", "vídeos", "albums", "álbuns", "media", "midia", "mídia"
    ];

    assert.equal(SR.shellActionMatchTier("Calendar", "Calendar", calendarKeywords, "ed", true), SR.TIER_NONE);
    assert.equal(SR.shellActionMatchTier("Gallery", "Gallery", galleryKeywords, "ed", true), SR.TIER_NONE);

    // Direct word-start keyword match still works for intentional prefixes
    assert.equal(SR.shellActionMatchTier("Calendar", "Calendar", calendarKeywords, "ag", true), SR.TIER_KEYWORD_PREFIX);
    assert.equal(SR.shellActionMatchTier("Calendar", "Calendar", calendarKeywords, "schedule", true), SR.TIER_KEYWORD_EXACT);
});

test("effectiveSectionOrder keeps shellApps above apps on equal match tier ('f' -> File Manager over Figma/Files)", () => {
    const userOrder = ["suggested", "shellApps", "aliases", "best", "apps", "actions"];
    const buckets = {
        shellApps: [{ key: "shell:filemanager", name: "File Manager", matchTier: SR.TIER_NAME_PREFIX }],
        apps: [
            { key: "app:figma-linux", name: "figma-next" },
            { key: "app:org.gnome.Nautilus", name: "Files" }
        ]
    };

    const order = SR.effectiveSectionOrder(userOrder, buckets, "f");
    assert.ok(order.indexOf("shellApps") < order.indexOf("apps"));
});

test("effectiveSectionOrder promotes direct app prefix match ('Steam' for 'st', 'Eden' for 'ed') over weaker shellApp keyword match", () => {
    const userOrder = ["suggested", "shellApps", "aliases", "best", "apps", "actions"];
    const buckets = {
        shellApps: [
            { key: "shell:usage", name: "App Usage", matchTier: SR.TIER_KEYWORD_PREFIX },
            { key: "shell:clock", name: "Clock", matchTier: SR.TIER_KEYWORD_PREFIX }
        ],
        apps: [
            { key: "app:steam", name: "Steam" }
        ]
    };

    const order = SR.effectiveSectionOrder(userOrder, buckets, "st");
    assert.ok(order.indexOf("apps") < order.indexOf("shellApps"));
    // Sections ahead of shellApps stay untouched
    assert.equal(order[0], "suggested");
    assert.equal(order[1], "apps");
    assert.equal(order[2], "shellApps");
});

test("effectiveSectionOrder is symmetric when user puts apps above shellApps", () => {
    const userOrder = ["apps", "shellApps"];

    // Equal tier: respects user order (apps stays first)
    const tieOrder = SR.effectiveSectionOrder(
        userOrder,
        {
            apps: [{ key: "app:files", name: "Files" }],
            shellApps: [{ key: "shell:filemanager", name: "File Manager", matchTier: SR.TIER_NAME_PREFIX }]
        },
        "f"
    );
    assert.deepEqual(tieOrder, ["apps", "shellApps"]);

    // Stronger shellApp tier: shellApps rises above fuzzy app match
    const strongShellOrder = SR.effectiveSectionOrder(
        userOrder,
        {
            apps: [{ key: "app:blender", name: "Blender" }],
            shellApps: [{ key: "shell:calendar", name: "Calendar", matchTier: SR.TIER_NAME_PREFIX }]
        },
        "cal"
    );
    assert.deepEqual(strongShellOrder, ["shellApps", "apps"]);
});

test("frecencyScore prioritizes exact > prefix > word-start > fuzzy regardless of high usage on weaker matches", () => {
    const exactUnused = SR.frecencyScore("Code", "code", 1.0, 0);
    const prefixHeavy = SR.frecencyScore("Code - Insiders", "code", 0.9, 500);
    const wordStartHeavy = SR.frecencyScore("Visual Studio Code", "code", 0.85, 500);
    const fuzzyHeavy = SR.frecencyScore("Discord", "code", 0.4, 500);

    assert.ok(exactUnused > prefixHeavy, "exact match beats heavily used prefix match");
    assert.ok(prefixHeavy > wordStartHeavy, "prefix match beats heavily used word-start match");
    assert.ok(wordStartHeavy > fuzzyHeavy, "word-start match beats heavily used fuzzy match");

    // Within the same tier (prefix), higher usage still wins
    const edenPrefixUsed = SR.frecencyScore("Eden", "ed", 1.0, 16);
    const edenPrefixUnused = SR.frecencyScore("Eden", "ed", 1.0, 0);
    assert.ok(edenPrefixUsed > edenPrefixUnused);
});

test("shellActionScore ranks higher tier first and uses frecency as tiebreaker within same tier", () => {
    const clockUsed = SR.shellActionScore("Clock", "Clock", SR.TIER_NAME_PREFIX, 32, true);
    const calendarUnused = SR.shellActionScore("Calendar", "Calendar", SR.TIER_NAME_PREFIX, 0, true);
    assert.ok(clockUsed > calendarUnused);

    const exactUnused = SR.shellActionScore("Calendar", "Calendar", SR.TIER_EXACT, 0, true);
    assert.ok(exactUnused > clockUsed);
});
