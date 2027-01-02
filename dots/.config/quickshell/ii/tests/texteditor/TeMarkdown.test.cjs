const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../apps/texteditor/logic/TeMarkdown.js'), 'utf8');
const MD = vm.runInThisContext(`(() => {
    ${source.replace(/^\.pragma library/, '')}
    return {
        parseBlocks,
        outline,
        activeHeadingForLine,
        blockIndexForLine,
        computeTableColumnWidths,
        formatTableCellMarkdown
    };
})()`);

test('parseBlocks parses every block type with exact line ranges', () => {
    const doc = [
        '# Title',                   // 0
        '',                          // 1
        'First paragraph line 1',    // 2
        'First paragraph line 2',    // 3
        '',                          // 4
        '- [ ] Open task',           // 5
        '- [x] Done task',           // 6
        '',                          // 7
        '- Bullet 1',                // 8
        '  - Nested bullet',         // 9
        '',                          // 10
        '> Quoted line 1',           // 11
        '> Quoted line 2',           // 12
        '',                          // 13
        '```js',                     // 14
        'const x = 1;',              // 15
        '```',                       // 16
        '',                          // 17
        '| A | B |',                 // 18
        '| --- | --- |',             // 19
        '| 1 | 2 |',                 // 20
        '',                          // 21
        '![alt text](img/pic.png)',  // 22
        '',                          // 23
        '---',                       // 24
        '',                          // 25
        '$$',                        // 26
        'a^2 + b^2 = c^2',           // 27
        '$$'                         // 28
    ].join('\n');

    const blocks = MD.parseBlocks(doc);
    assert.equal(blocks.length, 11);

    assert.equal(blocks[0].type, 'heading');
    assert.equal(blocks[0].level, 1);
    assert.equal(blocks[0].text, 'Title');
    assert.equal(blocks[0].startLine, 0);
    assert.equal(blocks[0].endLine, 0);

    assert.equal(blocks[1].type, 'paragraph');
    assert.equal(blocks[1].startLine, 2);
    assert.equal(blocks[1].endLine, 3);

    assert.equal(blocks[2].type, 'task');
    assert.equal(blocks[2].checked, false);
    assert.equal(blocks[2].startLine, 5);

    assert.equal(blocks[3].type, 'task');
    assert.equal(blocks[3].checked, true);
    assert.equal(blocks[3].startLine, 6);

    assert.equal(blocks[4].type, 'list');
    assert.equal(blocks[4].items.length, 2);
    assert.equal(blocks[4].items[1].indent, 1);
    assert.equal(blocks[4].startLine, 8);
    assert.equal(blocks[4].endLine, 9);

    assert.equal(blocks[5].type, 'quote');
    assert.equal(blocks[5].startLine, 11);
    assert.equal(blocks[5].endLine, 12);

    assert.equal(blocks[6].type, 'code');
    assert.equal(blocks[6].lang, 'js');
    assert.equal(blocks[6].text, 'const x = 1;');
    assert.equal(blocks[6].startLine, 14);
    assert.equal(blocks[6].endLine, 16);

    assert.equal(blocks[7].type, 'table');
    assert.deepEqual(blocks[7].headers, ['A', 'B']);
    assert.deepEqual(blocks[7].rows, [['1', '2']]);
    assert.equal(blocks[7].startLine, 18);
    assert.equal(blocks[7].endLine, 20);

    assert.equal(blocks[8].type, 'image');
    assert.equal(blocks[8].alt, 'alt text');
    assert.equal(blocks[8].src, 'img/pic.png');
    assert.equal(blocks[8].startLine, 22);

    assert.equal(blocks[9].type, 'divider');
    assert.equal(blocks[9].startLine, 24);

    assert.equal(blocks[10].type, 'math');
    assert.equal(blocks[10].startLine, 26);
    assert.equal(blocks[10].endLine, 28);
});

test('outline skips headings inside fenced code blocks and activeHeadingForLine tracks cursor', () => {
    const doc = [
        '# Intro',
        '```bash',
        '# Not a heading',
        '```',
        '## Details',
        'body',
        '### Sub'
    ].join('\n');

    const headings = MD.outline(doc);
    assert.equal(headings.length, 3);
    assert.equal(headings[0].title, 'Intro');
    assert.equal(headings[1].title, 'Details');
    assert.equal(headings[2].title, 'Sub');

    assert.equal(MD.activeHeadingForLine(headings, 0).title, 'Intro');
    assert.equal(MD.activeHeadingForLine(headings, 5).title, 'Details');
    assert.equal(MD.activeHeadingForLine(headings, 6).title, 'Sub');
});

test('tables parse column alignments, compute synchronized widths, and linkify bare URLs', () => {
    const doc = [
        '| Data | Vaga | Empresa | Detalhes | Link |',
        '| :--- | :---: | ---: | --- | --- |',
        '| 29-30/12/2026 | Estágio em Dev | Golden RH | 100% remoto; bolsa R$ 1.700 | https://example.com/job/123 |',
        '| 23/12/2026 | Dados | Águia | SQL, Python, `https://code.local` | [Ver vaga](https://example.com/2) |'
    ].join('\n');

    const blocks = MD.parseBlocks(doc);
    assert.equal(blocks.length, 1);
    assert.equal(blocks[0].type, 'table');
    assert.deepEqual(blocks[0].alignments, ['left', 'center', 'right', 'left', 'left']);

    const wide = MD.computeTableColumnWidths(blocks[0].headers, blocks[0].rows, 1400, 12);
    assert.equal(wide.length, 5);
    assert.equal(wide.reduce((a, b) => a + b, 0), 1400);
    assert.ok(wide[3] > wide[0], 'longer details column should be wider than date column');

    const narrow = MD.computeTableColumnWidths(blocks[0].headers, blocks[0].rows, 360, 12);
    assert.equal(narrow.length, 5);
    assert.ok(narrow.every(w => w >= 84), 'every column keeps a readable minimum width when scrolling');

    assert.equal(
        MD.formatTableCellMarkdown('https://example.com/job/123'),
        '<https://example.com/job/123>'
    );
    assert.equal(
        MD.formatTableCellMarkdown('[Ver vaga](https://example.com/2)'),
        '[Ver vaga](https://example.com/2)'
    );
    assert.equal(
        MD.formatTableCellMarkdown('code `https://code.local` and https://a.dev/x.'),
        'code `https://code.local` and <https://a.dev/x>.'
    );
});
