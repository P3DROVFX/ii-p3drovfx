-- Loaded from the Hyprland config (or Settings) once Hyprglass is available.
local hg = hl.plugin and hl.plugin.hyprglass
if not hg then
    return
end

local smoothContourLens = type(hg.ii_contour_lens) == "function" and hg.ii_contour_lens()
local hasRuntimeWindowClasses = type(hg.ii_window_classes) == "function"
local hasRuntimeMask = type(hg.ii_layer_mask) == "function"
local hasEdgeLight = type(hg.ii_edge_light) == "function"

local state = {
    enabled = true,
    frost = 0.25,
    refraction = 3.20,
    depth = 0.90,
    dispersion = 0.15,
    splay = 0.35,
    edgeLight = 0.5,
    windows = { "org.quickshell" },
}

hg.config({
    enabled = false,
    manage_window_blur = true,
    skip_opaque_windows = true,
    layers = { enabled = true, manage_blur = true },
})

local function applyRuntimeWindowClasses()
    local activeList = state.enabled and state.windows or {}
    if hasRuntimeWindowClasses then
        hg.ii_window_classes(activeList)
        return
    end
    -- Fallback for upstream Hyprglass builds without ii_window_classes():
    -- tag matching classes during config evaluation.
    if hl.window_rule then
        for _, pattern in ipairs(activeList) do
            if type(pattern) == "string" and pattern ~= "" then
                local escaped = pattern:gsub("([%^%$%(%)%%%.%[%]%+%-%?])", "\\%1"):gsub("%*", ".*")
                local rx = "^(?i)" .. escaped .. "$"
                hl.window_rule({ match = { class = rx }, tag = "+hyprglass_enabled" })
                hl.window_rule({ match = { class = rx }, tag = "+hyprglass_preset_ii_liquid_window" })
            end
        end
    end
end

-- Master live on/off switch: disabling restores native Hyprland blur cleanly.
function ii_set_liquid_glass_enabled(enabled)
    state.enabled = enabled ~= false
    hg.config({
        enabled = false,
        layers = { enabled = state.enabled, manage_blur = state.enabled },
    })
    applyRuntimeWindowClasses()
end

-- Settings re-applies these values after compositor reloads. Keep them out
-- of the panel presets so runtime changes reach every panel and app window.
function ii_set_liquid_glass_controls(frost, refraction, depth, dispersion, splay, edgeLight)
    state.frost = frost or state.frost
    state.refraction = refraction or state.refraction
    state.depth = depth ~= nil and depth or state.depth
    state.dispersion = dispersion ~= nil and dispersion or state.dispersion
    state.splay = splay ~= nil and splay or state.splay
    state.edgeLight = edgeLight ~= nil and edgeLight or state.edgeLight

    hg.config({
        blur_strength = state.frost,
        refraction_strength = smoothContourLens and state.refraction or math.min(state.refraction, 2.0),
        refraction_spread = smoothContourLens and state.depth or 1.0,
        chromatic_aberration = smoothContourLens and state.dispersion or 0.0,
        -- The patched shader uses this uniform to spread the directional rim light.
        specular_strength = smoothContourLens and state.splay or 0.36,
    })
    if hasEdgeLight then
        hg.ii_edge_light(state.edgeLight)
    end
end

-- Live opt-in window class list (e.g. { "org.quickshell", "zen", "kitty", "code" }).
function ii_set_liquid_glass_windows(classes)
    local cleaned = {}
    if type(classes) == "table" then
        for _, entry in ipairs(classes) do
            if type(entry) == "string" and entry ~= "" then
                table.insert(cleaned, entry)
            end
        end
    end
    state.windows = cleaned
    applyRuntimeWindowClasses()
end

hg.preset("ii_liquid_base", {
    blur_iterations = 2,
    glass_opacity = 1.0,
    lens_distortion = 0.0,
    edge_thickness_px = smoothContourLens and 24 or 14,
    edge_height = smoothContourLens and 28 or 16,
    fresnel_reflection = 0.0,
    fresnel_strength = 0.09,
    specular_angle = 232,
    bevel_strength = smoothContourLens and 0.62 or 0.28,
    bevel_size = smoothContourLens and 1.15 or 3.2,
    bevel_tint = 0.5,
    bevel_shadow = 0.0,
    bevel_angle = 232,
    saturation = 1.0,
    vibrancy = 0.0,
    vibrancy_darkness = 0.0,
    adaptive_dim = 0.0,
    adaptive_boost = 0.0,
    dark = { brightness = 1.0, contrast = 0.9, tint_color = 0x00000000 },
    light = { brightness = 1.0, contrast = 1.0, tint_color = 0x00000000 },
})

hg.preset("ii_liquid_bar", {
    inherits = "ii_liquid_base",
    edge_thickness_px = 9,
    edge_height = 11,
})

hg.preset("ii_liquid_panel", {
    inherits = "ii_liquid_base",
    edge_thickness_px = smoothContourLens and 110 or 20,
    edge_height = smoothContourLens and 120 or 20,
})

hg.preset("ii_liquid_widget", {
    inherits = "ii_liquid_base",
    -- The patched contour field derives each card's exact local half-span.
    edge_thickness_px = smoothContourLens and 110 or 14,
    edge_height = smoothContourLens and 120 or 16,
})

hg.preset("ii_liquid_window", {
    inherits = "ii_liquid_base",
    -- Sleek Figma crystal bezel for app windows (Settings, shell apps, Zen, Kitty, VS Code)
    -- so edges wrap smoothly with deep reach when Depth is raised.
    edge_thickness_px = smoothContourLens and 120 or 14,
    edge_height = smoothContourLens and 130 or 16,
    bevel_strength = smoothContourLens and 0.58 or 0.28,
    bevel_size = smoothContourLens and 1.15 or 3.0,
})

ii_set_liquid_glass_controls(state.frost, state.refraction, state.depth, state.dispersion, state.splay, state.edgeLight)
applyRuntimeWindowClasses()

-- Glass covers what is drawn above the threshold and fades in over the feather. Both have
-- to fit under the panel's own alpha: at 94% transparency a body is 0.06 opaque, and a fixed
-- 0.06 + 0.18 dropped the glass from every panel (app windows carry no mask, so they kept it).
-- From 0.29 opaque up this returns the base values untouched.
local panelMasks = {}

-- Layers whose glass is off for now. Global: this file runs again with every settings change.
ii_liquid_glass_hidden = ii_liquid_glass_hidden or {}

local function fitMask(entry, alpha)
    -- Never 0: a zero threshold would put glass on the empty part of the layer too.
    local threshold = math.max(math.min(entry.threshold, 0.35 * alpha), 0.003)
    return threshold, math.min(entry.feather, math.max(0.85 * alpha - threshold, 0.004))
end

local function applyMask(namespace, entry)
    -- Nothing is drawn above a threshold of 1, so that is no glass at all.
    local threshold = ii_liquid_glass_hidden[namespace] and 1.0 or entry.fitted or entry.threshold
    hg.ii_layer_mask(namespace, threshold, entry.fittedFeather or entry.feather)
end

-- Lowest alpha the shell paints its panel bodies and cards with, and the one of the desktop
-- widgets. Settings sends them with every change of transparency.
function ii_set_liquid_glass_surface_alpha(panelAlpha, widgetAlpha)
    if not (smoothContourLens and hasRuntimeMask) then
        return
    end
    for namespace, entry in pairs(panelMasks) do
        entry.fitted, entry.fittedFeather = fitMask(entry, entry.widget and widgetAlpha or panelAlpha)
        applyMask(namespace, entry)
    end
end

-- Desktop widgets that blur themselves under open windows spread faint pixels far past their
-- shapes; glass over those is a haze around every widget.
function ii_set_liquid_glass_layer_hidden(namespace, hidden)
    ii_liquid_glass_hidden[namespace] = hidden or nil
    if smoothContourLens and hasRuntimeMask and panelMasks[namespace] then
        applyMask(namespace, panelMasks[namespace])
    end
end

local function panel(namespace, preset, threshold, feather)
    -- Keep a wide alpha feather (0.18+) so QML's sub-pixel antialiasing on circles
    -- and rounded corners is preserved instead of crushed into a hard binary cutoff.
    local smoothThreshold = smoothContourLens and math.min(threshold, 0.06) or threshold
    local smoothFeather = smoothContourLens and math.max(feather, 0.18) or feather
    panelMasks[namespace] = {
        threshold = smoothThreshold,
        feather = smoothFeather,
        widget = preset == "ii_liquid_widget",
    }
    hg.layer(namespace, {
        preset = preset,
        mask_mode = "contour",
        mask_threshold = smoothThreshold,
        mask_feather = smoothFeather,
    })
end

local function exclude(namespace)
    hg.layer(namespace, { exclude = true })
end

-- Core bars, dock & Dynamic Island
panel("quickshell:bar", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:verticalBar", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:dock", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:floatingNotch", "ii_liquid_panel", 0.14, 0.05)

-- Connect mode (topLayer), sidebars & Control Center
panel("quickshell:topLayer", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:sidebarLeft", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:sidebarRight", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:controlCenter", "ii_liquid_panel", 0.14, 0.05)

-- Primary shell panels & launchers
panel("quickshell:overview", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:cheatsheet", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:mediaControls", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:wallpaperSelector", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:desktopMenu", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:shellSwitcher", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:windowSwitcher", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:session", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:osk", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:overlay", "ii_liquid_panel", 0.16, 0.05)

-- Shell popups, notifications & OSDs (dedicated panel layers; Wayland child tooltips/menus are ignored)
panel("quickshell:popup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:notificationPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:onScreenDisplay", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:modeFlashPopup", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:bluetoothPairing", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:bluetoothConnectionPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:localSendPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:phoneFilePopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:colorPickerPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:displayModesPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:videoEditorPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:upscaylPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:notesPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:notesPopup2x1", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:alarmRingingPopup", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:timerAlert", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:reminderAlert", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:keyboardLayoutTransitionPopup", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:keypressDisplay", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:recordingToolbar", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:gestureFeedback", "ii_liquid_bar", 0.14, 0.05)

-- Waffle & Tablet shell families
panel("quickshell:wStartMenu", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:actionCenter", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:wNotificationCenter", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:wOnScreenDisplay", "ii_liquid_bar", 0.14, 0.05)
panel("quickshell:tabletDock", "ii_liquid_base", 0.14, 0.05)
panel("quickshell:tabletShade", "ii_liquid_panel", 0.14, 0.05)
panel("quickshell:tabletBubble", "ii_liquid_bar", 0.14, 0.05)

-- Desktop widgets (Hyprglass 0.11 matches literal namespaces per monitor)
for _, monitor in ipairs(hl.get_monitors() or {}) do
    panel("quickshell:backgroundWidgets:" .. monitor.name, "ii_liquid_widget", 0.10, 0.04)
end

-- Non-panel infrastructure, catchers, full-screen overlays & sensitive surfaces
for _, ns in ipairs({
    "quickshell:background",
    "quickshell:mediaMode",
    "quickshell:screenCorners",
    "quickshell:wrappedFrame",
    "quickshell:idleInhibitor",
    "quickshell:idleDim",
    "quickshell:sleepShade",
    "quickshell:oledSaver",
    "quickshell:bedtime",
    "quickshell:workspaceBlurOverlay",
    "quickshell:overviewMirror",
    "quickshell:overviewWindowTransition",
    "quickshell:editMode",
    "quickshell:liveDraw",
    "quickshell:tabletLiveDraw",
    "quickshell:presenterLaser",
    "quickshell:regionSelector",
    "quickshell:screenshotOverlay",
    "quickshell:policiesDismissCatcher",
    "quickshell:polkit",
    "quickshell:tiling_assistant",
    "quickshell:tiling_layout_hint",
    "quickshell:tiling_stack_badges",
    "quickshell:displayIdentify",
    "quickshell:recordingCountdown",
    "quickshell:presetLightbox",
    "quickshell:scratchpad_empty_overlay",
    "quickshell:welcomeCollapsed",
    "quickshell:screenTime",
    "quickshell:wTaskView",
    "quickshell:tabletAppDrawer",
    "quickshell:tabletRecents",
    "quickshell:tabletHubMode",
    "quickshell:tabletSplitHandles",
    "quickshell:tabletWindowControls",
    "quickshell:phoneWindowControls",
    "quickshell:verticalBarSpaceReserver",
    "ii-alt-tab-catcher",
    "ii-alt-tab-peek",
}) do
    exclude(ns)
end
