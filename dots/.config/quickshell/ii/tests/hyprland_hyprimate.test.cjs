const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { execFileSync } = require('node:child_process');
const { test } = require('node:test');

const root = path.resolve(__dirname, '..');
const context = vm.createContext({});
vm.runInContext(
    fs.readFileSync(path.join(root, 'modules/common/HyprlandHyprimate.js'), 'utf8').replace(/^\.pragma library\s*/, ''),
    context,
);

function evaluateLua(hyprimate, pluginMode = 'registered') {
    const script = context.buildScript(hyprimate);
    const result = execFileSync('lua', ['-e', `
        local mode = ${JSON.stringify(pluginMode === true ? 'registered' : pluginMode === false ? 'throws' : pluginMode)}
        local wobble = nil
        local captured = nil
        hl = {
            get_config = function(k)
                if mode == 'throws' then error('unknown config key: ' .. k) end
                if mode == 'nil' then return nil end
                return true
            end,
            config = function(t)
                if t.decoration and t.decoration.wobble then
                    wobble = t.decoration.wobble.enabled
                end
                if t.plugin and t.plugin.hyprimate then
                    captured = t.plugin.hyprimate
                end
            end
        }
        assert(load(io.read('*a')))()
        print('wobble=' .. tostring(wobble))
        if captured then
            print('win_enabled=' .. tostring(captured.window.enabled))
            print('win_style=' .. tostring(captured.window.style))
            print('open_enabled=' .. tostring(captured.window.open.enabled))
            print('close_enabled=' .. tostring(captured.window.close.enabled))
            print('move_enabled=' .. tostring(captured.window.movement.enabled))
            print('ws_move=' .. tostring(captured.window.movement.workspace_movement))
            print('swarm_open_ms=' .. tostring(captured.window.open.options.swarm.duration))
            print('swarm_close_ms=' .. tostring(captured.window.close.options.swarm.duration))
            print('cloth_open_ms=' .. tostring(captured.window.open.options.cloth.duration))
            print('cloth_close_ms=' .. tostring(captured.window.close.options.cloth.duration))
            print('burn_open_ms=' .. tostring(captured.window.open.options.burn.duration))
            print('burn_close_ms=' .. tostring(captured.window.close.options.burn.duration))
            print('burn_variation=' .. tostring(captured.window.options.burn.variation))
            print('swarm_sprite=' .. tostring(captured.window.options.swarm.sprite))
            print('swarm_count=' .. tostring(captured.window.options.swarm.count))
            print('ws_enabled=' .. tostring(captured.workspace.enabled))
            print('ws_style=' .. tostring(captured.workspace.style))
            print('planet_layout=' .. tostring(captured.workspace.options.planet_hop.planet_layout))
            print('planet_window=' .. tostring(captured.workspace.options.planet_hop.window_mode))
            print('cube_tilt=' .. tostring(captured.workspace.options.cube.solid.cube_tilt))
        end
    `], { input: script, encoding: 'utf8' });

    return Object.fromEntries(result.trim().split('\n').map(line => {
        const idx = line.indexOf('=');
        const key = line.slice(0, idx);
        const val = line.slice(idx + 1);
        if (val === 'true') return [key, true];
        if (val === 'false') return [key, false];
        if (!Number.isNaN(Number(val)) && val !== '') return [key, Number(val)];
        return [key, val];
    }));
}

test('default configuration is opt-in disabled with snappy swarm defaults', () => {
    const out = evaluateLua(undefined, true);
    assert.equal(out.wobble, false);
    assert.equal(out.win_enabled, false);
    assert.equal(out.win_style, 'swarm');
    assert.equal(out.open_enabled, true);
    assert.equal(out.close_enabled, true);
    assert.equal(out.move_enabled, false);
    assert.equal(out.ws_move, false);
    assert.equal(out.swarm_open_ms, 450);
    assert.equal(out.swarm_close_ms, 450);
    assert.equal(out.cloth_open_ms, 900);
    assert.equal(out.cloth_close_ms, 900);
    assert.equal(out.burn_open_ms, 750);
    assert.equal(out.burn_close_ms, 1050);
    assert.equal(out.burn_variation, 0.85);
    assert.equal(out.swarm_sprite, 'spider');
    assert.equal(out.swarm_count, 250);
    assert.equal(out.ws_enabled, false);
    assert.equal(out.ws_style, 'rotation');
    assert.equal(out.planet_layout, 'focused');
    assert.equal(out.planet_window, 'surface');
});

test('explicit opt-in enables open/close only and keeps movement/workspace off', () => {
    const out = evaluateLua({ enable: true }, true);
    assert.equal(out.wobble, false);
    assert.equal(out.win_enabled, true);
    assert.equal(out.win_style, 'swarm');
    assert.equal(out.open_enabled, true);
    assert.equal(out.close_enabled, true);
    assert.equal(out.move_enabled, false);
    assert.equal(out.ws_move, false);
});

test('guarded script does not fail or disable wobble when hyprimate plugin is not loaded', () => {
    for (const mode of ['throws', 'nil']) {
        const out = evaluateLua({ enable: true, windowStyle: 'cloth', workspaceStyle: 'cube' }, mode);
        assert.equal(out.wobble, 'nil');
        assert.equal(out.win_style, undefined);
    }
});

test('experimental WIP styles are gated behind showExperimental', () => {
    const gated = evaluateLua({ enable: true, windowStyle: 'burn', workspaceStyle: 'planet_hop', showExperimental: false }, true);
    assert.equal(gated.win_style, 'swarm');
    assert.equal(gated.ws_style, 'rotation');

    const gatedLava = evaluateLua({ enable: true, workspaceStyle: 'lava' }, true);
    assert.equal(gatedLava.ws_style, 'rotation');

    const unlocked = evaluateLua({ enable: true, windowStyle: 'burn', workspaceStyle: 'lava', showExperimental: true }, true);
    assert.equal(unlocked.win_style, 'burn');
    assert.equal(unlocked.ws_style, 'lava');
});

test('quoteLua safely escapes newlines, carriage returns, tabs, quotes, and control characters', () => {
    const sample = 'line1\nline2\r\n\t"quoted"\\slash\x00\x01\x1f\x7f0';
    const literal = context.quoteLua(sample);
    assert.ok(!/[\r\n\t\x00-\x1f\x7f]/.test(literal), 'encoded Lua string must not contain raw control chars');
    const decoded = execFileSync('lua', ['-e', 'io.write(assert(load("return " .. io.read("*a")))())'], {
        input: literal,
        encoding: 'utf8',
    });
    assert.equal(decoded, sample);
});

test('invalid inputs are clamped and sanitized against Lua injection', () => {
    const out = evaluateLua({
        enable: true,
        showExperimental: true,
        windowStyle: 'bad"); os.exit(1)',
        swarmSprite: 'cat"); os.exit(1)',
        swarmOpenDuration: 10,
        clothOpenDuration: 10,
        clothCloseDuration: 99999,
        burnOpenDuration: 10,
        burnCloseDuration: 99999,
        burnVariation: 2,
        swarmCount: 9999,
        cubeTilt: -99,
        planetLayout: 'focused',
        planetWindowMode: 'floating',
    }, true);
    assert.equal(out.win_style, 'swarm');
    assert.equal(out.swarm_sprite, 'spider');
    assert.equal(out.swarm_open_ms, 150);
    assert.equal(out.cloth_open_ms, 150);
    assert.equal(out.cloth_close_ms, 3000);
    assert.equal(out.burn_open_ms, 150);
    assert.equal(out.burn_close_ms, 3000);
    assert.equal(out.burn_variation, 1);
    assert.equal(out.swarm_count, 400);
    assert.equal(out.cube_tilt, -20);
    assert.equal(out.planet_window, 'surface');
});

test('all window and workspace styles emit valid Lua when experimental styles are enabled', () => {
    for (const windowStyle of ['liquid', 'paper', 'cloth', 'swarm', 'bubble', 'smoke', 'burn', 'construction']) {
        for (const workspaceStyle of ['rotation', 'planet_hop', 'cube', 'lava']) {
            const out = evaluateLua({ enable: true, showExperimental: true, windowStyle, workspaceStyle }, true);
            assert.equal(out.win_style, windowStyle);
            assert.equal(out.ws_style, workspaceStyle);
        }
    }
});
