// What a file held over the dock is on: node scripts/tests/test_dock_file_drop.cjs
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const source = fs.readFileSync(path.join(__dirname, "../../modules/ii/dock/DockFileDrop.js"), "utf8").replace(".pragma library", "");
const at = new Function(source + "; return at;")();

const app = (start, opens = true) => ({ start, end: start + 50, opens });
const dock = [app(10), app(64), app(118, false), app(172)];

// A sweep over the icons is on an app nearly all the way, and only changes when it crosses.
assert.deepEqual(at(35, dock, 50), { over: 0, seam: -1 });
assert.deepEqual(at(89, dock, 50), { over: 1, seam: -1 });
// Near an icon's side it is still that icon's, and a seam to rest on.
assert.deepEqual(at(58, dock, 50), { over: 0, seam: 1 });
assert.deepEqual(at(66, dock, 50), { over: 1, seam: 1 });
assert.deepEqual(at(62, dock, 50), { over: -1, seam: 1 });
// Something that opens nothing takes nothing.
assert.deepEqual(at(143, dock, 50), { over: -1, seam: -1 });
// Past either end, and around an item that is leaving.
assert.deepEqual(at(2, dock, 50), { over: -1, seam: 0 });
assert.deepEqual(at(400, dock, 50), { over: -1, seam: 4 });
assert.deepEqual(at(89, [app(10), null, app(64)], 50), { over: 2, seam: -1 });
// A wide widget keeps an icon-sized seam.
assert.deepEqual(at(30, [{ start: 0, end: 300, opens: false }], 50), { over: -1, seam: -1 });
console.log("dock file drop: ok");
