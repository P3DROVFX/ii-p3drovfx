// Run with node scripts/tests/test_audio_visualizer_migration.cjs
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const config = fs.readFileSync(path.join(__dirname, "../../modules/common/Config.qml"), "utf8");
const migration = config.match(/function migrateRaw\(raw\) \{[\s\S]*?\n    \}/)[0];
const migrate = vm.runInNewContext(`(${migration})`, { root: { currentConfigVersion: 36 } });

for (const [style, variant] of [["neural", "bars"], ["neuralWave", "wave"], ["neuralDots", "dots"]]) {
    const raw = {
        configVersion: 35,
        bar: { styles: { audioVisualizer: style }, audioVisualizer: { length: 172, sensitivity: 90, hideWhenIdle: true } }
    };
    assert.equal(migrate(raw), true);
    assert.equal(raw.bar.styles.audioVisualizer, "neural");
    const options = raw.bar.audioVisualizer;
    assert.equal(options.neuralVariant ?? "bars", variant);
    assert.equal(options.lengthPx, 172);
    assert.equal("length" in options, false);
    assert.equal(options.sensitivity, 90);
    assert.equal(options.hideWhenIdle, true);
    assert.equal(migrate(raw), false);
}

const sparse = { configVersion: 35, bar: { styles: { audioVisualizer: "neuralDots" } } };
migrate(sparse);
assert.equal(sparse.bar.audioVisualizer.neuralVariant, "dots");

const noWidget = { configVersion: 35, bar: { layouts: { left: [] } } };
migrate(noWidget);
assert.deepEqual(noWidget.bar, { layouts: { left: [] } });
