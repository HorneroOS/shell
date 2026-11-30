#version 440

// Single-pass wallpaper transition shader (Hornero Living Desktop).
// Blends `fromTex` -> `toTex` using one of five selectable modes:
//   0 = circular (aspect-correct radial reveal from origin)
//   1 = diagonal (angled wipe across the screen)
//   2 = aperture (6-blade iris reveal from origin)
//   3 = crossfade (linear opacity blend)
//   4 = scanline (Signal CRT/band scan reveal)

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float aspect;
    float originX;
    float originY;
    float feather;
    float mode;
};

layout(binding = 1) uniform sampler2D fromTex;
layout(binding = 2) uniform sampler2D toTex;

const float HEX_SECTOR = 1.0471975512;

void main()
{
    vec2 uv = qt_TexCoord0;
    vec4 src = texture(fromTex, uv);
    vec4 dst = texture(toTex, uv);

    float p = clamp(progress, 0.0, 1.0);
    if (p <= 0.0) {
        fragColor = src * qt_Opacity;
        return;
    }
    if (p >= 1.0) {
        fragColor = dst * qt_Opacity;
        return;
    }

    float f = max(0.001, feather);
    float asp = max(0.01, aspect);
    vec2 orig = vec2(clamp(originX, 0.0, 1.0), clamp(originY, 0.0, 1.0));
    int m = int(floor(mode + 0.5));

    float mixFactor = p;

    if (m == 0) {
        // Aspect-correct circular distance so ultrawide/portrait/HiDPI stay round.
        vec2 delta = vec2((uv.x - orig.x) * asp, uv.y - orig.y);
        float dist = length(delta);

        float d00 = length(vec2((0.0 - orig.x) * asp, 0.0 - orig.y));
        float d10 = length(vec2((1.0 - orig.x) * asp, 0.0 - orig.y));
        float d01 = length(vec2((0.0 - orig.x) * asp, 1.0 - orig.y));
        float d11 = length(vec2((1.0 - orig.x) * asp, 1.0 - orig.y));
        float maxR = max(max(d00, d10), max(d01, d11));

        float radius = mix(-f, maxR + f, p);
        mixFactor = 1.0 - smoothstep(radius - f, radius + f, dist);
    } else if (m == 1) {
        // Diagonal sweep weighted by origin direction.
        float dirX = orig.x <= 0.5 ? uv.x : (1.0 - uv.x);
        float dirY = orig.y <= 0.5 ? uv.y : (1.0 - uv.y);
        float diag = (dirX + dirY) * 0.5;
        float edge = mix(-f, 1.0 + f, p);
        mixFactor = 1.0 - smoothstep(edge - f, edge + f, diag);
    } else if (m == 2) {
        // Six-blade camera aperture iris from origin (aspect-correct).
        vec2 delta = vec2((uv.x - orig.x) * asp, uv.y - orig.y);
        float angle = atan(delta.y, delta.x);
        float blade = cos(floor(0.5 + angle / HEX_SECTOR) * HEX_SECTOR - angle);
        float apDist = length(delta) * mix(0.86, 1.0, blade);

        float d00 = length(vec2((0.0 - orig.x) * asp, 0.0 - orig.y));
        float d10 = length(vec2((1.0 - orig.x) * asp, 0.0 - orig.y));
        float d01 = length(vec2((0.0 - orig.x) * asp, 1.0 - orig.y));
        float d11 = length(vec2((1.0 - orig.x) * asp, 1.0 - orig.y));
        float maxR = max(max(d00, d10), max(d01, d11));

        float radius = mix(-f, maxR * 1.06 + f, p);
        mixFactor = 1.0 - smoothstep(radius - f, radius + f, apDist);
    } else if (m == 4) {
        // Quantized horizontal Signal scanline wipe.
        float band = floor(uv.y * 48.0) / 48.0;
        float scanPos = mix(uv.y, band, 0.35) + sin(uv.y * 180.0) * 0.006;
        float edge = mix(-f, 1.0 + f, p);
        mixFactor = 1.0 - smoothstep(edge - f, edge + f, scanPos);
    }

    fragColor = mix(src, dst, clamp(mixFactor, 0.0, 1.0)) * qt_Opacity;
}
