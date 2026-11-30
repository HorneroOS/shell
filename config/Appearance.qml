pragma Singleton

import Quickshell
import QtQuick

// Shorthand for the appearance tokens: `Appearance.xxx` instead of
// `Config.appearance.xxx`. Motion tokens (RFC 0001 §3.6 + amendment 1)
// are derived here from the persisted knobs and are not user settings.
Singleton {
    readonly property AppearanceConfig.Rounding rounding: Config.appearance.rounding
    readonly property AppearanceConfig.Spacing spacing: Config.appearance.spacing
    readonly property AppearanceConfig.Padding padding: Config.appearance.padding
    readonly property AppearanceConfig.FontStuff font: Config.appearance.font
    readonly property Motion anim: Motion {}
    readonly property AppearanceConfig.Transparency transparency: Config.appearance.transparency

    component Curves: QtObject {
        property bool spatial: true
        property string motionProfile: "balanced"
        // Unknown values fall back to the factory "smooth" style; the old
        // "bouncy" (8-11 % overshoot, above every ceiling) now reads as
        // "lively", capped at 6 %. Non-spatial profiles (Performance, Focus,
        // Reduced Motion) fall back to "snappy" (0 % overshoot).
        readonly property string style: {
            if (!spatial)
                return "snappy";
            const s = Config.appearance.anim.curveStyle;
            const normalized = s === "bouncy" ? "lively" : (["smooth", "snappy", "lively"].includes(s) ? s : "smooth");
            if (motionProfile === "expressive" && normalized === "smooth")
                return "lively";
            return normalized;
        }
        readonly property list<real> standard: [0.2, 0, 0, 1, 1, 1]
        readonly property list<real> enter: [0.05, 0.7, 0.1, 1, 1, 1]
        readonly property list<real> exit: [0.3, 0, 1, 1, 1, 1]
        readonly property list<real> sweep: [0.65, 0, 0.35, 1, 1, 1]
        // Overshoot for spatial motion only: position, size, shape. Never
        // for opacity or colour. Factory "smooth" stays <= 4 %; "lively" is
        // the instrument-needle spring, <= 6 % (Signal visual language §11).
        readonly property list<real> settleSmooth: [0.32, 1.24, 0.42, 1, 1, 1]
        readonly property list<real> settleFastSmooth: [0.34, 1.3, 0.5, 1, 1, 1]
        readonly property list<real> settleLively: [0.3, 1.4, 0.4, 1, 1, 1]
        readonly property list<real> settleFastLively: [0.34, 1.42, 0.5, 1, 1, 1]
        readonly property list<real> settle: style === "snappy" ? standard : style === "lively" ? settleLively : settleSmooth
        readonly property list<real> settleFast: style === "snappy" ? standard : style === "lively" ? settleFastLively : settleFastSmooth
        // Peak overshoot of the active settle curves, as a fraction of the
        // travel (sampled from the beziers above; tests keep them honest).
        readonly property real settleOvershoot: style === "snappy" ? 0 : style === "lively" ? 0.053 : 0.019
        readonly property real settleFastOvershoot: style === "snappy" ? 0 : style === "lively" ? 0.058 : 0.03
    }

    component Motion: QtObject {
        id: motion

        // Motion level of the active experience mode (Signal Visual
        // Language §11.3: full | standard | reduced | off), set by
        // services/Experience.qml. appearance.reducedMotion or the system
        // preference force `off` regardless of the mode.
        property string level: "standard"
        readonly property string motionProfile: {
            if (Config.appearance.reducedMotion || SystemMotion.reduced || level === "off")
                return "reduced";
            const p = Config.appearance.motionProfile;
            return ["expressive", "balanced", "performance", "reduced"].includes(p) ? p : "balanced";
        }
        readonly property string effectiveLevel: (Config.appearance.reducedMotion || SystemMotion.reduced) ? "off" : motionProfile === "reduced" ? "off" : level === "off" ? "off" : level === "reduced" ? "reduced" : motionProfile === "performance" ? "reduced" : motionProfile === "expressive" ? "full" : (["full", "standard", "reduced", "off"].includes(level) ? level : "standard")
        // True when every duration is zero (only capped fades remain).
        readonly property bool reduced: effectiveLevel === "off"
        // Spatial motion (morph, stagger, settle overshoot) only at the
        // full and standard levels; at `reduced` components keep a short
        // 4 px move + fade and pick `standard` over the settle curves.
        readonly property bool spatial: effectiveLevel === "full" || effectiveLevel === "standard"
        readonly property real profileScale: motionProfile === "expressive" ? 1.15 : motionProfile === "performance" ? 0.6 : motionProfile === "reduced" ? 0 : 1.0
        readonly property real ambientIntensity: (reduced || effectiveLevel === "reduced") ? 0.0 : motionProfile === "expressive" ? 1.0 : motionProfile === "balanced" ? 0.6 : 0.0
        readonly property int themeTransitionMs: reduced ? 0 : Math.round((motionProfile === "expressive" ? 420 : motionProfile === "balanced" ? 320 : 160) * Math.max(0, Config.appearance.anim.durations.scale))
        readonly property int wallpaperRevealMs: reduced ? 0 : Math.round((motionProfile === "expressive" ? 700 : motionProfile === "balanced" ? 600 : 280) * Math.max(0, Config.appearance.anim.durations.scale))
        readonly property real mediaGifSpeedAdjustment: Config.appearance.anim.mediaGifSpeedAdjustment
        readonly property real sessionGifSpeed: Config.appearance.anim.sessionGifSpeed
        readonly property Curves curves: Curves {
            spatial: motion.spatial
            motionProfile: motion.motionProfile
        }
        readonly property real trailRatio: Math.max(1.0, Math.min(2.5, Config.appearance.anim.trailRatio))
        readonly property real _scale: Math.max(0, Config.appearance.anim.durations.scale) * profileScale
        // `full` and `standard` share timings (§11.3); `performance` already
        // applies `profileScale: 0.6` (avoid double-scaling unless Focus also
        // requests `level === "reduced"`); `reduced` halves them; `off` zeroes them.
        readonly property real _k: reduced ? 0 : (motionProfile === "performance" && level !== "reduced") ? _scale : effectiveLevel === "reduced" ? _scale * 0.5 : _scale
        // Durations in ms. Reduced motion zeroes every duration; opacity
        // cross-fades use `fade`, which stays at most 90 ms. A plain map
        // because `short` is not a legal property name on every Qt parser.
        readonly property var durations: ({
                "scale": motion._scale,
                "quick": Math.round(90 * motion._k),
                "short": Math.round(160 * motion._k),
                "medium": Math.round(240 * motion._k),
                "long": Math.round(360 * motion._k),
                "scan": Math.round(480 * motion._k),
                "settleFast": Math.round(220 * motion._k),
                "settle": Math.round(320 * motion._k),
                "fade": motion.reduced ? 90 : Math.round(90 * motion._k)
            })
    }
}
