const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../apps/texteditor/logic/TeToolbarTiers.js'), 'utf8');
const Tiers = vm.runInThisContext(`(() => {
    ${source.replace(/^\.pragma library/, '')}
    return { computeTier, effectiveModeForTier };
})()`);

test('Wide tier (>= 1280) shows everything', () => {
    const t = Tiers.computeTier(1540, 'iconsAndLabels');
    assert.equal(t.tier, 'wide');
    assert.equal(t.twoRows, false);
    assert.equal(t.allowSplit, true);
    assert.equal(t.showPrimaryFormat, true);
    assert.equal(t.showSecondaryFormat, true);
    assert.equal(t.showSettingsInBar, true);
    assert.equal(t.segmentedIconsOnly, false);
    assert.equal(t.saveIconsOnly, false);
    assert.equal(t.showFolderInPill, true);
    assert.equal(t.showHeadingInPill, true);
    assert.deepEqual(t.overflowFormatIds, []);
});

test('Wide tier with iconsOnly preference forces segmented iconsOnly', () => {
    const t = Tiers.computeTier(1540, 'iconsOnly');
    assert.equal(t.tier, 'wide');
    assert.equal(t.segmentedIconsOnly, true);
});

test('Medium tier (1000..1279) collapses secondary formatting and segmented labels', () => {
    const t = Tiers.computeTier(1100, 'iconsAndLabels');
    assert.equal(t.tier, 'medium');
    assert.equal(t.showPrimaryFormat, true);
    assert.equal(t.showSecondaryFormat, false);
    assert.equal(t.segmentedIconsOnly, true);
    assert.equal(t.showSettingsInBar, true);
    assert.deepEqual(t.overflowFormatIds, ['code', 'bullet', 'checklist']);
});

test('Narrow tier (700..999) collapses all formatting, Settings, pill metadata, Save label', () => {
    const t = Tiers.computeTier(760, 'iconsAndLabels');
    assert.equal(t.tier, 'narrow');
    assert.equal(t.showPrimaryFormat, false);
    assert.equal(t.showSecondaryFormat, false);
    assert.equal(t.showSettingsInBar, false);
    assert.equal(t.showSettingsInMore, true);
    assert.equal(t.saveIconsOnly, true);
    assert.equal(t.showFolderInPill, false);
    assert.equal(t.showHeadingInPill, false);
    assert.equal(t.allowSplit, true);
    assert.deepEqual(t.overflowFormatIds, ['heading', 'bold', 'italic', 'link', 'code', 'bullet', 'checklist']);
});

test('Compact tier (< 700) uses two rows and removes Split mode', () => {
    const t = Tiers.computeTier(520, 'iconsAndLabels');
    assert.equal(t.tier, 'compact');
    assert.equal(t.twoRows, true);
    assert.equal(t.allowSplit, false);
    assert.equal(Tiers.effectiveModeForTier('split', t), 'write');
    assert.equal(Tiers.effectiveModeForTier('read', t), 'read');
});

test('Missing view mode defaults to Write even when Split is available', () => {
    const tier = Tiers.computeTier(1400, 'iconsAndLabels');
    assert.equal(Tiers.effectiveModeForTier(undefined, tier), 'write');
    assert.equal(Tiers.effectiveModeForTier('split', tier), 'split');
});
