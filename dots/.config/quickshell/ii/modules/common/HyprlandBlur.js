.pragma library

// Appearance parameters, plus blur.enabled only when the user turned compositor blur
// off (mode "off"). In the other modes enabled stays with Hyprland / Game Mode, so
// reapplying a saved look cannot undo a temporary blur-disable override.
function numberInRange(value, fallback, minimum, maximum, integer) {
    const number = typeof value === "number" && isFinite(value) ? value : fallback;
    const bounded = Math.max(minimum, Math.min(maximum, number));
    return integer ? Math.round(bounded) : Math.round(bounded * 10000) / 10000;
}

function booleanValue(value, fallback) {
    return typeof value === "boolean" ? value : fallback;
}

function configValues(size, options) {
    const blur = options || {};
    const values = {
        // Size zero was already offered by Windows Config (no blur).
        size: numberInRange(size, 10, 0, 100, true),
        passes: numberInRange(blur.passes, 3, 1, 10, true),
        noise: numberInRange(blur.noise, 0.05, 0, 1, false),
        contrast: numberInRange(blur.contrast, 0.89, 0, 2, false),
        brightness: numberInRange(blur.brightness, 1, 0, 2, false),
        vibrancy: numberInRange(blur.vibrancy, 0.2, 0, 1, false),
        vibrancy_darkness: numberInRange(blur.vibrancyDarkness, 0.2, 0, 1, false),
        ignore_opacity: booleanValue(blur.ignoreOpacity, true),
        new_optimizations: booleanValue(blur.newOptimizations, true),
        xray: booleanValue(blur.xray, false),
        special: booleanValue(blur.special, false),
        popups: booleanValue(blur.popups, false),
        popups_ignorealpha: numberInRange(blur.popupsIgnoreAlpha, 0.6, 0, 1, false),
        input_methods: booleanValue(blur.inputMethods, true),
        input_methods_ignorealpha: numberInRange(blur.inputMethodsIgnoreAlpha, 0.8, 0, 1, false)
    };
    // X-ray requires the optimized blur path. Preserve the preference while the
    // optimization is off, and restore it when that path is enabled again.
    values.xray = values.new_optimizations && values.xray;
    // App window blur off takes the blurred backdrop behind the scratchpad with it:
    // a full-screen blur under app windows, redone whenever anything behind moves.
    if (blur.appWindows === false)
        values.special = false;
    // "xray": everything blurs the cached, already blurred wallpaper instead of
    // re-blurring whatever moves behind it - far cheaper during animations.
    if (blur.mode === "xray") {
        values.new_optimizations = true;
        values.xray = true;
    } else if (blur.mode === "off") {
        values.enabled = false;
    }
    return values;
}

function sanitizeWindowClass(value) {
    if (typeof value !== "string")
        return "";
    const trimmed = value.trim();
    if (!trimmed || trimmed.length > 96)
        return "";
    if (!/^[A-Za-z0-9._:*+-]+$/.test(trimmed))
        return "";
    return trimmed;
}

function resolveWindowClasses(liquidGlass) {
    const result = [];
    const seen = {};
    const add = function(raw) {
        const clean = sanitizeWindowClass(raw);
        if (!clean)
            return;
        const key = clean.toLowerCase();
        if (seen[key])
            return;
        seen[key] = true;
        result.push(clean);
    };
    if (booleanValue(liquidGlass.applyToShellApps, true))
        add("org.quickshell");
    const list = liquidGlass.windowClasses;
    if (list && typeof list.length === "number") {
        for (let i = 0; i < list.length; i++)
            add(list[i]);
    }
    return result;
}

// The presets normally come from ~/.config/hypr/hyprland/general.lua. When that file is older,
// edited or was never installed, load them from here. Only the ii build has ii_commit, so an
// independent Hyprglass setup is never touched.
function presetLoader(panelsPath) {
    if (typeof panelsPath !== "string" || panelsPath === "")
        return "";
    const quoted = "\"" + panelsPath.replace(/[\\"]/g, "\\$&").replace(/\n/g, "\\n") + "\"";
    return "\nif not ii_set_liquid_glass_enabled and hl.plugin and hl.plugin.hyprglass and hl.plugin.hyprglass.ii_commit then"
        + " if pcall(dofile, " + quoted + ") then hl.plugin.hyprglass.ii_commit() end end";
}

// surfaceAlpha: { panels, widgets }, how opaque the shell paints them (see fitMask in panels.lua).
function buildScript(size, options, liquidGlass, panelsPath, surfaceAlpha) {
    const values = configValues(size, options);
    const blurScript = "hl.config({ decoration = { blur = { " + Object.keys(values).map(function(key) {
        return key + " = " + String(values[key]);
    }).join(", ") + " } } })";
    if (!liquidGlass)
        return blurScript;

    const enabled = booleanValue(liquidGlass.enable, false);
    const frost = numberInRange(liquidGlass.frost, 0.25, 0, 2, false);
    const refraction = numberInRange(liquidGlass.refraction, 3.20, 0, 6, false);
    const depth = numberInRange(liquidGlass.depth, 0.90, 0, 1, false);
    const dispersion = numberInRange(liquidGlass.dispersion, 0.15, 0, 1, false);
    const splay = numberInRange(liquidGlass.splay, 0.35, 0, 1, false);
    const edgeLight = numberInRange(liquidGlass.edgeLight, 0.50, 0, 1, false);
    const panelAlpha = numberInRange(surfaceAlpha ? surfaceAlpha.panels : 1, 1, 0, 1, false);
    const widgetAlpha = numberInRange(surfaceAlpha ? surfaceAlpha.widgets : 1, 1, 0, 1, false);
    // Game Mode and Modes routines turn the compositor blur off for a while and the glass, which
    // costs as much, goes with it. Hyprland is asked when the script runs: every config reload
    // re-sends it. With blur "off" in Settings that says nothing, so Game Mode's animations do.
    const activeOption = values.enabled === false ? "animations.enabled" : "decoration.blur.enabled";
    const active = enabled ? "not hl.get_config or hl.get_config(\"" + activeOption + "\") ~= false" : "false";
    const classes = resolveWindowClasses(liquidGlass);
    const classesLua = "{" + classes.map(function(cls) {
        return "\"" + cls + "\"";
    }).join(", ") + "}";

    return blurScript + presetLoader(panelsPath)
        + "\nif ii_set_liquid_glass_enabled then ii_set_liquid_glass_enabled(" + active + ") end"
        + "\nif ii_set_liquid_glass_controls then ii_set_liquid_glass_controls("
        + [frost, refraction, depth, dispersion, splay, edgeLight].join(", ") + ") end"
        + "\nif ii_set_liquid_glass_surface_alpha then ii_set_liquid_glass_surface_alpha("
        + [panelAlpha, widgetAlpha].join(", ") + ") end"
        + "\nif ii_set_liquid_glass_windows then ii_set_liquid_glass_windows(" + classesLua + ") end";
}
