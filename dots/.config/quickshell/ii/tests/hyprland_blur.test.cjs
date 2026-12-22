const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const {execFileSync} = require('node:child_process');
const {test} = require('node:test');
const root = path.resolve(__dirname, '..');
const context = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(root, 'modules/common/HyprlandBlur.js'), 'utf8').replace(/^\.pragma library\s*/, ''), context);

function evaluate(size, options, liquidGlass, hasIiPresets = false) {
    const script = context.buildScript(size, options, liquidGlass);
    // Parse the actual emitted Lua, without contacting the compositor.
    const result = execFileSync('lua', ['-e', `
        hl = {config = function(c)
            for k,v in pairs(c.decoration.blur) do print(k .. '=' .. tostring(v)) end
        end}
        if ${hasIiPresets} then
            function ii_set_liquid_glass_enabled(enabled)
                print('glass_enabled=' .. tostring(enabled))
            end
            function ii_set_liquid_glass_controls(frost, refraction, depth, dispersion, splay)
                print('frost=' .. frost)
                print('refraction=' .. refraction)
                print('depth=' .. depth)
                print('dispersion=' .. dispersion)
                print('splay=' .. splay)
            end
            function ii_set_liquid_glass_windows(classes)
                print('glass_windows=' .. table.concat(classes, ','))
            end
        end
        assert(load(io.read('*a')))()
    `], {input: script, encoding: 'utf8'});
    return Object.fromEntries(result.trim().split('\n').map(line => {
        const idx = line.indexOf('=');
        const key = line.slice(0, idx);
        const value = line.slice(idx + 1);
        if (key === 'glass_windows') return [key, value];
        return [key, value === 'true' ? true : value === 'false' ? false : Number(value)];
    }));
}

test('old presets without advanced blur options retain the II defaults', () => {
    const values = evaluate(17, undefined);
    assert.equal(values.size, 17);
    assert.equal(values.passes, 3);
    assert.equal(values.noise, 0.05);
    assert.equal(values.contrast, 0.89);
    assert.equal(values.brightness, 1);
    assert.equal(values.vibrancy_darkness, 0.2);
    assert.equal(values.input_methods_ignorealpha, 0.8);
    assert.equal(evaluate(0, {}).size, 0);
});

test('size and passes use integers, while color adjustments retain fine precision', () => {
    const values = evaluate(23.8, {passes: 4.3, noise: 0.137, contrast: 1.367, brightness: 1.728, vibrancy: 0.621, vibrancyDarkness: 0.456});
    assert.equal(values.size, 24);
    assert.equal(values.passes, 4);
    assert.equal(values.noise, 0.137);
    assert.equal(values.contrast, 1.367);
    assert.equal(values.brightness, 1.728);
    assert.equal(values.vibrancy, 0.621);
    assert.equal(values.vibrancy_darkness, 0.456);
});

test('invalid presets cannot emit out-of-range values or inject Lua', () => {
    const values = evaluate(-10, {passes: 100, noise: Infinity, contrast: -1, brightness: 20, vibrancy: NaN, vibrancyDarkness: '0 }); os.exit(1)', inputMethodsIgnoreAlpha: -5, popupsIgnoreAlpha: 8});
    assert.equal(values.size, 0);
    assert.equal(values.passes, 10);
    assert.equal(values.noise, 0.05);
    assert.equal(values.contrast, 0);
    assert.equal(values.brightness, 2);
    assert.equal(values.vibrancy, 0.2);
    assert.equal(values.vibrancy_darkness, 0.2);
    assert.equal(values.input_methods_ignorealpha, 0);
    assert.equal(values.popups_ignorealpha, 1);
    assert.equal(evaluate(1000, {}).size, 100);
});

test('reapplying appearance does not re-enable blur disabled by Game Mode', () => {
    assert.equal('enabled' in evaluate(10, {enabled: true}), false);
});

test('Liquid Glass values apply only to the ii integration, sanitize app classes, and keep zero valid', () => {
    const preferences = {enable: true, frost: 0, refraction: 1.25};
    const live = evaluate(10, {}, preferences, true);
    assert.equal(live.glass_enabled, true);
    assert.equal(live.frost, 0);
    assert.equal(live.refraction, 1.25);
    assert.equal(live.depth, 0.90);
    assert.equal(live.dispersion, 0.15);
    assert.equal(live.splay, 0.35);
    assert.equal(live.glass_windows, 'org.quickshell');
    assert.deepEqual(evaluate(10, {}, preferences), evaluate(10, {}));
    const invalid = evaluate(10, {}, {
        enable: false,
        frost: '0); os.exit(1)',
        refraction: 8,
        applyToShellApps: false,
        windowClasses: ['zen', 'kitty', 'ZEN', 'bad"); os.exit(1)', 'zen*', 'code']
    }, true);
    assert.equal(invalid.glass_enabled, false);
    assert.equal(invalid.frost, 0.25);
    assert.equal(invalid.refraction, 6);
    assert.equal(invalid.glass_windows, 'zen,kitty,zen*,code');
    const optics = evaluate(10, {}, {...preferences, depth: 3, dispersion: -1, splay: 0.25}, true);
    assert.equal(optics.depth, 1);
    assert.equal(optics.dispersion, 0);
    assert.equal(optics.splay, 0.25);
});

test('panel presets load from the shell only for an ii build whose config did not load them', () => {
    const run = (plugin, preloaded) => execFileSync('lua', ['-e', `
        hl = {config = function() end, plugin = ${plugin}}
        ${preloaded ? 'function ii_set_liquid_glass_enabled() end' : ''}
        dofile = function(path) io.write('load ', path, ';') end
        assert(load(io.read('*a')))()
    `], {input: context.buildScript(10, {}, {enable: true}, '/tmp/a "b"\\c/panels.lua'), encoding: 'utf8'});
    const ii = "{hyprglass = {ii_commit = function() io.write('commit') end}}";
    assert.equal(run(ii, false), 'load /tmp/a "b"\\c/panels.lua;commit');
    assert.equal(run(ii, true), '');
    assert.equal(run('{hyprglass = {}}', false), '');
    assert.equal(run('nil', false), '');
});

test('X-ray follows optimization availability without changing its saved preference', () => {
    const options = {xray: true, newOptimizations: false, ignoreOpacity: false, special: true, popups: true, inputMethods: false};
    const values = evaluate(10, options);
    assert.equal(values.xray, false);
    assert.equal(options.xray, true);
    assert.equal(values.ignore_opacity, false);
    assert.equal(values.special, true);
    assert.equal(values.popups, true);
    assert.equal(values.input_methods, false);
    options.newOptimizations = true;
    assert.equal(evaluate(10, options).xray, true);
});

test('blur keys have one settings owner, and every new label is translated', () => {
    const gui = fs.readFileSync(path.join(root, 'services/HyprlandGui.qml'), 'utf8');
    for (const key of Object.keys(evaluate(10, {})))
        assert.ok(gui.includes(`"decoration:blur:${key}": "windows"`), key);
    const page = fs.readFileSync(path.join(root, 'modules/settings/configs/WindowsConfig.qml'), 'utf8').split('title: Translation.tr("Gaps")')[0]
        + '\n' + fs.readFileSync(path.join(root, 'modules/settings/configs/windows/LiquidGlassSection.qml'), 'utf8')
        + '\n' + fs.readFileSync(path.join(root, 'modules/settings/configs/windows/LiquidGlassSetup.qml'), 'utf8');
    for (const lang of ['en_US', 'pt_BR']) {
        const translations = JSON.parse(fs.readFileSync(path.join(root, `translations/${lang}.json`), 'utf8'));
        for (const [, label] of page.matchAll(/Translation\.tr\("([^"]+)"\)/g))
            assert.ok(label in translations, `${lang}: ${label}`);
    }
});
