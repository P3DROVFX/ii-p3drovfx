.pragma library

var STABLE_WINDOW_STYLES = ["liquid", "paper", "cloth", "swarm", "bubble", "smoke", "construction"];
var WINDOW_STYLES = ["liquid", "paper", "cloth", "swarm", "bubble", "smoke", "burn", "construction"];
var SWARM_SPRITES = ["spider", "cat", "bird"];
var PAPER_MOVE_STYLES = ["flutter", "glide"];
var PAPER_QUALITIES = ["adaptive", "low", "medium", "high"];
var BUBBLE_SHAPES = ["pillow", "ellipse", "circle"];
var BURN_CLOSING_STYLES = ["curl", "consume"];
var BURN_DEBRIS_DIRECTIONS = ["natural", "fall", "rise", "wind"];
var CONSTRUCTION_VARIANTS = ["crew_carry", "crane", "piece_by_piece", "native"];

var STABLE_WORKSPACE_STYLES = ["rotation", "cube"];
var WORKSPACE_STYLES = ["rotation", "planet_hop", "cube", "lava"];
var PLANET_LAYOUTS = ["focused", "monitor", "all", "solar_system"];
var PLANET_WINDOW_MODES = ["surface", "floating", "fade"];
var PLANET_OVERLAY_MODES = ["fade", "hud", "world"];
var CUBE_VARIANTS = ["solid", "inside_out"];
var ROTATION_GAP_FILLS = ["still", "morph", "wallpaper", "background"];
var LAVA_VARIANTS = ["crust_plates", "cooling_flow", "basalt_flow", "pahoehoe"];
var LAVA_WINDOW_BEHAVIORS = ["melt_with_workspace", "burn_up"];

function numberInRange(value, fallback, minimum, maximum, integer) {
    const number = typeof value === "number" && isFinite(value) ? value : fallback;
    const bounded = Math.max(minimum, Math.min(maximum, number));
    return integer ? Math.round(bounded) : Math.round(bounded * 10000) / 10000;
}

function booleanValue(value, fallback) {
    return typeof value === "boolean" ? value : fallback;
}

function enumValue(value, allowed, fallback) {
    if (typeof value === "string" && allowed.indexOf(value) !== -1)
        return value;
    return fallback;
}

function quoteLua(str) {
    const escaped = String(str).replace(/[\x00-\x1f\x7f\\"]/g, ch => {
        switch (ch) {
            case "\\": return "\\\\";
            case "\"": return "\\\"";
            case "\n": return "\\n";
            case "\r": return "\\r";
            case "\t": return "\\t";
            case "\b": return "\\b";
            case "\f": return "\\f";
            default: return "\\" + String(ch.charCodeAt(0)).padStart(3, "0");
        }
    });
    return "\"" + escaped + "\"";
}

function sanitizeSprite(value) {
    if (typeof value !== "string")
        return "spider";
    const trimmed = value.trim();
    if (SWARM_SPRITES.indexOf(trimmed) !== -1)
        return trimmed;
    if (/^[A-Za-z0-9._:/-]+$/.test(trimmed) && trimmed.length <= 256)
        return trimmed;
    return "spider";
}

function buildConfigTable(hyprimate) {
    const h = hyprimate || {};

    const enabled = booleanValue(h.enable, false);
    const showExperimental = booleanValue(h.showExperimental, false);
    const windowStyle = enumValue(h.windowStyle, showExperimental ? WINDOW_STYLES : STABLE_WINDOW_STYLES, "swarm");
    const openEnabled = booleanValue(h.openEnabled, true);
    const closeEnabled = booleanValue(h.closeEnabled, true);
    const movementEnabled = booleanValue(h.movementEnabled, false);
    const workspaceMovement = booleanValue(h.workspaceMovement, false);
    const duringWorkspaceSwitch = booleanValue(h.duringWorkspaceSwitch, false);

    // Swarm
    const swarmSprite = sanitizeSprite(h.swarmSprite);
    const swarmOpenDuration = numberInRange(h.swarmOpenDuration, 450, 150, 3000, true);
    const swarmCloseDuration = numberInRange(h.swarmCloseDuration, 450, 150, 3000, true);
    const swarmCount = numberInRange(h.swarmCount, 250, 1, 400, true);
    const swarmSpeed = numberInRange(h.swarmSpeed, 2600, 100, 6000, false);
    const swarmStagger = numberInRange(h.swarmStagger, 0.25, 0, 3, false);
    const swarmCohesion = numberInRange(h.swarmCohesion, 0.5, 0, 1, false);
    const swarmSeparation = numberInRange(h.swarmSeparation, 0.5, 0, 1, false);
    const swarmAgility = numberInRange(h.swarmAgility, 0.5, 0, 1, false);
    const swarmSettling = numberInRange(h.swarmSettling, 0.5, 0, 1, false);
    const swarmWander = numberInRange(h.swarmWander, 0.5, 0, 1, false);
    const swarmVariation = numberInRange(h.swarmVariation, 0.5, 0, 1, false);

    // Liquid
    const liquidStrength = numberInRange(h.liquidStrength, 0.65, 0, 1.5, false);
    const liquidViscosity = numberInRange(h.liquidViscosity, 0.75, 0, 1, false);
    const liquidElasticity = numberInRange(h.liquidElasticity, 0.5, 0, 1, false);
    const liquidMomentum = numberInRange(h.liquidMomentum, 0.5, 0, 1, false);

    // Cloth
    const clothOpenDuration = numberInRange(h.clothOpenDuration, 900, 150, 3000, true);
    const clothCloseDuration = numberInRange(h.clothCloseDuration, 900, 150, 3000, true);
    const clothStrength = numberInRange(h.clothStrength, 0.65, 0, 1.5, false);
    const clothFlutter = numberInRange(h.clothFlutter, 0.5, 0, 1, false);
    const clothShading = numberInRange(h.clothShading, 0.7, 0, 1, false);
    const clothShine = numberInRange(h.clothShine, 0, 0, 1, false);
    const clothGravity = numberInRange(h.clothGravity, 1, 0, 3, false);

    // Paper
    const paperMoveStyle = enumValue(h.paperMoveStyle, PAPER_MOVE_STYLES, "flutter");
    const paperQuality = enumValue(h.paperQuality, PAPER_QUALITIES, "adaptive");
    const paperStiffness = numberInRange(h.paperStiffness, 0.75, 0, 1, false);
    const paperCrumpliness = numberInRange(h.paperCrumpliness, 0.6, 0, 1, false);
    const paperFoldDensity = numberInRange(h.paperFoldDensity, 0.55, 0, 1, false);
    const paperShading = numberInRange(h.paperShading, 0.7, 0, 1, false);

    // Bubble
    const bubbleShape = enumValue(h.bubbleShape, BUBBLE_SHAPES, "pillow");
    const bubbleCount = numberInRange(h.bubbleCount, 140, 0, 160, true);
    const bubbleStrength = numberInRange(h.bubbleStrength, 0.65, 0, 1.5, false);
    const bubbleMicrobubbles = numberInRange(h.bubbleMicrobubbles, 0.5, 0, 1, false);
    const bubbleTrail = numberInRange(h.bubbleTrail, 0.5, 0, 1, false);
    const bubbleTransparency = numberInRange(h.bubbleTransparency, 0.88, 0, 1, false);

    // Smoke
    const smokeStrength = numberInRange(h.smokeStrength, 0.85, 0, 1.5, false);
    const smokeTurbulence = numberInRange(h.smokeTurbulence, 0.65, 0, 1, false);
    const smokeTrail = numberInRange(h.smokeTrail, 0.65, 0, 1, false);
    const smokeDensity = numberInRange(h.smokeDensity, 1, 0.25, 2, false);

    // Burn
    const burnOpenDuration = numberInRange(h.burnOpenDuration, 750, 150, 3000, true);
    const burnCloseDuration = numberInRange(h.burnCloseDuration, 1050, 150, 3000, true);
    const burnVariation = numberInRange(h.burnVariation, 0.85, 0, 1, false);
    const burnClosingStyle = enumValue(h.burnClosingStyle, BURN_CLOSING_STYLES, "curl");
    const burnDebrisDirection = enumValue(h.burnDebrisDirection, BURN_DEBRIS_DIRECTIONS, "natural");
    const burnEmberDensity = numberInRange(h.burnEmberDensity, 0.65, 0, 1, false);
    const burnFragmentDensity = numberInRange(h.burnFragmentDensity, 0.55, 0, 1, false);
    const burnWindStrength = numberInRange(h.burnWindStrength, 100, 0, 1000, false);
    const burnGravityStrength = numberInRange(h.burnGravityStrength, 300, 0, 1800, false);

    // Construction
    const constructionMoveVariant = enumValue(h.constructionMoveVariant, CONSTRUCTION_VARIANTS, "crew_carry");
    const constructionWorkerSize = numberInRange(h.constructionWorkerSize, 1, 0, 2, false);

    // Workspace transitions
    const workspaceEnabled = booleanValue(h.workspaceEnabled, false);
    const workspaceStyle = enumValue(h.workspaceStyle, showExperimental ? WORKSPACE_STYLES : STABLE_WORKSPACE_STYLES, "rotation");

    const planetLayout = enumValue(h.planetLayout, PLANET_LAYOUTS, "focused");
    let planetWindowMode = enumValue(h.planetWindowMode, PLANET_WINDOW_MODES, "surface");
    if (planetLayout === "focused" && planetWindowMode === "floating")
        planetWindowMode = "surface";
    const planetOverlayMode = enumValue(h.planetOverlayMode, PLANET_OVERLAY_MODES, "fade");
    const planetDuration = numberInRange(h.planetDuration, 800, 100, 3000, true);
    const planetSize = numberInRange(h.planetSize, 1, 0.1, 4, false);
    const planetSeparation = numberInRange(h.planetSeparation, 4, 1, 20, false);
    const planetStars = booleanValue(h.planetStars, true);
    const planetClouds = booleanValue(h.planetClouds, true);
    const planetAtmosphere = booleanValue(h.planetAtmosphere, true);
    const planetLighting = booleanValue(h.planetLighting, true);

    const cubeVariant = enumValue(h.cubeVariant, CUBE_VARIANTS, "solid");
    const cubeDuration = numberInRange(h.cubeDuration, 600, 100, 3000, true);
    const cubeZoom = numberInRange(h.cubeZoom, 0.25, 0, 1, false);
    const cubeTilt = numberInRange(h.cubeTilt, 0, -20, 20, false);

    const rotationGapFill = enumValue(h.rotationGapFill, ROTATION_GAP_FILLS, "still");
    const rotationDuration = numberInRange(h.rotationDuration, 600, 100, 3000, true);
    const rotationGapBlur = numberInRange(h.rotationGapBlur, 0, 0, 64, false);
    const rotationKeepOverlaysStatic = booleanValue(h.rotationKeepOverlaysStatic, false);

    const lavaVariant = enumValue(h.lavaVariant, LAVA_VARIANTS, "crust_plates");
    const lavaWindowBehavior = enumValue(h.lavaWindowBehavior, LAVA_WINDOW_BEHAVIORS, "melt_with_workspace");
    const lavaViscosity = numberInRange(h.lavaViscosity, 0.72, 0, 1, false);
    const lavaCoolingRate = numberInRange(h.lavaCoolingRate, 0.8, 0, 1, false);
    const lavaCrustAmount = numberInRange(h.lavaCrustAmount, 0.68, 0, 1, false);
    const lavaGlowIntensity = numberInRange(h.lavaGlowIntensity, 0.55, 0, 1, false);

    return "hl.config({ plugin = { hyprimate = { "
        + "window = { "
            + "enabled = " + String(enabled) + ", "
            + "style = " + quoteLua(windowStyle) + ", "
            + "during_workspace_switch = " + String(duringWorkspaceSwitch) + ", "
            + "open = { "
                + "enabled = " + String(openEnabled) + ", "
                + "options = { "
                    + "swarm = { duration = " + swarmOpenDuration + " }, "
                    + "liquid = { strength = " + liquidStrength + ", elasticity = " + liquidElasticity + ", momentum = " + liquidMomentum + " }, "
                    + "cloth = { duration = " + clothOpenDuration + ", flutter = " + clothFlutter + ", shading = " + clothShading + ", shine = " + clothShine + " }, "
                    + "paper = { crumpliness = " + paperCrumpliness + ", fold_density = " + paperFoldDensity + ", shading = " + paperShading + ", simulation_quality = " + quoteLua(paperQuality) + " }, "
                    + "bubble = { count = " + bubbleCount + " }, "
                    + "smoke = { turbulence = " + smokeTurbulence + " }, "
                    + "burn = { duration = " + burnOpenDuration + " } "
                + "} "
            + "}, "
            + "close = { "
                + "enabled = " + String(closeEnabled) + ", "
                + "options = { "
                    + "swarm = { duration = " + swarmCloseDuration + " }, "
                    + "liquid = { strength = " + liquidStrength + ", elasticity = " + liquidElasticity + ", momentum = " + liquidMomentum + " }, "
                    + "cloth = { duration = " + clothCloseDuration + ", flutter = " + clothFlutter + ", shading = " + clothShading + ", shine = " + clothShine + " }, "
                    + "paper = { crumpliness = " + paperCrumpliness + ", fold_density = " + paperFoldDensity + ", shading = " + paperShading + ", simulation_quality = " + quoteLua(paperQuality) + " }, "
                    + "smoke = { turbulence = " + smokeTurbulence + " }, "
                    + "burn = { duration = " + burnCloseDuration + ", closing_style = " + quoteLua(burnClosingStyle) + ", debris_direction = " + quoteLua(burnDebrisDirection) + " } "
                + "} "
            + "}, "
            + "movement = { "
                + "enabled = " + String(movementEnabled) + ", "
                + "workspace_movement = " + String(workspaceMovement) + ", "
                + "options = { "
                    + "liquid = { strength = " + liquidStrength + ", viscosity = " + liquidViscosity + ", elasticity = " + liquidElasticity + ", momentum = " + liquidMomentum + " }, "
                    + "cloth = { strength = " + clothStrength + ", gravity = " + clothGravity + ", flutter = " + clothFlutter + ", shading = " + clothShading + ", shine = " + clothShine + " }, "
                    + "bubble = { shape = " + quoteLua(bubbleShape) + ", strength = " + bubbleStrength + ", microbubbles = " + bubbleMicrobubbles + ", trail = " + bubbleTrail + ", transparency = " + bubbleTransparency + " }, "
                    + "smoke = { strength = " + smokeStrength + ", turbulence = " + smokeTurbulence + ", trail = " + smokeTrail + " }, "
                    + "construction = { variant = " + quoteLua(constructionMoveVariant) + " } "
                + "} "
            + "}, "
            + "options = { "
                + "swarm = { "
                    + "sprite = " + quoteLua(swarmSprite) + ", "
                    + "count = " + swarmCount + ", "
                    + "speed = " + swarmSpeed + ", "
                    + "stagger = " + swarmStagger + ", "
                    + "cohesion = " + swarmCohesion + ", "
                    + "separation = " + swarmSeparation + ", "
                    + "agility = " + swarmAgility + ", "
                    + "settling = " + swarmSettling + ", "
                    + "wander = " + swarmWander + ", "
                    + "variation = " + swarmVariation + " "
                + "}, "
                + "paper = { "
                    + "stiffness = " + paperStiffness + ", "
                    + "move = { style = " + quoteLua(paperMoveStyle) + " } "
                + "}, "
                + "smoke = { density = " + smokeDensity + " }, "
                + "burn = { variation = " + burnVariation + ", ember_density = " + burnEmberDensity + ", fragment_density = " + burnFragmentDensity + ", wind_strength = " + burnWindStrength + ", gravity_strength = " + burnGravityStrength + " }, "
                + "construction = { worker_size = " + constructionWorkerSize + " } "
            + "} "
        + "}, "
        + "workspace = { "
            + "enabled = " + String(workspaceEnabled) + ", "
            + "style = " + quoteLua(workspaceStyle) + ", "
            + "options = { "
                + "planet_hop = { "
                    + "planet_layout = " + quoteLua(planetLayout) + ", "
                    + "window_mode = " + quoteLua(planetWindowMode) + ", "
                    + "overlay_mode = " + quoteLua(planetOverlayMode) + ", "
                    + "duration = " + planetDuration + ", "
                    + "planet_size = " + planetSize + ", "
                    + "planet_separation = " + planetSeparation + ", "
                    + "stars_enabled = " + String(planetStars) + ", "
                    + "clouds_enabled = " + String(planetClouds) + ", "
                    + "atmosphere_enabled = " + String(planetAtmosphere) + ", "
                    + "lighting_enabled = " + String(planetLighting) + " "
                + "}, "
                + "cube = { "
                    + "variant = " + quoteLua(cubeVariant) + ", "
                    + "duration = " + cubeDuration + ", "
                    + "solid = { cube_tilt = " + cubeTilt + ", zoom = " + cubeZoom + " }, "
                    + "inside_out = { cube_tilt = " + cubeTilt + ", zoom = " + cubeZoom + " } "
                + "}, "
                + "rotation = { "
                    + "duration = " + rotationDuration + ", "
                    + "gap_fill_style = " + quoteLua(rotationGapFill) + ", "
                    + "gap_fill_blur = " + rotationGapBlur + ", "
                    + "keep_overlays_static = " + String(rotationKeepOverlaysStatic) + " "
                + "}, "
                + "lava = { "
                    + "variant = " + quoteLua(lavaVariant) + ", "
                    + "window_behavior = " + quoteLua(lavaWindowBehavior) + ", "
                    + "viscosity = " + lavaViscosity + ", "
                    + "cooling_rate = " + lavaCoolingRate + ", "
                    + "crust_amount = " + lavaCrustAmount + ", "
                    + "glow_intensity = " + lavaGlowIntensity + " "
                + "} "
            + "} "
        + "} "
    + "} } })";
}

function buildScript(hyprimate) {
    const body = buildConfigTable(hyprimate);
    return "local ok, enabled = pcall(hl.get_config, \"plugin:hyprimate:window:enabled\")\n"
        + "if ok and enabled ~= nil then\n"
        + "    hl.config({ decoration = { wobble = { enabled = false } } })\n"
        + "    " + body + "\n"
        + "end";
}

function buildConfigFileContent(hyprimate) {
    return "-- Auto-generated by Quickshell ii (Settings -> Windows -> Hyprimate)\n"
        + buildScript(hyprimate) + "\n";
}
