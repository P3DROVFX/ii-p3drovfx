#version 440

// Ported from skwd-paper (MIT License, Copyright 2025-2026 liixini)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float style;
    float pad0;
    vec2 grid;
    vec2 pad1;
} ubuf;

layout(binding = 1) uniform sampler2D fromImage;
layout(binding = 2) uniform sampler2D toImage;

const float HELIX_LIFT_SPREAD = 0.16;
const float HELIX_FLY = 0.18;
const float HELIX_HOLD_END = 0.62;
const float HELIX_LAND_SPREAD = 0.16;

uint uh(uint x) {
    x ^= x >> 16u;
    x *= 0x7feb352du;
    x ^= x >> 15u;
    x *= 0x846ca68bu;
    x ^= x >> 16u;
    return x;
}

float hp(uint id, uint salt) {
    return float(uh(id * 0x9e3779b9u + salt * 0x85ebca6bu)) / 4294967296.0;
}

void main() {
    vec2 uvp = clamp(qt_TexCoord0, vec2(0.0), vec2(1.0));
    vec2 dc = uvp - 0.5;
    int gw = max(int(ubuf.grid.x + 0.5), 1);
    int gh = max(int(ubuf.grid.y + 0.5), 1);
    int gx = int(min(uvp.x * float(gw), float(gw) - 1.0));
    int gy = int(min(uvp.y * float(gh), float(gh) - 1.0));
    uint id = uint(gy * gw + gx);
    float h = hp(id, 1u);
    float nd = mix(
        clamp(max(abs(dc.x), abs(dc.y)) * 2.0, 0.0, 1.0),
        clamp(length(dc) * 1.4142136, 0.0, 1.0),
        0.25
    );
    float rim = pow(nd, 1.5);
    int u_style = int(ubuf.style + 0.5);
    float local;

    if (u_style == 7) {
        float lift = (uvp.x * 0.65 + h * 0.2) * 0.2895;
        float settle = 0.495 + 0.175 * uvp.x + 0.054 * h;
        local = (ubuf.progress - lift) / max(settle - lift, 0.02);
    } else if (u_style == 11) {
        float lift = mix(rim, h, 0.35) * HELIX_LIFT_SPREAD;
        float land = HELIX_HOLD_END + hp(id, 2u) * HELIX_LAND_SPREAD;
        local = (ubuf.progress - lift) / max(land + HELIX_FLY - lift, 0.02);
    } else if (u_style == 0 || u_style == 4) {
        float lift = ((1.0 - rim) * 0.65 + h * 0.2) * 0.2895;
        float settle = 0.495 + 0.175 * rim + 0.054 * h;
        local = (ubuf.progress - lift) / max(settle - lift, 0.02);
    } else {
        float start = (rim * 0.80 + h * 0.20) * 0.60;
        local = (ubuf.progress - start) / 0.40;
    }

    if (local <= 0.0) {
        fragColor = texture(fromImage, uvp) * ubuf.qt_Opacity;
    } else if (local >= 1.0) {
        fragColor = texture(toImage, uvp) * ubuf.qt_Opacity;
    } else {
        discard;
    }
}
