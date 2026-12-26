// Run with node scripts/tests/test_dock_widget_sync.cjs
// Exercise the Settings switch and the shell's mirror against separate snapshots.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const read = file => fs.readFileSync(path.resolve(__dirname, "../..", file), "utf8");
const catalog = vm.createContext({});
vm.runInContext(read("modules/ii/dock/utilities/DockUtilityCatalog.js").replace(".pragma library", ""), catalog);
const prefs = read("modules/common/LocalPreferences.qml");
const card = read("modules/settings/configs/dockUtilities/DockUtilityCard.qml");

function method(source, name, context) {
    const start = source.indexOf("    function " + name + "(");
    assert.notEqual(start, -1);
    const end = source.indexOf("\n    }", start);
    return vm.runInNewContext("(" + source.slice(start, end + 6) + ")", context);
}

const saved = {
    "dock.order": ["util:notifications", "runningApps"],
    "dock.utilityWidgets": [{kind: "notifications", wide: false}],
};
const dock = {order: saved["dock.order"], utilityWidgets: saved["dock.utilityWidgets"]};
const Config = {
    ready: true, options: {dock},
    defaultOptions: {dock: {order: ["runningApps"], utilityWidgets: []}},
    snapshotDefaults: structuredClone,
};
const root = {ready: true, saved, info: {kind: "notifications"}};
const context = {Config, root, DockUtilityCatalog: catalog};
for (const name of ["getIn", "sameAsDefault", "applyInto", "restoreIntoConfig"])
    root[name] = method(prefs, name, context);

method(card, "setAdded", context)(false);
assert.deepEqual(structuredClone(dock), Config.defaultOptions.dock);
// config.json arrives before local-preferences.json. The last widget stays off.
root.restoreIntoConfig(structuredClone(Config.options));
assert.deepEqual(structuredClone(dock), Config.defaultOptions.dock);
// A missing config at startup should still recover the user's layout.
root.restoreIntoConfig();
assert.deepEqual(structuredClone(dock.utilityWidgets), saved["dock.utilityWidgets"]);
assert.deepEqual(structuredClone(dock.order), saved["dock.order"]);
