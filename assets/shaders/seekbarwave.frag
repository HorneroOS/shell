#version 440

// Clean-room Signal waveform seekbar shader (Hornero Shell).
// Renders a flat Signal track for the unplayed region and a smoothly tapered
// dual-harmonic carrier wave for the played region when amplitude > 0.
// When paused or under reduced motion, amplitude decays to 0 -> flat bar.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 waveColor;
    vec4 glowColor;
    vec4 trackColor;
    vec2 size;
    float progress;
    float phase;
    float amplitude;
    float strokeWidth;
    float wavelength;
    float pad;
    float available;
};

const float TAU = 6.28318530718;

float sampleWaveY(float x, float startX, float endX, float cy, float amp, float wl)
{
    float span = max(1.0, endX - startX);
    float edgeIn = smoothstep(startX, startX + min(18.0, span * 0.25), x);
    float edgeOut = 1.0 - smoothstep(endX - min(14.0, span * 0.2), endX, x);
    float taper = edgeIn * edgeOut;
    float u = (x - startX) / max(8.0, wl);
    float w = sin(u * TAU - phase) + 0.28 * sin(u * TAU * 1.8 + phase * 0.65);
    return cy + w * amp * taper;
}

void main()
{
    vec2 res = max(size, vec2(1.0));
    vec2 pos = qt_TexCoord0 * res;

    float p = clamp(pad, 0.0, res.x * 0.25);
    float span = max(1.0, res.x - 2.0 * p);
    float prog = clamp(progress, 0.0, 1.0);
    float endX = p + span * prog;
    float cy = res.y * 0.5;

    float halfW = max(0.75, strokeWidth * 0.5);
    float trackHalf = max(0.6, halfW * 0.65);

    // Unplayed flat Signal track from endX to (res.x - p).
    float trackStartX = prog > 0.001 ? endX : p;
    float trackXMask = smoothstep(trackStartX - 0.75, trackStartX + 0.75, pos.x)
                     * (1.0 - smoothstep(res.x - p - 0.75, res.x - p + 0.75, pos.x));
    float trackDist = abs(pos.y - cy);
    float trackCov = (1.0 - smoothstep(trackHalf - 0.65, trackHalf + 0.65, trackDist)) * trackXMask;

    // Played waveform (or flat bar when amp <= 0).
    float playedCov = 0.0;
    float glowCov = 0.0;
    if (available > 0.5 && prog > 0.001) {
        float amp = max(0.0, amplitude);
        float wl = max(10.0, wavelength);
        float yC = sampleWaveY(pos.x, p, endX, cy, amp, wl);
        float yL = sampleWaveY(pos.x - 1.0, p, endX, cy, amp, wl);
        float yR = sampleWaveY(pos.x + 1.0, p, endX, cy, amp, wl);
        float slope = (yR - yL) * 0.5;
        float dist = abs(pos.y - yC) * inversesqrt(1.0 + slope * slope);

        float xMask = smoothstep(p - 0.75, p + 0.75, pos.x)
                    * (1.0 - smoothstep(endX - 0.75, endX + 0.75, pos.x));
        playedCov = (1.0 - smoothstep(halfW - 0.65, halfW + 0.65, dist)) * xMask;

        if (amp > 0.01) {
            glowCov = exp(-(dist * dist) / max(1.0, strokeWidth * strokeWidth * 2.2))
                    * xMask * clamp(amp / max(1.0, res.y * 0.25), 0.0, 1.0) * 0.35;
        }
    }

    vec4 base = vec4(trackColor.rgb * (trackColor.a * trackCov), trackColor.a * trackCov);
    // Exact premultiplied compositing for glow + wave over track.
    float ga = clamp(glowColor.a * glowCov, 0.0, 1.0);
    vec4 glowPremul = vec4(glowColor.rgb * ga, ga);
    vec4 bg = glowPremul + base * (1.0 - ga);

    float wa = clamp(waveColor.a * playedCov, 0.0, 1.0);
    vec4 wavePremul = vec4(waveColor.rgb * wa, wa);
    fragColor = (wavePremul + bg * (1.0 - wa)) * qt_Opacity;
}
