pragma Singleton
import "../calculator/logic/CalculatorLogic.js" as CL
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

Singleton {
    id: root

    readonly property string expr: state.expr
    readonly property string prevExpr: state.prev
    readonly property bool done: state.result !== null
    readonly property string error: state.error
    readonly property string mode: state.disk.lastMode
    readonly property var history: state.disk.history
    readonly property string query: state.query
    readonly property string page: state.page
    readonly property string overlay: state.overlay
    readonly property var settings: state.disk.settings
    readonly property bool unavailable: state.unavailable
    readonly property string physical: state.physical
    readonly property bool copied: feedback.running
    readonly property int convCat: state.disk.lastCategory
    readonly property var categories: CL.categories
    readonly property var conversion: {
        const index = state.disk.lastCategory;
        const cat = categories[index];
        const pair = state.disk.lastUnits[index];
        return {
            "cat": cat,
            "from": cat.u[pair[0]],
            "to": cat.u[pair[1]],
            "pair": pair
        };
    }
    readonly property var category: conversion.cat
    readonly property var units: conversion.pair
    readonly property int convFrom: units[0]
    readonly property int convTo: units[1]
    readonly property string convInput: state.input
    readonly property string fromText: CL.fmtTyped(convInput, settings.format)
    readonly property string converted: format(CL.convertVal(conversion.cat, Number(convInput), conversion.pair[0], conversion.pair[1]))
    readonly property string formula: {
        const n = typeof conversion.from[2] === "number" ? 1 : 0;
        const value = Number(CL.convertVal(conversion.cat, n, conversion.pair[0], conversion.pair[1]).toPrecision(6));
        return n + " " + conversion.from[1] + " = " + CL.formatNumber(value, "auto", settings.format) + " " + conversion.to[1];
    }
    readonly property var rows: page === "history" || page === "calc" ? CL.grouped(history, query, settings, state.today) : []
    readonly property int pinned: history.filter(h => {
        return h.pinned;
    }).length
    readonly property int removable: history.length - pinned
    readonly property string countText: history.length === 1 ? Translation.tr("1 entry") : Translation.tr("%1 entries").arg(history.length)
    readonly property string pinText: pinned === 1 ? Translation.tr("1 pinned") : Translation.tr("%1 pinned").arg(pinned)
    readonly property string decimal: settings.format === "en" ? "." : ","
    readonly property string source: expr.replace(/[+−×÷^(]+$/, "")
    readonly property var preview: done ? state.result : source ? CL.solve(source, settings.angle).value : undefined

    readonly property string line1: CL.showExpr(done ? prevExpr + " =" : expr || "0", settings.format)
    readonly property string line2: {
        if (done)
            return format(state.result);
        if (error === "div0")
            return Translation.tr("Can’t divide by zero");
        if (error === "overflow")
            return Translation.tr("Number too large");
        if (error)
            return Translation.tr("Check the expression");
        return preview !== undefined && source !== CL.rawOf(preview) ? "= " + format(preview) : "";
    }
    readonly property string last: history.length ? CL.showExpr(history[0].expr, settings.format) + " = " + format(history[0].value) : Translation.tr("No calculations yet")

    signal sound

    function format(v) {
        return CL.formatNumber(v, settings.decimals, settings.format);
    }

    function activate() {
        const text = file.text();
        const data = CL.restore(text);
        if (text && data.invalid)
            console.warn("Invalid calculator.json");

        state.disk = data;
        state.nextId = history.reduce((n, h) => {
            return Math.max(n, h.id + 1);
        }, 1);
    }

    function update(patch) {
        state.disk = Object.assign({}, state.disk, patch);
        save.restart();
    }

    function flush() {
        save.stop();
        file.setText(JSON.stringify({
            "version": 1,
            "settings": settings,
            "history": settings.keepHistory ? history : [],
            "lastMode": mode,
            "lastCategory": convCat,
            "lastUnits": state.disk.lastUnits
        }));
    }

    function go(p) {
        if (!["calc", "history", "convert", "settings"].includes(p))
            return;

        cancelOverlay();
        feedback.stop();
        state.today = Date.now();
        state.page = p;
    }

    function setMode(m) {
        if (CL.choices.launchMode.includes(m))
            update({
                "lastMode": m
            });
    }

    function setSetting(k, v) {
        if (!Object.keys(CL.choices).includes(k) || !CL.choices[k].includes(v) || settings[k] === v)
            return;

        const patch = {
            "settings": Object.assign({}, settings, {
                [k]: v
            })
        };
        if (k === "launchMode")
            patch.lastMode = v;

        update(patch);
        if (k === "onTop")
            pin();
    }

    function pin() {
        if (!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")) {
            state.unavailable = true;
            return;
        }
        if (!dispatcher.running)
            dispatcher.running = true;
    }

    function edit(text) {
        state.result = null;
        state.error = "";
        state.expr = text;
    }

    function clearAll() {
        edit("");
    }

    function backspace() {
        edit(CL.edit(expr, "⌫", done));
    }

    function press(k) {
        if (typeof k !== "string")
            return;

        if (k === "=") {
            equals();
            return;
        }
        if (k === "Ans") {
            sound();
            insertAns();
            return;
        }
        if (!/^(AC|⌫|\(\)|sin\(|cos\(|tan\(|ln\(|log\(|√\(|\^2|\^\(−1\)|[0-9.,πe+−×÷^%!()x*/-])$/.test(k))
            return;

        sound();
        edit(CL.edit(expr, k, done));
    }

    function equals() {
        if (!expr || done)
            return;

        sound();
        const r = CL.solve(expr, settings.angle);
        if (r.error) {
            state.error = r.error;
            return;
        }
        const entry = {
            "id": state.nextId++,
            "expr": r.expr,
            "value": r.value,
            "ts": Date.now(),
            "pinned": false
        };
        state.today = entry.ts;
        update({
            "history": CL.limit([entry].concat(history))
        });
        showResult(entry);
    }

    function showResult(h) {
        state.prev = h.expr;
        state.error = "";
        state.expr = CL.rawOf(h.value);
        state.result = h.value;
    }

    function insertAns() {
        if (history.length)
            edit((done ? "" : expr) + "(" + CL.rawOf(history[0].value) + ")");
    }

    function pasteText(text) {
        if (typeof text !== "string")
            return;

        const s = CL.sanitize(text, settings.format);
        if (page === "convert") {
            const n = s.match(/^−?\d+(?:\.\d*)?/);
            if (n && n[0].replace(/\D/g, "").length <= 14)
                state.input = n[0].replace("−", "-");
        } else if (page === "calc" && s) {
            edit((done ? "" : expr) + s);
        }
    }

    function copyResult() {
        if (!error && preview !== undefined) {
            Quickshell.clipboardText = format(preview);
            feedback.restart();
        }
    }

    function copyConverted() {
        Quickshell.clipboardText = converted;
        feedback.restart();
    }

    function useHistory(id) {
        const h = history.find(x => {
            return x.id === id;
        });
        if (h) {
            go("calc");
            showResult(h);
        }
    }

    function togglePin(id) {
        if (history.some(h => {
            return h.id === id;
        }))
            update({
                "history": CL.limit(history.map(h => {
                    return h.id === id ? Object.assign({}, h, {
                        "pinned": !h.pinned
                    }) : h;
                }))
            });
    }

    function requestClear() {
        if (removable)
            state.overlay = "confirmClear";
    }

    function confirmClear() {
        if (overlay !== "confirmClear")
            return;

        update({
            "history": history.filter(h => {
                return h.pinned;
            })
        });
        setQuery("");
        cancelOverlay();
    }

    function cancelOverlay() {
        state.overlay = "";
    }

    function setQuery(q) {
        if (typeof q === "string")
            state.query = q;
    }

    function setCategory(i) {
        if (Number.isInteger(i) && categories[i]) {
            feedback.stop();
            update({
                "lastCategory": i
            });
        }
    }

    function openUnitPicker(side) {
        if (["unitFrom", "unitTo"].includes(side))
            state.overlay = side;
    }

    function changeUnits(a, b) {
        feedback.stop();
        update({
            "lastUnits": Object.assign({}, state.disk.lastUnits, {
                [convCat]: [a, b]
            })
        });
    }

    function pickUnit(i) {
        if (!Number.isInteger(i) || !category.u[i] || !overlay.startsWith("unit"))
            return;

        const from = overlay === "unitFrom";
        if (i === (from ? convTo : convFrom))
            swapUnits();
        else
            changeUnits(from ? i : convFrom, from ? convTo : i);
        cancelOverlay();
    }

    function swapUnits() {
        changeUnits(convTo, convFrom);
    }

    function convPress(k) {
        if (typeof k !== "string" || !/^(copy|AC|⌫|±|−|[.0-9])$/.test(k))
            return;

        feedback.stop();
        sound();
        if (k === "copy")
            copyConverted();
        else
            state.input = CL.input(convInput, k);
    }

    function highlight(key) {
        state.physical = key;
    }

    // Keep editing state separate from the versioned disk schema.
    QtObject {
        id: state

        property var disk: CL.restore("")
        property string expr: ""
        property string prev: ""
        property var result: null
        property string error: ""
        property string page: "calc"
        property string query: ""
        property string overlay: ""
        property string input: "1"
        property bool unavailable: false
        property double today: Date.now()
        property string physical: ""
        property int nextId: 1
    }

    FileView {
        id: file

        path: Directories.appsState + "/calculator.json"
        printErrors: false
        blockLoading: true
        blockWrites: true
    }

    Timer {
        id: save

        interval: 1000
        onTriggered: root.flush()
    }

    Timer {
        id: feedback

        interval: 2000
    }

    Process {
        id: dispatcher

        command: ["sh", "-c", "hyprctl dispatch 'hl.dsp.window.pin({ window = \"title:^(ii Calculator)$\" })' | grep -qi '^ok' || hyprctl dispatch pin 'title:^(ii Calculator)$' | grep -qi '^ok'"]
        onExited: code => {
            state.unavailable = code !== 0;
        }
    }
}
