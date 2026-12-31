pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects

Item {
    id: root

    required property Item wallpaper
    required property real absX
    required property real absY

    property real scale: Config.background.desktopClock.scale
    readonly property string surfaceMode: Config.background.desktopClock.surface || "inherit"
    readonly property bool bgEnabled: {
        if (Config.appearance.highContrast)
            return root.surfaceMode === "none" ? false : (root.surfaceMode !== "inherit" || Config.background.desktopClock.background.enabled);
        if (root.surfaceMode === "none")
            return false;
        if (root.surfaceMode === "inherit")
            return Config.background.desktopClock.background.enabled;
        return true;
    }
    readonly property bool blurEnabled: {
        if (Experience.gaming || Config.appearance.highContrast)
            return false;
        if (root.surfaceMode === "blur" || root.surfaceMode === "frosted")
            return true;
        if (root.surfaceMode === "inherit")
            return root.bgEnabled && Config.background.desktopClock.background.blur;
        return false;
    }
    readonly property real plateOpacity: {
        if (Config.appearance.highContrast)
            return 1;
        const base = Config.background.desktopClock.background.opacity;
        if (root.surfaceMode === "glass")
            return base * 0.78;
        if (root.surfaceMode === "blur")
            return base * 0.68;
        if (root.surfaceMode === "frosted")
            return base * 0.58;
        return base;
    }
    readonly property real resolvedRadius: Config.background.desktopClock.cornerRadius >= 0 ? Config.background.desktopClock.cornerRadius : VisualTokens.surfaceRadius
    readonly property bool useTwelveHour: {
        const fmt = Config.background.desktopClock.timeFormat;
        if (fmt === "12h")
            return true;
        if (fmt === "24h")
            return false;
        return Config.services.useTwelveHourClock;
    }
    readonly property bool showSeconds: Config.background.desktopClock.showSeconds
    readonly property bool showDate: Config.background.desktopClock.showDate
    readonly property bool stacked: Config.background.desktopClock.layout === "stacked"
    readonly property int textAlignFlag: {
        const a = Config.background.desktopClock.align;
        if (a === "center")
            return Qt.AlignHCenter;
        if (a === "right")
            return Qt.AlignRight;
        return Qt.AlignLeft;
    }
    readonly property int clockWeight: Math.max(300, Math.min(700, Config.background.desktopClock.fontWeight || 500))
    readonly property string formattedTime: Qt.formatDateTime(Time.date, root.useTwelveHour ? "hh:mm:ss:A" : "hh:mm:ss")
    readonly property var timeParts: root.formattedTime.split(":")
    readonly property string hourText: root.timeParts[0] ?? Time.hourStr
    readonly property string minuteText: root.timeParts[1] ?? Time.minuteStr
    readonly property string secondText: root.timeParts[2] ?? "00"
    readonly property string amPmText: root.timeParts[3] ?? Time.amPmStr

    readonly property bool invertColors: Config.background.desktopClock.invertColors
    readonly property bool useLightSet: Signal.light ? !invertColors : invertColors
    readonly property bool hasCustomColor: /^#[0-9a-fA-F]{6}$/.test(Config.background.desktopClock.customColor || "")
    // Over a plate the numerals are plain `ink`; with no plate they sit on
    // the wallpaper and follow the invert switch (with the glyph-only
    // shadow from the clock settings), unless customColor is chosen.
    readonly property color safeInk: root.hasCustomColor ? Config.background.desktopClock.customColor : (bgEnabled ? Signal.palette.ink : useLightSet ? Signal.palette.inverse : Signal.palette.ink)
    readonly property color safeMuted: root.hasCustomColor ? Qt.alpha(root.safeInk, 0.78) : (bgEnabled ? Signal.palette.inkMuted : safeInk)
    readonly property color safeAccent: useLightSet ? Signal.palette.signalWell : Signal.palette.signal

    implicitWidth: (root.stacked ? stackedLayout.implicitWidth : horizontalLayout.implicitWidth) + (Appearance.padding.large * 4 * root.scale)
    implicitHeight: (root.stacked ? stackedLayout.implicitHeight : horizontalLayout.implicitHeight) + (Appearance.padding.large * 2 * root.scale)

    Item {
        id: clockContainer

        anchors.fill: parent

        layer.enabled: Config.background.desktopClock.shadow.enabled
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Signal.palette.shadow
            shadowOpacity: Config.background.desktopClock.shadow.opacity
            shadowBlur: Config.background.desktopClock.shadow.blur
        }

        Loader {
            anchors.fill: parent
            active: root.blurEnabled

            sourceComponent: MultiEffect {
                source: ShaderEffectSource {
                    sourceItem: root.wallpaper
                    sourceRect: Qt.rect(root.absX, root.absY, root.width, root.height)
                }
                maskSource: backgroundPlate
                maskEnabled: true
                blurEnabled: true
                blur: 1
                blurMax: 64
                autoPaddingEnabled: false
            }
        }

        StyledRect {
            id: backgroundPlate

            visible: root.bgEnabled
            anchors.fill: parent
            radius: root.resolvedRadius
            opacity: root.plateOpacity
            color: Signal.palette.base
            border.width: VisualTokens.borderWidth
            border.color: root.surfaceMode === "glass" || root.surfaceMode === "frosted" ? Qt.alpha(Signal.palette.ink, 0.2) : VisualTokens.softBorderColor

            layer.enabled: root.blurEnabled
        }

        Rectangle {
            visible: root.bgEnabled && !Config.appearance.highContrast && root.surfaceMode === "frosted"
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, root.resolvedRadius - 1)
            color: Qt.alpha(Signal.palette.inverse, Signal.light ? 0.06 : 0.08)
        }

        // Horizontal layout (default).
        RowLayout {
            id: horizontalLayout

            visible: !root.stacked
            anchors.centerIn: parent
            spacing: Appearance.spacing.large * root.scale

            ClockTimeGroup {
                Layout.alignment: root.textAlignFlag | Qt.AlignVCenter
            }

            Rectangle {
                visible: root.showDate
                Layout.fillHeight: true
                Layout.preferredWidth: VisualTokens.isTechnical ? 2 : 3
                Layout.topMargin: Appearance.spacing.larger * root.scale
                Layout.bottomMargin: Appearance.spacing.larger * root.scale
                radius: VisualTokens.isTechnical ? 0 : 2 // fixed: 2px soft pill divider
                color: root.safeAccent
            }

            ClockDateGroup {
                visible: root.showDate
                Layout.alignment: root.textAlignFlag | Qt.AlignVCenter
            }
        }

        // Stacked layout.
        ColumnLayout {
            id: stackedLayout

            visible: root.stacked
            anchors.centerIn: parent
            spacing: Appearance.spacing.normal * root.scale

            ClockTimeGroup {
                Layout.alignment: root.textAlignFlag
            }

            Rectangle {
                visible: root.showDate
                Layout.fillWidth: true
                Layout.preferredHeight: VisualTokens.isTechnical ? 2 : 3
                radius: VisualTokens.isTechnical ? 0 : 2 // fixed: 2px soft pill divider
                color: root.safeAccent
            }

            ClockDateGroup {
                visible: root.showDate
                Layout.alignment: root.textAlignFlag
            }
        }
    }

    Behavior on scale {
        Anim {
            duration: Appearance.anim.durations.settle
            easing.bezierCurve: Appearance.anim.curves.settle
        }
    }

    Behavior on implicitWidth {
        Anim {
            duration: Appearance.anim.durations.short
        }
    }

    component ClockTimeGroup: RowLayout {
        spacing: 2

        StyledText {
            text: root.hourText
            font.family: Appearance.font.family.display
            font.pointSize: Appearance.font.size.display * root.scale
            font.weight: root.clockWeight
            font.features: {
                "tnum": 1
            }
            color: root.safeInk
        }

        StyledText {
            text: ":"
            font.family: Appearance.font.family.display
            font.pointSize: Appearance.font.size.display * root.scale
            font.weight: root.clockWeight
            color: root.safeMuted
        }

        StyledText {
            text: root.minuteText
            font.family: Appearance.font.family.display
            font.pointSize: Appearance.font.size.display * root.scale
            font.weight: root.clockWeight
            font.features: {
                "tnum": 1
            }
            color: root.safeInk
        }

        StyledText {
            visible: root.showSeconds
            text: ":"
            font.family: Appearance.font.family.display
            font.pointSize: Appearance.font.size.display * root.scale
            font.weight: root.clockWeight
            color: root.safeMuted
        }

        StyledText {
            visible: root.showSeconds
            text: root.secondText
            font.family: Appearance.font.family.display
            font.pointSize: Appearance.font.size.display * root.scale
            font.weight: root.clockWeight
            font.features: {
                "tnum": 1
            }
            color: root.safeMuted
        }

        Loader {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Appearance.padding.large * 1.4 * root.scale

            active: root.useTwelveHour
            visible: active

            sourceComponent: StyledText {
                text: root.amPmText
                mono: true
                font.pointSize: Appearance.font.size.normal * root.scale
                color: root.safeMuted
            }
        }
    }

    component ClockDateGroup: ColumnLayout {
        spacing: 2

        StyledText {
            Layout.alignment: root.textAlignFlag
            text: Time.format("MMMM")
            mono: VisualTokens.monoEyebrows
            font.capitalization: VisualTokens.uppercaseEyebrows ? Font.AllUppercase : Font.MixedCase
            font.pointSize: Appearance.font.size.normal * root.scale
            font.letterSpacing: VisualTokens.uppercaseEyebrows ? Appearance.font.size.normal * 0.08 * root.scale : 0
            color: root.safeMuted
        }

        StyledText {
            Layout.alignment: root.textAlignFlag
            text: Time.format("dd")
            tabular: true
            font.family: Appearance.font.family.display
            font.pointSize: Appearance.font.size.extraLarge * root.scale
            font.weight: root.clockWeight
            color: root.safeInk
        }

        StyledText {
            Layout.alignment: root.textAlignFlag
            text: Time.format("dddd")
            mono: VisualTokens.monoEyebrows
            font.capitalization: VisualTokens.uppercaseEyebrows ? Font.AllUppercase : Font.MixedCase
            font.pointSize: Appearance.font.size.small * root.scale
            font.letterSpacing: VisualTokens.uppercaseEyebrows ? Appearance.font.size.small * 0.08 * root.scale : 0
            color: root.safeMuted
        }
    }
}
