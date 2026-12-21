const test = require("node:test");
const assert = require("node:assert/strict");
const cl = {};
require("node:vm").runInNewContext(
  require("node:fs")
    .readFileSync(
      require.resolve("../apps/calculator/logic/CalculatorLogic.js"),
      "utf8",
    )
    .replace(".pragma library", ""),
  cl,
);
const fmt = (v) => cl.formatNumber(v, "auto", "en");
for (const [s, expected] of Object.entries({
  "128×4": "512",
  "sin(30)": "0.5",
  "2^10": "1,024",
  "5÷0": "div0",
  "−3×(2+1)": "−9",
  "5!": "120",
  "√(2)^2": "2",
  "2π": "6.28318530718",
  "(1920−1540)÷2": "190",
  "2^3^2": "512",
  "−2^2": "−4",
  "5√(4)": "10",
  "2sin(30)": "1",
  "3(4)": "12",
  "(1+2)(3)": "9",
  "171!": "domain",
  "ln(0)": "domain",
  "√(−1)": "domain",
  "10^400": "overflow",
  "sin(180)": "0",
  "tan(45)": "1",
  "5+": "syntax",
  "50%": "0.5",
})) {
  test(s, () => {
    const r = cl.solve(s, "deg");
    assert.equal(r.error || fmt(r.value), expected);
  });
}
test("editing", () => {
  assert.equal(cl.solve("sin(30", "deg").expr, "sin(30)");
  assert.equal(cl.solve("sin(30", "deg").value, 0.5);
  assert.equal(cl.edit("5+", "×"), "5×");
  assert.equal(cl.edit("5×", "-"), "5×−");
  assert.equal(cl.edit("5.", ".", ""), "5.");
  assert.equal(cl.edit("sin(", "⌫"), "");
  assert.equal(cl.edit("4", "2", true), "2");
  assert.equal(cl.edit("4", "+", true), "4+");
  assert.equal(cl.input("-5", "⌫"), "0");
  assert.equal(cl.sanitize("1.234,56", "pt"), "1234.56");
  assert.equal(cl.evaluate("sin(π/2)", false), 1);
});
test("formats", () => {
  assert.equal(cl.formatNumber(1832.9, 2, "pt"), "1.832,90");
  assert.equal(cl.formatNumber(-1832.9, 4, "sp"), "−1 832,9000");
  assert.equal(fmt(1.5e20), "1.5×10^20");
  assert.equal(fmt(1e-7), "0.0000001");
});
test("units", () => {
  for (const [cat, v, a, b, out] of [
    [0, 1, 0, 6, 3.28084],
    [2, 36.6, 0, 1, 97.88],
    [2, 0, 2, 0, -273.15],
    [3, 1, 3, 7, 0.931323],
  ])
    assert.ok(
      Math.abs(cl.convertVal(cl.categories[cat], v, a, b) - out) < 1e-6,
    );
});
test("state and history", () => {
  const h = Array.from({ length: 205 }, (_, i) => ({
    id: 205 - i,
    expr: "2+2",
    value: 4,
    ts: i,
    pinned: i === 204,
  }));
  const data = cl.restore(
    JSON.stringify({
      version: 1,
      history: h,
      lastUnits: { 0: [2, 2] },
      settings: { angle: 3 },
    }),
  );
  assert.equal(data.history.length, 201);
  assert.equal(data.history[200].id, 1);
  assert.equal(
    cl.grouped(data.history, "4", data.settings, 100)[0].entry.id,
    1,
  );
  assert.equal(data.lastUnits[0][1], 6);
  assert.equal(data.settings.angle, "deg");
  assert.equal(cl.restore("{x").lastMode, "basic");
});
test("continue a negative result as a single operand", () => {
  assert.equal(cl.solve(cl.edit("−3", "^2", true), "deg").value, 9);
  assert.equal(cl.solve("−3^2", "deg").value, -9);
});
test("small values retain significant digits", () => {
  assert.equal(fmt(-1.234567891239e-9), "−0.00000000123456789124");
  assert.equal(fmt(1e-10), "1×10^−10");
});
test("invalid records, pins and session-only history", () => {
  const h = { id: 9, expr: "4+1", value: 5, pinned: true, ts: 0 };
  const data = {
    version: 1,
    history: [null, h, h, { ...h, id: 10, value: "bad" }],
    settings: { launchMode: "sci" },
  };
  assert.equal(cl.restore(JSON.stringify(data)).history.length, 1);
  data.settings.keepHistory = false;
  assert.equal(cl.restore(JSON.stringify(data)).history.length, 0);
  assert.equal(cl.restore(JSON.stringify(data)).lastMode, "sci");
});
test("all categories round trip and converter input is limited", () => {
  for (const c of cl.categories)
    for (let i = 1; i < c.u.length; i++)
      assert.ok(
        Math.abs(cl.convertVal(c, cl.convertVal(c, 42, 0, i), i, 0) - 42) <
          1e-8,
      );
  assert.equal(cl.input("12345678901234", "5"), "12345678901234");
  assert.equal(cl.input("1.", "."), "1.");
});
