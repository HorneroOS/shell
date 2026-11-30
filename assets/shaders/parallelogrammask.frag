#version 440

// Crisp anti-aliased SDF parallelogram clipping mask (Hornero Living Desktop).
// Clips, optionally dims, and draws a crisp inner border in a single pass
// with zero extra FBOs.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 borderColor;
    vec2 size;
    float skew;
    float cornerRadius;
    float borderWidth;
    float dimAmount;
};

layout(binding = 1) uniform sampler2D source;

void main()
{
    vec2 res = max(size, vec2(1.0));
    vec2 p = (qt_TexCoord0 - 0.5) * res;

    float k = clamp(skew, -0.8, 0.8);
    float halfH = res.y * 0.5;
    float skewOffset = abs(k) * halfH;
    float halfW = max(1.0, res.x * 0.5 - skewOffset);
    float r = clamp(cornerRadius, 0.0, min(halfW, halfH));

    // Shear into local box space and normalize horizontal distance by edge normal.
    vec2 q = vec2(p.x + k * p.y, p.y);
    vec2 d = abs(q) - vec2(halfW - r, halfH - r);
    float invScale = inversesqrt(1.0 + k * k);
    vec2 dp = vec2(d.x * invScale, d.y);
    float sdf = length(max(dp, 0.0)) + min(max(dp.x, dp.y), 0.0) - r;

    float mask = 1.0 - smoothstep(-0.75, 0.75, sdf);
    if (mask <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 tex = texture(source, qt_TexCoord0);
    float dim = clamp(dimAmount, 0.0, 1.0);
    vec4 content = vec4(tex.rgb * (1.0 - dim), tex.a);

    float bw = max(0.0, borderWidth);
    vec4 outCol = content;
    if (bw > 0.0 && borderColor.a > 0.0) {
        float innerMask = 1.0 - smoothstep(-bw - 0.75, -bw + 0.75, sdf);
        float borderMask = clamp(mask - innerMask, 0.0, 1.0);
        // borderColor is premultiplied by Qt Quick.
        outCol = content * (1.0 - borderMask * borderColor.a) + borderColor * borderMask;
    }

    fragColor = outCol * mask * qt_Opacity;
}
