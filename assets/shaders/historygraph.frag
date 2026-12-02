#version 440

// Clean-room Signal GPU history graph shader (Hornero Shell).
// Plots up to 64 normalized samples packed in 4 mat4 uniforms with smooth
// horizontal scroll shift, anti-aliased polyline stroke, vertical fill
// gradient, and a crisp 4-division Signal graticule.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    mat4 samples0;
    mat4 samples1;
    mat4 samples2;
    mat4 samples3;
    vec4 lineColor;
    vec4 fillTopColor;
    vec4 fillBottomColor;
    vec4 gridColor;
    vec4 bgColor;
    vec2 size;
    float count;
    float capacity;
    float shift;
    float strokeWidth;
    float padX;
    float padY;
};

float getSample(int idx)
{
    int clamped = clamp(idx, 0, 63);
    int m = clamped >> 4;
    int rem = clamped & 15;
    int r = rem >> 2;
    int c = rem & 3;
    if (m == 0) return clamp(samples0[c][r], 0.0, 1.0);
    if (m == 1) return clamp(samples1[c][r], 0.0, 1.0);
    if (m == 2) return clamp(samples2[c][r], 0.0, 1.0);
    return clamp(samples3[c][r], 0.0, 1.0);
}

float distToSegment(vec2 p, vec2 a, vec2 b)
{
    vec2 pa = p - a;
    vec2 ba = b - a;
    float denom = dot(ba, ba);
    float h = denom > 1e-6 ? clamp(dot(pa, ba) / denom, 0.0, 1.0) : 0.0;
    return length(pa - ba * h);
}

vec4 overPremul(vec4 fg, vec4 bg)
{
    return fg + bg * (1.0 - fg.a);
}

void main()
{
    vec2 res = max(size, vec2(1.0));
    vec2 pos = qt_TexCoord0 * res;

    // Background well
    vec4 col = vec4(bgColor.rgb * bgColor.a, bgColor.a);

    // Subtle 4-division horizontal + 6-division vertical Signal graticule
    float gridXMask = 1.0 - smoothstep(0.0, 1.0, abs(pos.x - round(pos.x / (res.x / 6.0)) * (res.x / 6.0)));
    float gridYMask = 1.0 - smoothstep(0.0, 1.0, abs(pos.y - round(pos.y / (res.y / 4.0)) * (res.y / 4.0)));
    float innerGrid = step(2.0, pos.x) * step(pos.x, res.x - 2.0) * step(2.0, pos.y) * step(pos.y, res.y - 2.0);
    float gridMask = clamp(max(gridXMask, gridYMask) * 0.55 * innerGrid, 0.0, 1.0);
    float ga = gridColor.a * gridMask;
    col = overPremul(vec4(gridColor.rgb * ga, ga), col);

    int n = int(floor(count + 0.5));
    if (n >= 2) {
        float px0 = clamp(padX, 0.0, res.x * 0.2);
        float py0 = clamp(padY, 0.0, res.y * 0.25);
        float plotW = max(1.0, res.x - 2.0 * px0);
        float plotH = max(1.0, res.y - 2.0 * py0);
        float cap = max(2.0, capacity);
        float stepX = plotW / (cap - 1.0);
        float rightX = res.x - px0;
        float sh = clamp(shift, 0.0, 1.0);

        // Continuous index at pos.x: x(i) = rightX - ((n - 1 - i) + sh) * stepX
        float fIdx = float(n - 1) + sh - (rightX - pos.x) / stepX;
        int i0 = clamp(int(floor(fIdx)), 0, n - 2);
        int i1 = i0 + 1;

        float x0 = rightX - (float(n - 1 - i0) + sh) * stepX;
        float x1 = rightX - (float(n - 1 - i1) + sh) * stepX;
        float y0 = res.y - py0 - getSample(i0) * plotH;
        float y1 = res.y - py0 - getSample(i1) * plotH;

        float d = distToSegment(pos, vec2(x0, y0), vec2(x1, y1));
        if (i0 > 0) {
            float xm = rightX - (float(n - 1 - (i0 - 1)) + sh) * stepX;
            float ym = res.y - py0 - getSample(i0 - 1) * plotH;
            d = min(d, distToSegment(pos, vec2(xm, ym), vec2(x0, y0)));
        }
        if (i1 + 1 < n) {
            float xp = rightX - (float(n - 1 - (i1 + 1)) + sh) * stepX;
            float yp = res.y - py0 - getSample(i1 + 1) * plotH;
            d = min(d, distToSegment(pos, vec2(x1, y1), vec2(xp, yp)));
        }

        // Clipped fill under curve within plotted horizontal span
        float minX = rightX - (float(n - 1) + sh) * stepX;
        float xRange = smoothstep(max(px0, minX) - 0.75, max(px0, minX) + 0.75, pos.x)
                     * (1.0 - smoothstep(rightX - 0.75, rightX + 0.75, pos.x));

        float tSeg = clamp((pos.x - x0) / max(0.001, x1 - x0), 0.0, 1.0);
        float curveY = mix(y0, y1, tSeg);
        float underMask = smoothstep(curveY - 0.75, curveY + 0.75, pos.y)
                        * (1.0 - smoothstep(res.y - py0 - 0.75, res.y - py0 + 0.75, pos.y))
                        * xRange;
        float gradT = clamp((pos.y - curveY) / max(1.0, (res.y - py0) - curveY), 0.0, 1.0);
        vec4 fillCol = mix(fillTopColor, fillBottomColor, gradT);
        float fa = fillCol.a * underMask;
        col = overPremul(vec4(fillCol.rgb * fa, fa), col);

        float halfStroke = max(0.65, strokeWidth * 0.5);
        float strokeCov = (1.0 - smoothstep(halfStroke - 0.65, halfStroke + 0.65, d)) * xRange;
        float la = lineColor.a * strokeCov;
        col = overPremul(vec4(lineColor.rgb * la, la), col);
    }

    fragColor = col * qt_Opacity;
}
