pragma Singleton

import qs.config
import qs.services
import Quickshell
import QtQuick

// Personality-aware visual decoration tokens layered cleanly over
// Signal.palette, Atmosphere, and Appearance.personality. Data and physics
// components read pure visual uniforms here while keeping .frag shaders
// purely mathematical and respecting reducedMotion / highContrast overrides.
Singleton {
    id: root

    readonly property var personality: Appearance.personality
    readonly property string personalityId: personality.id
    readonly property var effectiveRounding: personality.effectiveRounding
    readonly property int borderWidth: Config.appearance.highContrast ? 1 : personality.borderWidth
    readonly property color borderColor: (Config.appearance.highContrast || personalityId === "neo" || personalityId === "arcade")
        ? Signal.palette.ruleStrong
        : Signal.palette.rule

    readonly property real strokeWidth: {
        switch (personalityId) {
        case "signal":
            return 2.2;
        case "kawaii":
            return 2.4;
        case "quiet":
            return 1.6;
        case "neo":
            return 1.8;
        case "arcade":
            return 2.5;
        default: // "cozy"
            return 2.0;
        }
    }

    readonly property real glowWeight: {
        if (Config.appearance.highContrast || Signal.light || Appearance.anim.reduced)
            return 0.0;
        let base;
        switch (personalityId) {
        case "signal":
            base = 0.85;
            break;
        case "kawaii":
            base = 0.70;
            break;
        case "quiet":
            base = 0.25;
            break;
        case "neo":
            base = 0.90;
            break;
        case "arcade":
            base = 1.0;
            break;
        default: // "cozy"
            base = 0.55;
            break;
        }
        const powerFactor = Atmosphere.lowPower ? 0.35 : 1.0;
        return Math.max(0.0, Math.min(1.0, base * Signal.glowIntensity * powerFactor));
    }

    readonly property real crestContrast: {
        if (Config.appearance.highContrast)
            return 1.0;
        let base;
        switch (personalityId) {
        case "signal":
            base = 0.85;
            break;
        case "kawaii":
            base = 0.90;
            break;
        case "quiet":
            base = 0.55;
            break;
        case "neo":
            base = 0.95;
            break;
        case "arcade":
            base = 1.0;
            break;
        default: // "cozy"
            base = 0.75;
            break;
        }
        return Signal.light ? Math.min(1.0, base * 0.9) : base;
    }

    readonly property int cornerRadius: effectiveRounding.small

    // Distinct per-personality surface, card, and well radii so switching
    // personality visibly reshapes desktop geometry (Cozy warm ceramic,
    // Kawaii plush rounded, Signal crisp bezel, Quiet architectural,
    // Neo sharp chamfer, Arcade crisp pixel) while scaling with rounding.scale.
    readonly property int surfaceRadius: {
        const s = Math.max(0, Config.appearance.rounding.scale);
        switch (personalityId) {
        case "signal":
            return Math.round(3 * s);
        case "kawaii":
            return Math.round(18 * s);
        case "quiet":
            return Math.round(10 * s);
        case "neo":
            return Math.round(2 * s);
        case "arcade":
            return 0;
        default: // "cozy"
            return Math.round(14 * s);
        }
    }

    readonly property int cardRadius: {
        const s = Math.max(0, Config.appearance.rounding.scale);
        switch (personalityId) {
        case "signal":
            return Math.round(3 * s);
        case "kawaii":
            return Math.round(16 * s);
        case "quiet":
            return Math.round(8 * s);
        case "neo":
            return Math.round(2 * s);
        case "arcade":
            return 0;
        default: // "cozy"
            return Math.round(12 * s);
        }
    }

    readonly property int wellRadius: {
        const s = Math.max(0, Config.appearance.rounding.scale);
        switch (personalityId) {
        case "signal":
            return Math.round(3 * s);
        case "kawaii":
            return Math.round(12 * s);
        case "quiet":
            return Math.round(6 * s);
        case "neo":
            return Math.round(2 * s);
        case "arcade":
            return 0;
        default: // "cozy"
            return Math.round(8 * s);
        }
    }

    // Typography & instrumentation chrome semantics: Signal / Neo / Arcade
    // keep technical monospace channel eyebrows and discrete instrumentation;
    // Cozy / Kawaii / Quiet adopt warm, human, distraction-free language.
    readonly property bool isTechnical: personalityId === "signal" || personalityId === "neo" || personalityId === "arcade"
    readonly property bool showChannelNumbers: isTechnical
    readonly property bool uppercaseEyebrows: isTechnical
    readonly property bool monoEyebrows: isTechnical
    readonly property bool showRegistrationTick: isTechnical
    readonly property bool showDimensionTicks: isTechnical

    readonly property string meterStyle: {
        switch (personalityId) {
        case "signal":
        case "neo":
            return "segments";
        case "arcade":
            return "stepped";
        case "quiet":
            return "hairline";
        default: // "cozy", "kawaii"
            return "pill";
        }
    }

    readonly property bool showGraticule: personalityId !== "quiet" && personalityId !== "kawaii"
    readonly property real graticuleOpacity: {
        if (!showGraticule)
            return 0.0;
        return personalityId === "cozy" ? 0.25 : 0.70;
    }

    readonly property string headerAccentGlyph: (!Config.appearance.highContrast && personalityId === "kawaii") ? "✦ " : ""

    readonly property color softBorderColor: {
        if (Config.appearance.highContrast || personalityId === "neo" || personalityId === "arcade")
            return Signal.palette.ruleStrong;
        if (personalityId === "kawaii")
            return Qt.tint(Signal.palette.rule, Qt.alpha(Signal.palette.signal, 0.28));
        if (personalityId === "cozy")
            return Qt.tint(Signal.palette.rule, Qt.alpha(Signal.palette.signal, 0.12));
        return Signal.palette.rule;
    }

    readonly property real scanlineIntensity: {
        if (Config.appearance.highContrast || Signal.light || !Atmosphere.allowed || Atmosphere.lowPower)
            return 0.0;
        if (!Config.appearance.atmosphere.enabled && !Experience.scanlines)
            return 0.0;
        const scanBias = Math.max(0.0, Math.min(1.0, personality.atmosphereBias.scanlines ?? 0.0));
        const persScan = 0.06 * scanBias;
        const userScan = Atmosphere.levels.scanlines;
        const modeFloor = Experience.scanlines ? 0.04 : 0.0;
        return Math.max(0.0, Math.min(0.12, Math.max(userScan, modeFloor, persScan)));
    }

    readonly property string trackStyle: {
        switch (personalityId) {
        case "signal":
            return "calibrated";
        case "kawaii":
            return "soft";
        case "quiet":
            return "hairline";
        case "neo":
            return "bezel";
        case "arcade":
            return "stepped";
        default: // "cozy"
            return "smooth";
        }
    }

    readonly property real bevelOpacity: {
        if (Config.appearance.highContrast)
            return 0.0;
        let base;
        switch (personalityId) {
        case "signal":
            base = 0.22;
            break;
        case "kawaii":
            base = 0.24;
            break;
        case "quiet":
            base = 0.08;
            break;
        case "neo":
            base = 0.32;
            break;
        case "arcade":
            base = 0.40;
            break;
        default: // "cozy"
            base = 0.18;
            break;
        }
        return Signal.light ? base * 0.7 : base;
    }

    readonly property real accentWash: {
        if (Config.appearance.highContrast || !Atmosphere.active)
            return 0.0;
        return Math.max(0.0, Math.min(0.14, Atmosphere.levels.lamp));
    }
}
