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
    float follow;
    vec3 orbit2;
    vec3 door;
    vec3 wave;
    float vigor;
    float emphasis;
    float diffusion;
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

// A press travels outward as one ring of larger dots. It reaches the
// farthest corner of the surface as it runs out.
float ripple(vec2 p, vec2 size, float limit, float width) {
    if (wave.z <= 0.0 || wave.z >= 1.0)
        return 0.0;
    float reach = min(length(max(wave.xy, size - wave.xy)), limit);
    float ring = (distance(p, wave.xy) - wave.z * reach) / width;
    return exp(-ring * ring) * (1.0 - wave.z);
}

vec3 banner(vec2 p, vec2 size, float edge, inout float blur) {
    vec2 uv = p / size;
    float local = heat * glow((p - pointer) / (size.y * 0.61));

    // Keep each wash and its dots on the same edge. Inset them toward
    // the center, reversing the offsets when an anchor changes sides.
    vec2 span = vec2(min(size.x * 0.25, 240.0), min(size.y * 0.48, 150.0));
    vec4 inward = 1.0 - 2.0 * lights;
    vec2 first = (p - lights.xy * size) / span;
    vec2 second = (p - lights.zw * size) / span;
    float sweep = glow(first * vec2(0.85, 1.22));
    float tip = glow((second - inward.zw * vec2(0.10, 0.37)) * vec2(0.95, 0.80));
    float wash = max(sweep, tip);
    float rim = exp(-abs(edge) / (23.0 + 30.0 * tip));
    // A failed check leaves the washes dim and their dots small.
    float power = mix(0.55, 1.0, vigor);
    float ring = ripple(p, size, 460.0, 34.0);
    float light = (0.74 + 0.12 * heat) * wash * power + 0.13 * local + 0.10 * ring;
    vec2 glint = mix(vec2(0.04, 0.16), vec2(0.96, 0.84), vec2(lights.x, 1.0 - lights.y));
    light += 0.19 * glow((uv - glint) * vec2(8.0, 3.0));
    light += rim * (0.26 * wash + 0.40 * local);
    vec3 col = mix(surface.rgb, accent.rgb, min(light, 1.0));
    col = mix(col, ink.rgb, (0.19 + 0.22 * tip) * wash * rim * power + 0.047 * heat);
    // The second wash diffuses deeper into the card. Limit the outside
    // falloff to the margin so it fades before the next Settings block.
    // Translucent cards over compositor blur set diffusion=0 so their outer
    // alpha contour stays on the rounded rectangle instead of being sliced by
    // Hyprland's binary ignore_alpha threshold.
    blur += diffusion * max(20.0 * sweep, 62.0 * tip);

    float field = max(glow((first - inward.xy * vec2(0.22, 0.10)) * vec2(1.42, 1.52)),
                      glow((second - inward.zw * vec2(0.25, 0.32)) * vec2(1.48, 1.12)));
    field = min(field * power + ring * (0.45 + 0.6 * field), 1.25);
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
        // The resting pair is all the light a button has. On hover those same
        // arcs slide along their own edge to the cursor, the second one a
        // little later. Nothing is added under the pointer.
        vec2 first = lights.xy * size;
        vec2 second = lights.zw * size;
        float apart = 0.15 * (first.x - second.x);
        vec2 span = vec2(min(size.x * 0.24, 46.0), size.y * 0.53) * (1.0 + 0.35 * flash + 0.20 * emphasis);
        // Between neighbors the light leaves through the facing edge and
        // enters the next button there. The arcs then start at that door,
        // while the resting pair fades in or out where it stands.
        float home = max(glow((p - first) / span), glow((p - second) / span));
        float crossing = mix(1.0, smoothstep(0.0, 0.3, follow), door.z);
        first = mix(first, door.xy, door.z);
        second = mix(second, door.xy, door.z);
        first = mix(first, vec2(pointer.x + apart, mix(first.y, pointer.y, 0.35)), follow);
        second = mix(second, vec2(pointer.x - apart, mix(second.y, pointer.y, 0.35)), follow * follow);
        float arc = crossing * max(glow((p - first) / span), glow((p - second) / span));
        float passing = arc * door.z * (1.0 - follow);
        arc = max(arc, home * door.z * (1.0 - smoothstep(0.0, 0.7, follow)));
        float ring = ripple(p, size, 1000.0, 15.0);
        blur += arc * (9.0 * diffusion + 2.0 * heat + 6.0 * flash);
        float light = arc * exp(-abs(edge) / 16.0) + 0.35 * ring;
        col = mix(surface.rgb, accent.rgb, min(0.85, (0.54 + 0.12 * heat + 0.22 * emphasis) * light));
        float dots = halftone(p - (pointer - 0.5 * size) * 0.15 * follow, 3.7, min(arc + 0.9 * ring, 1.3));
        col = mix(col, ink.rgb, (0.45 + 0.12 * emphasis) * dots * max(smoothstep(-21.0, -8.0, edge), 0.45 * ring));
        halo = ((0.18 * heat + 0.24 * max(diffusion - 1.0, 0.0)) * arc + 0.55 * passing + flash * (0.20 + 0.55 * arc)) * (1.0 - smoothstep(0.0, margin, edge));
    } else {
        col = banner(p, size, edge, blur);
    }
    if (orbit.z + orbit2.z > 0.0) {
        bool button = isButton > 0.5;
        float reach = button ? 39.0 : clamp(size.x * 0.20, 88.0, 220.0);
        float depth = button ? 11.0 : 36.0;
        // The stronger light wins, so two of them can meet without a hot spot.
        float pool = max(orbit.z * glow((p - orbit.xy) / reach), orbit2.z * glow((p - orbit2.xy) / reach));
        float band = pool * exp(-abs(edge) / depth);
        float dots = halftone(p, button ? 3.7 : 5.6, pool * mix(0.5, 1.0, vigor));
        col = mix(col, accent.rgb, 0.78 * band);
        col = mix(col, ink.rgb, band * (0.28 + 0.55 * dots));
        // The top of the page sits flush against its vertical scroll clip.
        float room = button ? 1.0 : smoothstep(0.0, margin, p.y);
        float edgeScale = button ? 1.0 : diffusion;
        blur += edgeScale * room * band * (button ? 6.0 : 14.0);
        halo = max(halo, edgeScale * room * pool * 0.72 * (1.0 - smoothstep(0.0, margin, edge)));
    }
    float alpha = 1.0 - smoothstep(-blur, min(blur, margin), edge);
    // The Settings window can have less room beside the card than below it.
    float outside = max(-p.x, p.x - size.x);
    float fade = 1.0 - smoothstep(0.0, max(sideFade, 1.0), outside);
    vec4 fill = vec4(col, 1.0) * alpha;
    fragColor = (fill + vec4(accent.rgb, 1.0) * min(halo, 1.0) * (1.0 - alpha)) * fade * qt_Opacity;
}
