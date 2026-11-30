pragma Singleton

import qs.config
import Quickshell
import QtQuick

// Motion-level resolution and the shared choreography timings (RFC 0001
// §3.6, Signal visual language §11). Every animated surface reads its
// durations and switches from here, so one level change re-times the
// whole shell and no surface carries its own numbers.
//
// Levels (visual language §11.3):
//   full      Signal mode       everything
//   standard  Everyday, Studio  everything (same timings as full)
//   reduced   Focus, low power  no morph, no stagger; 4 px travel + fade
//   off       Gaming, reduced   instant; opacity fades capped at 90 ms
//
// The level itself lives in Appearance.anim (set by services/Experience
// from the active experience mode); appearance.reducedMotion and the
// system preference force `off` there, as the RFC requires.
Singleton {
    id: root

    readonly property string level: Appearance.anim.effectiveLevel
    readonly property string motionProfile: Appearance.anim.motionProfile

    // Feature switches.
    readonly property bool spatial: Appearance.anim.spatial
    readonly property bool morph: (level === "full" || level === "standard") && motionProfile !== "performance" && motionProfile !== "reduced"
    readonly property bool stagger: morph
    readonly property bool travel: level !== "off"
    readonly property bool animated: level !== "off"
    readonly property bool reducedMotion: Appearance.anim.reduced
    readonly property real ambientIntensity: Appearance.anim.ambientIntensity
    readonly property bool ambientActive: animated && ambientIntensity > 0
    readonly property int themeTransitionMs: Appearance.anim.themeTransitionMs
    readonly property int wallpaperRevealMs: Appearance.anim.wallpaperRevealMs

    // User duration scale * profileScale (derived in Appearance.anim.durations.scale).
    readonly property real _scale: Math.max(0, Appearance.anim.durations.scale)
    readonly property real _factor: (motionProfile === "performance" && Appearance.anim.level !== "reduced") ? _scale : (level === "reduced" ? _scale * 0.5 : _scale)

    function _ms(base: real): int {
        return animated ? Math.round(base * _factor) : 0;
    }

    // Shared Signal motion tokens (editorial & welcome choreography).
    readonly property int instantMs: 90
    readonly property int microMs: 160
    readonly property int standardMs: 240
    readonly property int sceneMs: 320
    readonly property int arrivalMs: 360
    readonly property int staggerMs: 40
    readonly property real sceneTravelPx: 16
    readonly property int reducedFadeMs: 90

    function effectiveDuration(ms: int, reduced: var): int {
        const isReduced = (reduced === true) || Appearance.anim.reduced || !animated;
        if (isReduced)
            return 0;
        return Math.max(0, Math.round(ms * _factor));
    }

    function effectiveTravel(px: real, reduced: var): real {
        const isReduced = (reduced === true) || Appearance.anim.reduced || !travel;
        if (isReduced)
            return 0;
        return morph ? px : (px < 0 ? Math.max(px, -scanTravel) : Math.min(px, scanTravel));
    }

    // Spatial durations (0 when off).
    readonly property int quick: _ms(90)
    readonly property int brief: _ms(160)
    readonly property int medium: _ms(240)
    readonly property int dataMs: _ms(260)
    readonly property int extended: _ms(360)
    readonly property int scan: _ms(480)
    readonly property int settle: morph ? _ms(320) : 0
    readonly property int settleFast: morph ? _ms(220) : 0
    // Opacity cross-fades survive every level, capped at 90 ms when off.
    readonly property int fade: animated ? Math.round(90 * _factor) : 90
    readonly property int fadeIn: animated ? _ms(160) : 90

    // Scan-in (RFC §3.6): clip from the anchor edge plus travel and fade.
    readonly property real scanTravel: travel ? 4 : 0
    readonly property real exitTravel: travel ? 4 : 0
    readonly property int staggerStep: stagger ? _ms(24) : 0
    readonly property int staggerStart: stagger ? _ms(60) : 0
    readonly property int staggerMax: 8
    // Fine stagger for dense result lists (launcher rows, §11.2): 16 ms
    // apart, at most six rows.
    readonly property int staggerStepFine: stagger ? _ms(16) : 0
    readonly property int staggerMaxFine: 6

    // Leading/trailing asymmetry (§11): an indicator's leading edge moves
    // with the plain duration, its trailing edge with trail(ms), so it
    // stretches toward the target and catches up. Only at full/standard;
    // reduced and off move both edges together.
    readonly property real trailRatio: Math.max(1, Math.min(2.5, Appearance.anim.trailRatio))

    // Hover intent (RFC §4 rule 6). Timing of intent, not of motion: it
    // stays the same at every level.
    readonly property int hoverOpenDelay: 120
    readonly property int hoverCloseGrace: 240

    readonly property var curves: Appearance.anim.curves

    // Frame duration for an anchored surface opening. Hover opens use the
    // quicker settle without stagger (visual language §11.1 rule 6).
    function frameDuration(hover: bool): int {
        return hover ? settleFast : settle;
    }

    function frameCurve(hover: bool): var {
        return hover ? curves.settleFast : curves.settle;
    }

    function lead(ms: int): int {
        return ms;
    }

    function trail(ms: int): int {
        return morph ? Math.round(ms * trailRatio) : ms;
    }

    // Row `index` start delay for a staggered reveal (at most `max` rows
    // stagger, eight by default; later rows start with the last one).
    function rowDelay(index: int, step: int, max: int): int {
        if (!stagger)
            return 0;
        const s = step === undefined || step < 0 ? staggerStep : step;
        const m = max === undefined || max < 1 ? staggerMax : max;
        return staggerStart + Math.min(Math.max(0, index), m - 1) * s;
    }
}
