// Run with node scripts/tests/test_clipboard_kinds.cjs
//
// What the clipboard bubble makes of a copied entry (core/ClipboardKinds.js).
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');

const file = path.resolve(__dirname, '../../modules/ii/dynamicIsland/core/ClipboardKinds.js');
const K = vm.createContext({ Math });
vm.runInContext(fs.readFileSync(file, 'utf8').replace(/^\.pragma library\s*/, ''), K);
const pick = (about, ...keys) => keys.map(key => about[key]);

const tests = {
    'a link is its site, without credentials or www'() {
        assert.deepEqual(pick(K.describe('7\thttps://www.github.com/a?b=1', 'url', false), 'kind', 'preview', 'id'), ['link', 'github.com', '7']);
        assert.equal(K.hostOf('https://bank.example@evil.test/x'), 'evil.test');
    },
    'an image is its size, and keeps its format'() {
        assert.deepEqual(pick(K.describe('8\t[[ binary data 1 MiB png 1920x1080 ]]', '', true), 'kind', 'preview', 'extension'), ['image', '1920 × 1080', 'png']);
    },
    'a file is its name'() {
        assert.equal(K.describe('9\t~/docs/report.pdf', 'filepath', false).preview, 'report.pdf');
        assert.equal(K.describe('9\t/', 'filepath', false).preview, '/');
    },
    'css alpha comes last, Qt alpha first'() {
        assert.equal(K.qtColor('#abc'), '#aabbcc');
        assert.equal(K.qtColor('#ff572280'), '#80ff5722');
    },
    'anything else is text, on one line'() {
        assert.deepEqual(pick(K.describe('3\ta\n  b', 'multiline', false), 'kind', 'preview'), ['text', 'a b']);
        assert.equal(K.describe('', '', false).kind, 'text');
    },
    'a colour in the notations people paste'() {
        assert.deepEqual(Array.from(K.notations(1, 0, 0, 1), n => n.value), ['rgb(255 0 0)', 'hsl(0 100% 50%)', 'oklch(62.8% 0.258 29.2)']);
        assert.equal(K.notations(1, 1, 1, 0.5)[0].value, 'rgb(255 255 255 / 50%)');
    }
};
for (const [name, run] of Object.entries(tests)) {
    run();
    console.log('ok   ' + name);
}
