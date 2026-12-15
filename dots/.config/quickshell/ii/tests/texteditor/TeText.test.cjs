const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

function loadLib(relPath, exportsList) {
    const source = fs.readFileSync(path.join(__dirname, '../../apps/texteditor/logic', relPath), 'utf8');
    return vm.runInThisContext(`(() => {
        ${source.replace(/^\.pragma library/, '')}
        return { ${exportsList.join(', ')} };
    })()`);
}

const TeText = loadLib('TeText.js', [
    'LARGE_FILE_BYTES', 'MAX_FILE_BYTES',
    'inspectLoadedContent', 'detectEol', 'encodeForSave',
    'countWords', 'buildLineIndex', 'lineColForOffset', 'offsetForLine',
    'formatLabelForPath', 'isMarkdownPath', 'baseName', 'dirName', 'displayFolder'
]);

test('TeText detects binary files containing NUL in first 8 KB', () => {
    const res = TeText.inspectLoadedContent('hello\u0000world', 11, 'lf');
    assert.equal(res.ok, false);
    assert.equal(res.errorCode, 'binary');
});

test('TeText rejects files larger than 20 MB', () => {
    const res = TeText.inspectLoadedContent('abc', TeText.MAX_FILE_BYTES + 1, 'lf');
    assert.equal(res.ok, false);
    assert.equal(res.errorCode, 'too_large');
});

test('TeText marks non-UTF8 replacement char as read-only', () => {
    const res = TeText.inspectLoadedContent('valid \uFFFD invalid', 15, 'lf');
    assert.equal(res.ok, true);
    assert.equal(res.readOnly, true);
    assert.equal(res.warningCode, 'not_utf8');
});

test('TeText marks > 2 MB files as largeFile', () => {
    const res = TeText.inspectLoadedContent('hello\nworld', TeText.LARGE_FILE_BYTES + 10, 'lf');
    assert.equal(res.ok, true);
    assert.equal(res.largeFile, true);
    assert.equal(res.warningCode, 'large_file');
});

test('TeText preserves CRLF and BOM on round-trip', () => {
    const raw = '\uFEFFline 1\r\nline 2\r\nline 3';
    const loaded = TeText.inspectLoadedContent(raw, raw.length, 'lf');
    assert.equal(loaded.ok, true);
    assert.equal(loaded.bom, true);
    assert.equal(loaded.eol, 'crlf');
    assert.equal(loaded.text, 'line 1\nline 2\nline 3');

    const encoded = TeText.encodeForSave(loaded.text, loaded.eol, loaded.bom);
    assert.equal(encoded, raw);
});

test('TeText handles 0-byte file with default EOL preference', () => {
    const loaded = TeText.inspectLoadedContent('', 0, 'crlf');
    assert.equal(loaded.ok, true);
    assert.equal(loaded.eol, 'crlf');
    assert.equal(loaded.text, '');
});

test('TeText line index and binary search compute 1-based line and column', () => {
    const text = 'abc\ndefg\nhi';
    const starts = TeText.buildLineIndex(text);
    assert.deepEqual(starts, [0, 4, 9]);
    assert.deepEqual(TeText.lineColForOffset(starts, 0), { line: 1, column: 1 });
    assert.deepEqual(TeText.lineColForOffset(starts, 3), { line: 1, column: 4 });
    assert.deepEqual(TeText.lineColForOffset(starts, 4), { line: 2, column: 1 });
    assert.deepEqual(TeText.lineColForOffset(starts, 6), { line: 2, column: 3 });
    assert.deepEqual(TeText.lineColForOffset(starts, 11), { line: 3, column: 3 });
    assert.equal(TeText.offsetForLine(starts, 2), 4);
});

test('TeText counts words accurately', () => {
    assert.equal(TeText.countWords(''), 0);
    assert.equal(TeText.countWords('   \n\t  '), 0);
    assert.equal(TeText.countWords('# Hello world\n\nThis is — 4 words!'), 8);
});

test('TeText path helpers work', () => {
    assert.equal(TeText.baseName('/home/pedro/Docs/readme.md'), 'readme.md');
    assert.equal(TeText.dirName('/home/pedro/Docs/readme.md'), '/home/pedro/Docs');
    assert.equal(TeText.displayFolder('/home/pedro/Docs/readme.md', '/home/pedro'), '~/Docs');
    assert.equal(TeText.formatLabelForPath('roadmap.md'), 'Markdown');
    assert.equal(TeText.formatLabelForPath('notes.txt'), 'Plain text');
});
