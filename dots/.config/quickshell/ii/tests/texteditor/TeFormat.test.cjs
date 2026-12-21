const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../apps/texteditor/logic/TeFormat.js'), 'utf8');
const Fmt = vm.runInThisContext(`(() => {
    ${source.replace(/^\.pragma library/, '')}
    return {
        toggleBold, toggleItalic, toggleStrike, toggleCode,
        insertLink, cycleHeading, toggleBulletList, toggleChecklist,
        toggleQuote, insertDivider, insertTable, insertImage, insertMath,
        toggleTaskAtLine, continueListOnEnter, indentListLine, autoPairEdit
    };
})()`);

function applyEdit(text, edit) {
    assert.ok(edit, 'expected non-null edit');
    return text.slice(0, edit.from) + edit.insert + text.slice(edit.to);
}

test('toggleBold wraps and unwraps selection', () => {
    const e1 = Fmt.toggleBold('hello world', 6, 11);
    const t1 = applyEdit('hello world', e1);
    assert.equal(t1, 'hello **world**');
    assert.equal(t1.slice(e1.selStart, e1.selEnd), 'world');

    const e2 = Fmt.toggleBold(t1, e1.selStart, e1.selEnd);
    const t2 = applyEdit(t1, e2);
    assert.equal(t2, 'hello world');
});

test('cycleHeading cycles none -> # -> ## -> ### -> none', () => {
    let text = 'Hello';
    let e = Fmt.cycleHeading(text, 2, 2);
    text = applyEdit(text, e);
    assert.equal(text, '# Hello');

    e = Fmt.cycleHeading(text, e.selStart, e.selEnd);
    text = applyEdit(text, e);
    assert.equal(text, '## Hello');

    e = Fmt.cycleHeading(text, e.selStart, e.selEnd);
    text = applyEdit(text, e);
    assert.equal(text, '### Hello');

    e = Fmt.cycleHeading(text, e.selStart, e.selEnd);
    text = applyEdit(text, e);
    assert.equal(text, 'Hello');
});

test('toggleTaskAtLine flips [ ] and [x]', () => {
    const src = '- [ ] Buy milk\n- [x] Ship app';
    const e1 = Fmt.toggleTaskAtLine(src, 0);
    const s1 = applyEdit(src, e1);
    assert.equal(s1, '- [x] Buy milk\n- [x] Ship app');

    const e2 = Fmt.toggleTaskAtLine(s1, 1);
    const s2 = applyEdit(s1, e2);
    assert.equal(s2, '- [x] Buy milk\n- [ ] Ship app');
});

test('continueListOnEnter continues bullets, tasks, and numbers, and exits on empty item', () => {
    const e1 = Fmt.continueListOnEnter('- first', 7);
    assert.equal(applyEdit('- first', e1), '- first\n- ');

    const e2 = Fmt.continueListOnEnter('1. first', 8);
    assert.equal(applyEdit('1. first', e2), '1. first\n2. ');

    const e3 = Fmt.continueListOnEnter('- [x] done', 10);
    assert.equal(applyEdit('- [x] done', e3), '- [x] done\n- [ ] ');

    const eEmpty = Fmt.continueListOnEnter('- ', 2);
    assert.equal(applyEdit('- ', eEmpty), '');
});

test('indentListLine indents and outdents list lines', () => {
    const eIn = Fmt.indentListLine('- item', 6, false);
    const indented = applyEdit('- item', eIn);
    assert.equal(indented, '  - item');

    const eOut = Fmt.indentListLine(indented, eIn.selStart, true);
    assert.equal(applyEdit(indented, eOut), '- item');
});

test('autoPairEdit wraps selection or inserts pair at cursor', () => {
    const e1 = Fmt.autoPairEdit('hello', 0, 5, '(');
    assert.equal(applyEdit('hello', e1), '(hello)');
    assert.equal(e1.selStart, 1);
    assert.equal(e1.selEnd, 6);

    const e2 = Fmt.autoPairEdit('hi ', 3, 3, '[');
    assert.equal(applyEdit('hi ', e2), 'hi []');
    assert.equal(e2.selStart, 4);
});
