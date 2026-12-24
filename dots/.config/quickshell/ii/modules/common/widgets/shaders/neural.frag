#version 440
// qsb --qt6 --qsbversion 64 -o neural.frag.qsb neural.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    float heat;
    float margin;
    vec2 extent;
    vec2 pointer;
    vec4 lights;
    float isButton;
    float sideFade;
    float flash;
    vec4 surface;
    vec4 accent;
    vec4 ink;
    vec3 orbit;
};

float glow(vec2 offset) {
    return exp(-dot(offset, offset));
}

// A staggered screen. Position controls the dot radius independently of
// the light behind it, so the pattern can fade out inside a bright area.
float halftone(vec2 p, float pitch, float amount) {
    p.x += mod(floor(p.y / pitch), 2.0) * pitch * 0.5;
    float d = length(mod(p, pitch) - 0.5 * pitch);
    float r = pitch * 0.255 * amount;
    return (1.0 - smoothstep(r - 0.55, r + 0.55, d)) * smoothstep(0.04, 0.42, amount);
}

vec3 banner(vec2 p, vec2 size, float edge, inout float blur) {
    vec2 uv = p / size;
    float local = heat * glow((p - pointer) / (size.y * 0.61));

    // Anchor both washes to the edges. Keep the texture out of the
    // reading area and the gap between the controls and the logo.
    vec2 span = vec2(min(size.x * 0.25, 240.0), min(size.y * 0.48, 150.0));
    vec2 left = (p - vec2(0.0, size.y)) / span;
    vec2 right = (p - size) / span;
    float sweep = glow(left * vec2(0.85, 1.22));
    float tip = glow((right + vec2(0.10, 0.37)) * vec2(0.95, 0.80));
    float wash = max(sweep, tip);
    float rim = exp(-abs(edge) / (23.0 + 30.0 * tip));
    float light = (0.74 + 0.12 * heat) * wash + 0.13 * local;
    light += 0.19 * glow((uv - vec2(0.04, 0.16)) * vec2(8.0, 3.0));
    light += rim * (0.26 * wash + 0.40 * local);
    vec3 col = mix(surface.rgb, accent.rgb, min(light, 1.0));
    col = mix(col, ink.rgb, (0.19 + 0.22 * tip) * wash * rim + 0.047 * heat);
    // The right edge diffuses deeper into the card. Limit the outside
    // falloff to the margin so it fades before the next Settings block.
    blur += max(20.0 * sweep, 62.0 * tip);

    float field = max(glow((left - vec2(0.22, -0.10)) * vec2(1.42, 1.52)),
                      glow((right + vec2(0.25, 0.32)) * vec2(1.48, 1.12)));
    return mix(col, ink.rgb, 0.44 * halftone(p, 5.6, field));
}

void main() {
    vec2 size = max(extent - 2.0 * margin, vec2(1.0));
    vec2 p = qt_TexCoord0 * extent - margin;
    float r = min(radius, min(size.x, size.y) * 0.5);
    vec2 d = abs(p - size * 0.5) - size * 0.5 + r;
    float edge = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
    float blur = 0.65;
    float halo = 0.0;
    vec3 col;
    if (isButton > 0.5) {
        // Keep each button's own pair of arcs. Pull them toward the cursor,
        // moving the screen more slowly than the light above it.
        vec2 drift = (pointer - 0.5 * size) * vec2(0.39, 0.46) * heat;
        vec2 span = vec2(min(size.x * 0.24, 46.0), size.y * 0.53) * (1.0 + 0.35 * flash);
        vec2 focus = p - drift;
        float arc = max(glow((focus - lights.xy * size) / span),
                        glow((focus - lights.zw * size) / span));
        float spot = glow((p - pointer) / vec2(48.0, 38.0));
        arc = max(arc, spot * (heat + flash));
        blur += min(arc, 1.0) * (9.0 + 2.0 * heat + 6.0 * flash);
        float light = arc * exp(-abs(edge) / 16.0);
        col = mix(surface.rgb, accent.rgb, min(0.85, (0.54 + 0.12 * heat) * light));
        float dots = halftone(p - drift * 0.36, 3.7, min(1.0, arc));
        col = mix(col, ink.rgb, 0.45 * dots * smoothstep(-21.0, -8.0, edge));
        halo = (0.40 * heat * spot + 0.75 * flash) * (1.0 - smoothstep(0.0, margin, edge));
    } else {
        col = banner(p, size, edge, blur);
    }
    if (orbit.z > 0.0) {
        bool button = isButton > 0.5;
        float reach = button ? 39.0 : clamp(size.x * 0.20, 88.0, 220.0);
        float depth = button ? 11.0 : 36.0;
        float pool = orbit.z * glow((p - orbit.xy) / reach);
        float band = pool * exp(-abs(edge) / depth);
        float dots = halftone(p, button ? 3.7 : 5.6, pool);
        col = mix(col, accent.rgb, 0.78 * band);
        col = mix(col, ink.rgb, band * (0.28 + 0.55 * dots));
        // The top of the page sits flush against its vertical scroll clip.
        float room = button ? 1.0 : smoothstep(0.0, margin, p.y);
        blur += room * band * (button ? 6.0 : 14.0);
        halo = max(halo, room * pool * 0.72 * (1.0 - smoothstep(0.0, margin, edge)));
    }
    float alpha = 1.0 - smoothstep(-blur, min(blur, margin), edge);
    // The Settings window can have less room beside the card than below it.
    float outside = max(-p.x, p.x - size.x);
    float fade = 1.0 - smoothstep(0.0, max(sideFade, 1.0), outside);
    vec4 fill = vec4(col, 1.0) * alpha;
    fragColor = (fill + vec4(accent.rgb, 1.0) * min(halo, 1.0) * (1.0 - alpha)) * fade * qt_Opacity;
}
