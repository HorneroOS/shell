pragma ComponentBehavior: Bound

import ".."
import "../../components"
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

CollapsibleSection {
    id: root

    required property var rootPane

    title: qsTr("Animations")
    showBackground: true

    readonly property bool systemOrGlobalReduced: Config.appearance.reducedMotion || SystemMotion.reduced
    readonly property bool isFactoryAnimations: Config.appearance.motionProfile === "balanced"
        && Config.appearance.anim.curveStyle === "smooth"
        && Math.abs(Config.appearance.anim.trailRatio - 1.6) <= 0.005
        && Math.abs(rootPane.animDurationsScale - 1.0) <= 0.005
        && !Config.appearance.reducedMotion

    function resetAnimations(): void {
        Undo.offerValues("animations-reset", qsTr("Animations reset to factory"), [
            {
                "obj": Config.appearance,
                "keys": ["motionProfile", "reducedMotion"]
            },
            {
                "obj": Config.appearance.anim,
                "keys": ["curveStyle", "trailRatio"]
            },
            {
                "obj": Config.appearance.anim.durations,
                "keys": ["scale"]
            }
        ], qsTr("Undo restores your motion profile, curve style, duration scale, and trailing stretch."));
        Config.appearance.motionProfile = "balanced";
        Config.appearance.anim.curveStyle = "smooth";
        Config.appearance.anim.trailRatio = 1.6;
        if (Config.appearance.reducedMotion && !SystemMotion.reduced)
            Config.appearance.reducedMotion = false;
        rootPane.animDurationsScale = 1.0;
        rootPane.saveConfig();
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        StyledText {
            text: qsTr("Motion profile")
            font.pointSize: Appearance.font.size.normal
        }

        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Repeater {
                model: [
                    {
                        id: "expressive",
                        label: qsTr("Expressive"),
                        curveStyle: "lively"
                    },
                    {
                        id: "balanced",
                        label: qsTr("Balanced"),
                        curveStyle: "smooth"
                    },
                    {
                        id: "performance",
                        label: qsTr("Performance"),
                        curveStyle: "snappy"
                    },
                    {
                        id: "reduced",
                        label: qsTr("Reduced Motion"),
                        curveStyle: "snappy"
                    }
                ]

                TextButton {
                    required property var modelData

                    text: modelData.label
                    toggle: true
                    checked: Appearance.anim.motionProfile === modelData.id
                    disabled: SystemMotion.reduced && modelData.id !== "reduced"
                    type: TextButton.Tonal
                    Accessible.name: qsTr("Motion profile: %1").arg(modelData.label)
                    onClicked: {
                        Config.appearance.motionProfile = modelData.id;
                        Config.appearance.anim.curveStyle = modelData.curveStyle;
                        if (modelData.id !== "reduced" && Config.appearance.reducedMotion && !SystemMotion.reduced)
                            Config.appearance.reducedMotion = false;
                        Config.save();
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: root.systemOrGlobalReduced ? qsTr("System or accessibility reduced motion is active and overrides the motion profile.") : qsTr("Controls animation pacing, ambient effects, and transition richness across your desktop.")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            wrapMode: Text.WordWrap
        }
    }

    // Interactive motion-feel test strip: click to feel live curve style,
    // settle duration, and trailing edge stretch in real time.
    SectionContainer {
        id: motionTestSection
        contentSpacing: Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Test motion feel")
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                mono: true
                text: qsTr("%1 · %2 ms").arg(Appearance.anim.curves.style).arg(Appearance.anim.durations.settle)
                font.pointSize: Appearance.font.size.smaller
                color: Signal.palette.inkMuted
            }

            TextButton {
                text: qsTr("Pulse")
                type: TextButton.Tonal
                Accessible.name: qsTr("Trigger motion feel preview animation")
                onClicked: motionTrack.atEnd = !motionTrack.atEnd
            }
        }

        Rectangle {
            id: motionTrack

            property bool atEnd: false
            readonly property real pad: 4
            readonly property real dotSize: height - pad * 2
            readonly property real targetEdge: atEnd ? (width - pad - dotSize) : pad
            property real leadPos: targetEdge
            property real trailPos: targetEdge

            Layout.fillWidth: true
            Layout.preferredHeight: 34
            radius: VisualTokens.wellRadius
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule
            clip: true

            Behavior on leadPos {
                enabled: !Appearance.anim.reduced
                NumberAnimation {
                    duration: Appearance.anim.durations.settle
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.anim.curves.settle
                }
            }

            Behavior on trailPos {
                enabled: !Appearance.anim.reduced
                NumberAnimation {
                    duration: Math.round(Appearance.anim.durations.settle * (Appearance.anim.spatial ? Appearance.anim.trailRatio : 1))
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.anim.curves.settle
                }
            }

            Rectangle {
                x: Math.min(motionTrack.leadPos, motionTrack.trailPos)
                y: motionTrack.pad
                width: Math.max(motionTrack.dotSize, Math.abs(motionTrack.leadPos - motionTrack.trailPos) + motionTrack.dotSize)
                height: motionTrack.dotSize
                radius: Math.min(height / 2, VisualTokens.wellRadius)
                color: Signal.palette.signal
            }

            Interactive {
                anchors.fill: parent
                radius: motionTrack.radius
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Test motion feel track; click to animate indicator across the bar")
                function onClicked(): void {
                    motionTrack.atEnd = !motionTrack.atEnd;
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Click the track or Pulse to feel Smooth, Snappy, and Lively curves with live trailing stretch.")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            wrapMode: Text.WordWrap
        }
    }

    // Link row to Background (authoritative owner of Wallpaper transition & Reveal origin).
    SectionContainer {
        contentSpacing: Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Wallpaper transition")
                    font.pointSize: Appearance.font.size.normal
                }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Wallpaper transition and Reveal origin settings live in Background.")
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }
            }

            TextButton {
                text: qsTr("Open Background")
                type: TextButton.Tonal
                Accessible.name: qsTr("Open Background section for wallpaper transition and reveal origin settings")
                onClicked: {
                    if (rootPane && typeof rootPane.revealSection === "function")
                        rootPane.revealSection("background");
                }
            }
        }
    }

    // Accessibility toggles: semantic shortcuts for motion comfort
    SwitchRow {
        label: qsTr("Disable animations")
        checked: rootPane.animDurationsScale <= 0.05
        onToggled: checked => {
            rootPane.animDurationsScale = checked ? 0.01 : 1.0;
            rootPane.saveConfig();
        }
    }

    SwitchRow {
        label: qsTr("Reduce motion")
        checked: Config.appearance.reducedMotion
        onToggled: checked => {
            Config.appearance.reducedMotion = checked;
            Config.save();
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        TextButton {
            text: qsTr("Reset animations")
            type: TextButton.Tonal
            disabled: root.isFactoryAnimations
            Accessible.name: qsTr("Reset motion profile, curve style, duration scale, trailing stretch, and reduced motion to factory defaults")
            onClicked: root.resetAnimations()
        }
    }

    AdvancedDisclosure {
        title: qsTr("Advanced motion timing & curves")
        summary: qsTr("Curve style, duration multiplier, and indicator trailing stretch")
        session: root.rootPane?.session ?? null
        sectionId: "animations-advanced"

        SectionContainer {
            contentSpacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Curve style")
                font.pointSize: Appearance.font.size.normal
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: [
                        {
                            id: "smooth",
                            label: qsTr("Smooth")
                        },
                        {
                            id: "snappy",
                            label: qsTr("Snappy")
                        },
                        {
                            id: "lively",
                            label: qsTr("Lively")
                        }
                    ]

                    TextButton {
                        required property var modelData

                        text: modelData.label
                        toggle: true
                        checked: Appearance.anim.curves.style === modelData.id
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Curve style: %1").arg(modelData.label)
                        onClicked: {
                            Config.appearance.anim.curveStyle = modelData.id;
                            Config.save();
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Active profile: %1 · Curve style: %2").arg(Appearance.anim.motionProfile).arg(Appearance.anim.curves.style)
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                wrapMode: Text.WordWrap
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Animation duration scale")
                value: rootPane.animDurationsScale
                from: 0.01
                to: 5.0
                decimals: 2
                suffix: "×"
                validator: DoubleValidator {
                    bottom: 0.01
                    top: 5.0
                }

                onValueModified: newValue => {
                    rootPane.animDurationsScale = newValue;
                    rootPane.saveConfig();
                }
            }
        }

        // Leading/trailing asymmetry (signal-visual-language §11): how far the
        // trailing edge of a travelling indicator (dashboard tabs, workspace
        // plate) lags the leading edge. 1.0 moves both edges together.
        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Trailing edge stretch")
                value: Config.appearance.anim.trailRatio
                from: 1.0
                to: 2.5
                decimals: 1
                suffix: "×"
                validator: DoubleValidator {
                    bottom: 1.0
                    top: 2.5
                }

                onValueModified: newValue => {
                    Config.appearance.anim.trailRatio = Math.max(1, Math.min(2.5, newValue));
                    Config.save();
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Indicators stretch toward their target and catch up. Applies at the Signal and Everyday motion levels; reduced motion moves both edges together.")
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                wrapMode: Text.WordWrap
            }

            TextButton {
                text: qsTr("Reset motion feel")
                type: TextButton.Tonal
                disabled: Config.appearance.motionProfile === "balanced" && Config.appearance.anim.curveStyle === "smooth" && Math.abs(Config.appearance.anim.trailRatio - 1.6) <= 0.005 && !Config.appearance.reducedMotion
                Accessible.name: qsTr("Reset motion style to Smooth and trailing edge stretch to 1.6")
                onClicked: {
                    Config.appearance.motionProfile = "balanced";
                    Config.appearance.anim.curveStyle = "smooth";
                    Config.appearance.anim.trailRatio = 1.6;
                    if (Config.appearance.reducedMotion && !SystemMotion.reduced)
                        Config.appearance.reducedMotion = false;
                    Config.save();
                }
            }
        }
    }
}
