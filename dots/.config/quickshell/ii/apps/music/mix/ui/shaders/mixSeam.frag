#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float cornerRadius;
    float gapWidth;
    float kind;      // 0=mix, 1=cut, 2=nomix, 3=pending
    float lead;
    float prevLead;
    float morph;     // 0=prev, 1=current
    float progress;  // <0 hidden, 0..1 playhead line
    vec4 deckAColor;
    vec4 deckBColor;
    vec4 gapColor;
    vec4 pendingColor;
    vec4 lineColor;
    mat4 a0;         // samples 0..15
    mat4 a1;         // samples 16..31
    mat4 a2;         // samples 32..47 (32..40 used)
    mat4 p0;         // previous samples 0..15
    mat4 p1;         // previous samples 16..31
    mat4 p2;         // previous samples 32..47 (32..40 used)
};

float roundedRectSdf(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float pickMat(mat4 m, int idx) {
    int col = idx / 4;
    int row = idx - col * 4;
    vec4 v = (col == 0) ? m[0] : ((col == 1) ? m[1] : ((col == 2) ? m[2] : m[3]));
    if (row == 0) return v.x;
    if (row == 1) return v.y;
    if (row == 2) return v.z;
    return v.w;
}

float getSample(int i) {
    int k = (i < 0) ? 0 : ((i > 40) ? 40 : i);
    float cur = (k < 16) ? pickMat(a0, k) : ((k < 32) ? pickMat(a1, k - 16) : pickMat(a2, k - 32));
    if (morph >= 0.999) return cur;
    float prv = (k < 16) ? pickMat(p0, k) : ((k < 32) ? pickMat(p1, k - 16) : pickMat(p2, k - 32));
    return mix(prv, cur, morph);
}

float sampleCurve(float t) {
    float idx = clamp(t, 0.0, 1.0) * 40.0;
    int i0 = int(floor(idx));
    int i1 = (i0 + 1 > 40) ? 40 : (i0 + 1);
    float f = idx - float(i0);
    return mix(getSample(i0), getSample(i1), f);
}

// Exact emenda() formula from proto/MixPlaylist.dc.html
float emendaY(float s, float h) {
    return (h + 2.0) * (1.0 - s) - ((s > 0.98) ? 2.0 : 0.0);
}

void main() {
    vec2 px = qt_TexCoord0 * size;
    float r = min(cornerRadius, 0.5 * min(size.x, size.y));
    float dBox = roundedRectSdf(px - 0.5 * size, 0.5 * size, r);
    float aBox = 1.0 - smoothstep(-0.6, 0.6, dBox);
    if (aBox <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 col = pendingColor;
    if (kind > 2.5) {
        float dBar = max(abs(px.y - 0.5 * size.y) - 1.0, abs(px.x - 0.5 * size.x) - max(6.0, 0.5 * size.x - 8.0));
        float aBar = 1.0 - smoothstep(-0.6, 0.6, dBar);
        col = mix(pendingColor, lineColor, aBar * 0.45);
    } else if (kind > 1.5) {
        // nomix: two blocks with 10 px center gap, flat inner edges, rounded outer corners
        if (abs(px.x - 0.5 * size.x) < 5.0) {
            fragColor = vec4(0.0);
            return;
        }
        col = (px.x < 0.5 * size.x) ? deckAColor : deckBColor;
    } else if (kind > 0.5) {
        float dx = px.x - 0.5 * size.x;
        float hg = 0.5 * gapWidth;
        col = mix(deckAColor, deckBColor, smoothstep(-0.6, 0.6, dx));
        col = mix(col, gapColor, 1.0 - smoothstep(hg - 0.6, hg + 0.6, abs(dx)));
    } else {
        float effLead = mix(prevLead, lead, morph);
        float span = max(1e-3, 1.0 - 2.0 * effLead);
        float u = (qt_TexCoord0.x - effLead) / span;
        float eps = 0.5 / max(size.x, 1.0);
        float s0 = sampleCurve(u);
        float sL = sampleCurve(u - eps / span);
        float sR = sampleCurve(u + eps / span);

        float cy = emendaY(s0, size.y);
        float cyL = emendaY(sL, size.y);
        float cyR = emendaY(sR, size.y);
        float hg = 0.5 * gapWidth;

        if (u <= -eps / span) {
            col = deckAColor;
        } else if (u >= 1.0 + eps / span) {
            col = deckBColor;
        } else {
            float dy = cyR - cyL;
            float dist = (px.y - cy) / sqrt(1.0 + dy * dy);
            float tB = smoothstep(-0.6, 0.6, dist);
            float aGap = 1.0 - smoothstep(hg - 0.55, hg + 0.55, abs(dist));
            // Keep sharp step segments strictly vertical with full gap width
            if (abs(dy) > 4.0) {
                float yLo = min(cyL, cyR) - hg;
                float yHi = max(cyL, cyR) + hg;
                if (px.y >= yLo && px.y <= yHi) {
                    aGap = max(aGap, 1.0);
                }
            }
            col = mix(deckAColor, deckBColor, tB);
            col = mix(col, gapColor, aGap);
        }
    }

    if (progress >= 0.0 && progress <= 1.0 && kind < 2.5) {
        float dp = abs(px.x - progress * size.x);
        col = mix(col, lineColor, (1.0 - smoothstep(0.6, 1.25, dp)) * 0.85);
    }

    fragColor = col * (aBox * qt_Opacity);
}
