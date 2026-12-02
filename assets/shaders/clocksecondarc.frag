#version 440

// Clean-room Signal radial seconds sweep arc with trailing phosphor glow.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 arcColor;
    vec4 glowColor;
    vec2 size;
    float radius;
    float strokeWidth;
    float headAngle;
    float trailSpan;
};

const float TAU = 6.28318530718;

void main()
{
    vec2 res = max(size, vec2(1.0));
    vec2 p = qt_TexCoord0 * res - res * 0.5;
    float r = length(p);
    float halfW = max(0.75, strokeWidth * 0.5);

    float ringDist = abs(r - radius);
    float ringMask = 1.0 - smoothstep(halfW - 0.65, halfW + 0.65, ringDist);
    float haloMask = exp(-(ringDist * ringDist) / max(1.0, strokeWidth * strokeWidth * 3.2));

    // Clockwise angle starting at 12 o'clock (0..TAU).
    float theta = mod(atan(p.x, -p.y) + TAU, TAU);
    float head = mod(headAngle, TAU);
    if (head < 0.0)
        head += TAU;
    float backDist = mod(head - theta + TAU, TAU);
    float span = clamp(trailSpan, 0.05, TAU - 0.1);

    float inTrail = step(backDist, span);
    float trailFade = pow(clamp(1.0 - backDist / span, 0.0, 1.0), 1.65) * inTrail;

    // Anti-aliased phosphor pip at the leading second head.
    vec2 headPos = vec2(sin(head), -cos(head)) * radius;
    float headDist = length(p - headPos);
    float headDot = 1.0 - smoothstep(halfW + 0.25, halfW + 1.45, headDist);

    float coreAlpha = clamp(max(ringMask * trailFade * 0.9, headDot), 0.0, 1.0);
    float glowAlpha = clamp(haloMask * trailFade * 0.34, 0.0, 1.0);

    float ca = arcColor.a * coreAlpha;
    float ga = glowColor.a * glowAlpha;
    vec4 corePremul = vec4(arcColor.rgb * ca, ca);
    vec4 glowPremul = vec4(glowColor.rgb * ga, ga);
    fragColor = (corePremul + glowPremul * (1.0 - ca)) * qt_Opacity;
}
