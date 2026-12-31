#version 440

// Single-pass wallpaper transition shader (Hornero Living Desktop).
// Blends `fromTex` -> `toTex` using one of ten selectable modes:
//   0 = circular (aspect-correct radial reveal from origin)
//   1 = diagonal (angled wipe across the screen)
//   2 = aperture (6-blade iris reveal from origin)
//   3 = crossfade (linear opacity blend)
//   4 = scanline (Signal CRT/band scan reveal)
//   5 = iris (centered radial iris expand from screen center)
//   6 = wipe (crisp directional horizontal sweep with Signal scan edge)
//   7 = zoom (subtle cinematic zoom-crossfade 1.06 -> 1.0)
//   8 = curtain (vertical split reveal from horizontal center outward)
//   9 = fade-black (cinema dip-to-black crossfade)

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
    } else if (m == 5) {
        // Centered radial iris expand from screen center (0.5, 0.5).
        vec2 centerDelta = vec2((uv.x - 0.5) * asp, uv.y - 0.5);
        float dist = length(centerDelta);
        float maxR = length(vec2(0.5 * asp, 0.5));
        float radius = mix(-f, maxR + f, p);
        mixFactor = 1.0 - smoothstep(radius - f, radius + f, dist);
    } else if (m == 6) {
        // Crisp directional horizontal sweep with subtle Signal scan edge.
        float dirX = orig.x <= 0.5 ? uv.x : (1.0 - uv.x);
        float edge = mix(-f, 1.0 + f, p);
        mixFactor = 1.0 - smoothstep(edge - f, edge + f, dirX);
        float edgeBand = exp(-pow((dirX - edge) / max(0.008, f * 0.45), 2.0)) * sin(p * 3.14159265);
        vec4 blended = mix(src, dst, clamp(mixFactor, 0.0, 1.0));
        blended.rgb += vec3(0.08, 0.11, 0.12) * edgeBand;
        fragColor = clamp(blended, 0.0, 1.0) * qt_Opacity;
        return;
    } else if (m == 7) {
        // Subtle cinematic zoom-crossfade (incoming settles 1.06 -> 1.0).
        float zoomIn = mix(1.06, 1.0, p);
        float zoomOut = mix(1.0, 0.985, p);
        vec2 uvDst = (uv - 0.5) / zoomIn + 0.5;
        vec2 uvSrc = (uv - 0.5) / zoomOut + 0.5;
        vec4 sZoom = texture(fromTex, clamp(uvSrc, 0.0, 1.0));
        vec4 dZoom = texture(toTex, clamp(uvDst, 0.0, 1.0));
        fragColor = mix(sZoom, dZoom, smoothstep(0.0, 1.0, p)) * qt_Opacity;
        return;
    } else if (m == 8) {
        // Vertical split curtain reveal from horizontal center outward.
        float splitDist = abs(uv.x - 0.5) * 2.0;
        float edge = mix(-f, 1.0 + f, p);
        mixFactor = 1.0 - smoothstep(edge - f, edge + f, splitDist);
    } else if (m == 9) {
        // Cinema dip-to-black crossfade.
        if (p < 0.5) {
            float fadeOut = 1.0 - smoothstep(0.0, 0.45, p);
            fragColor = vec4(src.rgb * fadeOut, src.a) * qt_Opacity;
        } else {
            float fadeIn = smoothstep(0.55, 1.0, p);
            fragColor = vec4(dst.rgb * fadeIn, dst.a) * qt_Opacity;
        }
        return;
    }

    fragColor = mix(src, dst, clamp(mixFactor, 0.0, 1.0)) * qt_Opacity;
}
