const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../apps/texteditor/logic/TeFind.js'), 'utf8');
const Find = vm.runInThisContext(`(() => {
    ${source.replace(/^\.pragma library/, '')}
    return { MAX_MATCHES, findMatches, replaceMatchEdit, replaceAllEdit, fuzzyScore };
})()`);

function applyEdit(text, edit) {
    return text.slice(0, edit.from) + edit.insert + text.slice(edit.to);
}

test('findMatches supports plain, caseSensitive, wholeWord, Unicode, and invalid regex', () => {
    const text = 'Café cafe CAFÉ cafézinho';
    assert.equal(Find.findMatches(text, 'café', {}).matches.length, 3);
    assert.equal(Find.findMatches(text, 'café', { caseSensitive: true }).matches.length, 1);
    assert.equal(Find.findMatches('cat scatter cat', 'cat', { wholeWord: true }).matches.length, 2);

    const bad = Find.findMatches('hello', '[unclosed', { regex: true });
    assert.ok(bad.error.length > 0);
    assert.equal(bad.matches.length, 0);
});

test('findMatches caps at 10,000 matches and sets truncated', () => {
    const big = 'a'.repeat(10050);
    const res = Find.findMatches(big, 'a', {});
    assert.equal(res.matches.length, Find.MAX_MATCHES);
    assert.equal(res.truncated, true);
});

test('replaceMatchEdit and replaceAllEdit support regex capture groups $1', () => {
    const src = 'foo=1, bar=2';
    const e1 = Find.replaceMatchEdit(src, '(\\w+)=(\\d+)', '$2:$1', { regex: true }, 0);
    assert.equal(applyEdit(src, e1), '1:foo, bar=2');

    const eAll = Find.replaceAllEdit(src, '(\\w+)=(\\d+)', '$2:$1', { regex: true });
    assert.equal(eAll.count, 2);
    assert.equal(applyEdit(src, eAll), '1:foo, 2:bar');
});

test('fuzzyScore matches subsequences and rejects non-matches', () => {
    assert.ok(Find.fuzzyScore('rmd', 'roadmap.md') > 0);
    assert.equal(Find.fuzzyScore('xyz', 'roadmap.md'), -1);
});
