#version 440

// Circular liquid meniscus gauge shader (Hornero Living Desktop).
// Anti-aliased circular well + dual-sine meniscus wave + subtle crest highlight.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 fillColor;
    vec4 crestColor;
    vec4 bgColor;
    vec4 borderColor;
    vec2 size;
    float level;
    float phase;
    float amplitude;
    float muted;
};

const float TAU = 6.28318530718;

vec4 over(vec4 fg, vec4 bg, float cov)
{
    vec4 f = fg * cov;
    return f + bg * (1.0 - f.a);
}

void main()
{
    vec2 res = max(size, vec2(1.0));
    float minDim = min(res.x, res.y);
    vec2 center = res * 0.5;
    vec2 pos = qt_TexCoord0 * res;

    float outerR = max(1.0, minDim * 0.5 - 0.75);
    float dist = length(pos - center) - outerR;
    float circleMask = 1.0 - smoothstep(-0.75, 0.75, dist);
    if (circleMask <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    float borderW = 1.5;
    float innerMask = 1.0 - smoothstep(-borderW - 0.75, -borderW + 0.75, dist);
    float borderMask = clamp(circleMask - innerMask, 0.0, 1.0);

    float lvl = clamp(level, 0.0, 1.0);
    float muteFactor = clamp(muted, 0.0, 1.0);
    float edgeTaper = smoothstep(0.0, 0.06, lvl) * (1.0 - smoothstep(0.94, 1.0, lvl));
    float amp = max(0.0, amplitude) * edgeTaper * (1.0 - muteFactor * 0.7);

    float w1 = sin(qt_TexCoord0.x * TAU * 1.4 + phase);
    float w2 = cos(qt_TexCoord0.x * TAU * 2.3 - phase * 1.35) * 0.45;
    float waveY = lvl + (w1 + w2) * amp;

    // Qt Quick texture coords have y = 0 at top, y = 1 at bottom.
    float hNorm = 1.0 - qt_TexCoord0.y;
    float px = 1.0 / max(1.0, minDim);

    float liquidMask = 0.0;
    if (lvl >= 0.9999) {
        liquidMask = 1.0;
    } else if (lvl > 0.0001) {
        liquidMask = 1.0 - smoothstep(waveY - px * 0.85, waveY + px * 0.85, hNorm);
    }

    float crestBand = 0.0;
    if (lvl > 0.001 && lvl < 0.999) {
        crestBand = smoothstep(waveY - px * 4.0, waveY - px * 0.5, hNorm) * liquidMask;
        crestBand *= (1.0 - muteFactor * 0.65);
    }

    vec4 liq = mix(fillColor, crestColor, crestBand * 0.85);
    vec4 interior = over(liq, bgColor, liquidMask);
    vec4 col = over(borderColor, interior, borderMask);

    fragColor = col * circleMask * qt_Opacity;
}
