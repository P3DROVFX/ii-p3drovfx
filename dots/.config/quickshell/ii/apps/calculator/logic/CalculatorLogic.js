.pragma library
var categories = [
  {
    name: "Length",
    icon: "straighten",
    u: [
      ["Meter", "m", 1],
      ["Kilometer", "km", 1000],
      ["Centimeter", "cm", 0.01],
      ["Millimeter", "mm", 0.001],
      ["Mile", "mi", 1609.344],
      ["Yard", "yd", 0.9144],
      ["Foot", "ft", 0.3048],
      ["Inch", "in", 0.0254],
    ],
    from: 0,
    to: 6,
  },
  {
    name: "Mass",
    icon: "scale",
    u: [
      ["Kilogram", "kg", 1],
      ["Gram", "g", 0.001],
      ["Milligram", "mg", 1e-6],
      ["Tonne", "t", 1000],
      ["Pound", "lb", 0.45359237],
      ["Ounce", "oz", 0.028349523125],
    ],
    from: 0,
    to: 4,
  },
  {
    name: "Temperature",
    icon: "thermostat",
    u: [
      ["Celsius", "°C", "C"],
      ["Fahrenheit", "°F", "F"],
      ["Kelvin", "K", "K"],
    ],
    from: 0,
    to: 1,
  },
  {
    name: "Data",
    icon: "database",
    u: [
      ["Byte", "B", 1],
      ["Kilobyte", "KB", 1e3],
      ["Megabyte", "MB", 1e6],
      ["Gigabyte", "GB", 1e9],
      ["Terabyte", "TB", 1e12],
      ["Kibibyte", "KiB", 1024],
      ["Mebibyte", "MiB", 1048576],
      ["Gibibyte", "GiB", 1073741824],
      ["Bit", "bit", 0.125],
    ],
    from: 3,
    to: 7,
  },
  {
    name: "Time",
    icon: "schedule",
    u: [
      ["Second", "s", 1],
      ["Millisecond", "ms", 0.001],
      ["Minute", "min", 60],
      ["Hour", "h", 3600],
      ["Day", "d", 86400],
      ["Week", "wk", 604800],
    ],
    from: 3,
    to: 2,
  },
  {
    name: "Speed",
    icon: "speed",
    u: [
      ["Meter per second", "m/s", 1],
      ["Kilometer per hour", "km/h", 1 / 3.6],
      ["Mile per hour", "mph", 0.44704],
      ["Knot", "kn", 1852 / 3600],
    ],
    from: 1,
    to: 2,
  },
  {
    name: "Area",
    icon: "square_foot",
    u: [
      ["Square meter", "m²", 1],
      ["Square kilometer", "km²", 1e6],
      ["Hectare", "ha", 1e4],
      ["Square foot", "ft²", 0.09290304],
      ["Acre", "ac", 4046.8564224],
    ],
    from: 0,
    to: 3,
  },
  {
    name: "Volume",
    icon: "water_drop",
    u: [
      ["Liter", "L", 1],
      ["Milliliter", "mL", 0.001],
      ["Cubic meter", "m³", 1000],
      ["US gallon", "gal", 3.785411784],
      ["US cup", "cup", 0.2365882365],
    ],
    from: 0,
    to: 3,
  },
];
const FN = ["sin", "cos", "tan", "ln", "log", "√"];
function evaluate(src, deg) {
  src = normalize(src);
  const toks = [];
  let i = 0;
  while (i < src.length) {
    const c = src[i];
    if (/[0-9.]/.test(c)) {
      let j = i;
      while (j < src.length && /[0-9.]/.test(src[j])) j++;
      toks.push({ t: "n", v: Number(src.slice(i, j)) });
      i = j;
      continue;
    }
    const f = FN.find((x) => src.startsWith(x, i));
    if (f) {
      toks.push({ t: "f", v: f });
      i += f.length;
      continue;
    }
    toks.push({ t: c });
    i++;
  }
  let p = 0;
  const peek = () => toks[p];
  const starts = (k) =>
    k &&
    (k.t === "n" || k.t === "f" || k.t === "(" || k.t === "π" || k.t === "e");
  const trig = (fn, a) => {
    const r = fn(deg ? (a * Math.PI) / 180 : a);
    return Math.round(r * 1e12) / 1e12;
  };
  const fact = (n) => {
    if (n < 0 || n !== Math.floor(n) || n > 170) throw new Error("domain");
    let r = 1;
    for (let k = 2; k <= n; k++) r *= k;
    return r;
  };
  function expr() {
    let v = term();
    while (peek() && (peek().t === "+" || peek().t === "−")) {
      const o = toks[p++].t;
      const r = term();
      v = o === "+" ? v + r : v - r;
    }
    return v;
  }
  function term() {
    let v = fac();
    for (;;) {
      const k = peek();
      if (k && (k.t === "×" || k.t === "÷")) {
        p++;
        const r = fac();
        if (k.t === "÷" && r === 0) throw new Error("div0");
        v = k.t === "×" ? v * r : v / r;
      } else if (starts(k)) {
        v *= fac();
      } else return v;
    }
  }
  function fac() {
    if (peek() && peek().t === "−") {
      p++;
      return -fac();
    }
    const b = post();
    if (peek() && peek().t === "^") {
      p++;
      return Math.pow(b, fac());
    }
    return b;
  }
  function post() {
    let v = prim();
    for (;;) {
      const k = peek();
      if (k && k.t === "!") {
        p++;
        v = fact(v);
      } else if (k && k.t === "%") {
        p++;
        v = v / 100;
      } else return v;
    }
  }
  function prim() {
    const k = toks[p++];
    if (!k) throw new Error("syntax");
    if (k.t === "n") {
      if (isNaN(k.v)) throw new Error("syntax");
      if (!Number.isFinite(k.v)) throw new Error("overflow");
      return k.v;
    }
    if (k.t === "π") return Math.PI;
    if (k.t === "e") return Math.E;
    if (k.t === "(") {
      const v = expr();
      if (peek() && peek().t === ")") p++;
      return v;
    }
    if (k.t === "f") {
      const a = prim();
      if ((["ln", "log"].includes(k.v) && a <= 0) || (k.v === "√" && a < 0))
        throw new Error("domain");
      if (k.v === "sin") return trig(Math.sin, a);
      if (k.v === "cos") return trig(Math.cos, a);
      if (k.v === "tan") return trig(Math.tan, a);
      if (k.v === "ln") return Math.log(a);
      if (k.v === "log") return Math.log10(a);
      return Math.sqrt(a);
    }
    throw new Error("syntax");
  }
  const v = expr();
  if (isNaN(v)) throw new Error("domain");
  if (!isFinite(v)) throw new Error("overflow");
  if (p < toks.length) throw new Error("syntax");
  return v;
}
function fmtTyped(str, fmt) {
  const g = fmt === "en" ? "," : fmt === "pt" ? "." : " ",
    d = fmt === "en" ? "." : ",";
  const neg = str[0] === "-";
  let [a, b] = (neg ? str.slice(1) : str).split(".");
  a = a.replace(/\B(?=(\d{3})+(?!\d))/g, g);
  return (neg ? "−" : "") + a + (b !== undefined ? d + b : "");
}
function showExpr(s, fmt) {
  return fmt === "en" ? s : s.replace(/\./g, ",");
}
function sizeFor(text, max, min, room) {
  const n = String(text).length;
  return Math.max(
    min,
    Math.min(max, Math.round((max * room) / Math.max(room, n))),
  );
}
function convertVal(cat, v, from, to) {
  const a = cat.u[from][2],
    b = cat.u[to][2];
  if (typeof a === "number") return (v * a) / b;
  const c = a === "C" ? v : a === "F" ? ((v - 32) * 5) / 9 : v - 273.15;
  return b === "C" ? c : b === "F" ? (c * 9) / 5 + 32 : c + 273.15;
}
function normalize(s) {
  return s
    .replace(/\s/g, "")
    .replace(/[x*]/g, "×")
    .replace(/\//g, "÷")
    .replace(/-/g, "−")
    .replace(/,/g, ".");
}
function sanitize(text, fmt) {
  const sep =
    fmt === "en" ? /,(?=\d{3}(?:,|\.|\D|$))/g : /\.(?=\d{3}(?:\.|,|\D|$))/g;
  return (
    normalize(text.slice(0, 4096).replace(sep, "")).match(
      /sin\(|cos\(|tan\(|log\(|ln\(|√\(|[0-9.πe+−×÷^%!()]/g,
    ) || []
  ).join("");
}
function rawOf(v) {
  const s = String(v).replace(/-/g, "−");
  return s.includes("e") ? "(" + s.replace(/e\+?/, "×10^") + ")" : s;
}
function formatNumber(v, dec, fmt) {
  if (!Number.isFinite(v)) return "—";
  if (Math.abs(v) >= 1e15 || (v !== 0 && Math.abs(v) < 1e-9)) {
    const parts = v.toExponential(dec === "auto" ? 11 : dec).split("e");
    return showExpr(
      (dec === "auto" ? String(Number(parts[0])) : parts[0]) +
        "×10^" +
        Number(parts[1]),
      fmt,
    ).replace(/-/g, "−");
  }
  let str = dec === "auto" ? String(Number(v.toPrecision(12))) : v.toFixed(dec);
  if (str.includes("e")) {
    // toString switches to exponents before the display threshold.
    const [mantissa, exponent] = str.split("e-");
    const digits = mantissa.replace(/[-.]/g, "");
    str = (v < 0 ? "-" : "") + "0." + "0".repeat(Number(exponent) - 1) + digits;
  }
  return fmtTyped(str, fmt);
}
function balance(s) {
  return (s.match(/\(/g) || []).length - (s.match(/\)/g) || []).length;
}
function solve(s, angle) {
  const full = s + ")".repeat(Math.max(0, balance(s)));
  try {
    return { expr: full, value: evaluate(full, angle === "deg") };
  } catch (e) {
    return {
      error: ["domain", "overflow", "div0"].includes(e.message)
        ? e.message
        : "syntax",
    };
  }
}
function edit(s, k, done) {
  k = normalize(k);
  if (k === "AC" || (done && k === "⌫")) return "";
  if (done && s.startsWith("−") && ["^", "^2", "^(−1)", "!"].includes(k)) s = "(" + s + ")";
  if (done && !["+", "−", "×", "÷", "^", "!", "%", "^2", "^(−1)"].includes(k))
    s = "";
  if (k === "⌫") return s.replace(/(sin\(|cos\(|tan\(|ln\(|log\(|√\(|.)$/, "");
  if (k === "()") k = balance(s) > 0 && /[0-9.)πe!%]$/.test(s) ? ")" : "(";
  if (k === ".") {
    const m = s.match(/[\d.]*$/)[0];
    if (m.includes(".")) return s;
    if (!m) k = "0.";
  }
  if (/^[+−×÷^]$/.test(k)) {
    if (k === "−" && /[×÷^]$/.test(s)) return s + k;
    const base = s.replace(/[+−×÷^]+$/, "");
    if ((!base || base.endsWith("(")) && k !== "−") return s;
    s = base;
  }
  return s + k;
}
function input(s, k) {
  if (k === "AC") return "0";
  if (k === "±" || k === "−") return s.startsWith("-") ? s.slice(1) : "-" + s;
  if (k === "⌫")
    return s.length <= 1 || s === "-0" || (s.startsWith("-") && s.length === 2)
      ? "0"
      : s.slice(0, -1);
  if (k === ".") return s.includes(".") ? s : s + ".";
  if (!/^\d$/.test(k) || s.replace(/\D/g, "").length >= 14) return s;
  return s.replace(/^(-?)0$/, "$1") + k;
}
function limit(history) {
  let count = 0;
  return history.filter((h) => h.pinned || ++count <= 200);
}
var choices = {
  angle: ["deg", "rad"],
  decimals: ["auto", 2, 4, 8],
  format: ["en", "pt", "sp"],
  onTop: [true, false],
  sounds: [false, true],
  launchMode: ["basic", "sci"],
  keepHistory: [true, false],
};
function restore(text) {
  let d;
  try {
    d = JSON.parse(text);
  } catch (e) {}
  const invalid = !d || d.version !== 1;
  if (invalid) d = {};
  const settings = {};
  for (const k of Object.keys(choices)) {
    const v = d.settings && d.settings[k];
    settings[k] = choices[k].includes(v) ? v : choices[k][0];
  }
  const lastUnits = {};
  categories.forEach((c, i) => {
    const pair = d.lastUnits && d.lastUnits[i];
    lastUnits[i] =
      Array.isArray(pair) &&
      pair.length === 2 &&
      pair[0] !== pair[1] &&
      pair.every((n) => Number.isInteger(n) && c.u[n])
        ? pair
        : [c.from, c.to];
  });
  const ids = new Set();
  const history =
    Array.isArray(d.history) && settings.keepHistory
      ? limit(
          d.history.filter((h) => {
            if (
              !h ||
              !Number.isSafeInteger(h.id) ||
              h.id <= 0 ||
              ids.has(h.id) ||
              typeof h.expr !== "string" ||
              !h.expr ||
              !Number.isFinite(h.value) ||
              !Number.isFinite(h.ts) ||
              !Number.isFinite(new Date(h.ts).getTime()) ||
              typeof h.pinned !== "boolean"
            )
              return false;
            ids.add(h.id);
            return true;
          }),
        )
      : [];
  return {
    invalid,
    settings,
    history,
    lastUnits,
    lastCategory:
      Number.isInteger(d.lastCategory) && categories[d.lastCategory]
        ? d.lastCategory
        : 0,
    lastMode: choices.launchMode.includes(d.lastMode)
      ? d.lastMode
      : settings.launchMode,
  };
}
function grouped(history, query, settings, now) {
  const date = new Date(now);
  const today = date.setHours(0, 0, 0, 0);
  const yesterday = date.setDate(date.getDate() - 1);
  const groups = [[], [], [], []];
  const q = normalize(query.toLowerCase());
  for (const h of history) {
    const result = formatNumber(h.value, settings.decimals, settings.format);
    if (
      q &&
      !normalize(h.expr).includes(q) &&
      !normalize(result).includes(q) &&
      !normalize(String(h.value)).includes(q)
    )
      continue;
    const group = h.pinned ? 0 : h.ts >= today ? 1 : h.ts >= yesterday ? 2 : 3;
    const rows = groups[group];
    rows.push({ entry: h, result, group, first: !rows.length });
  }
  for (const rows of groups) if (rows.length) rows[rows.length - 1].last = true;
  return [].concat(...groups);
}
