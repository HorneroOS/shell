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

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        StyledText {
            text: qsTr("Wallpaper transition")
            font.pointSize: Appearance.font.size.normal
        }

        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Repeater {
                model: [
                    {
                        id: "circular",
                        label: qsTr("Circular")
                    },
                    {
                        id: "diagonal",
                        label: qsTr("Diagonal")
                    },
                    {
                        id: "aperture",
                        label: qsTr("Aperture")
                    },
                    {
                        id: "crossfade",
                        label: qsTr("Crossfade")
                    },
                    {
                        id: "scanline",
                        label: qsTr("Scanline")
                    },
                    {
                        id: "iris",
                        label: qsTr("Iris")
                    },
                    {
                        id: "wipe",
                        label: qsTr("Wipe")
                    },
                    {
                        id: "zoom",
                        label: qsTr("Zoom")
                    },
                    {
                        id: "curtain",
                        label: qsTr("Curtain")
                    },
                    {
                        id: "fade-black",
                        label: qsTr("Fade to black")
                    }
                ]

                TextButton {
                    required property var modelData

                    text: modelData.label
                    toggle: true
                    checked: Config.background.wallpaperTransition === modelData.id
                    type: TextButton.Tonal
                    Accessible.name: qsTr("Wallpaper transition: %1").arg(modelData.label)
                    onClicked: {
                        Config.background.wallpaperTransition = modelData.id;
                        Config.save();
                    }
                }
            }
        }

        StyledText {
            text: qsTr("Reveal origin")
            font.pointSize: Appearance.font.size.normal
        }

        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Repeater {
                model: [
                    {
                        id: "cursor",
                        label: qsTr("Cursor")
                    },
                    {
                        id: "center",
                        label: qsTr("Center")
                    },
                    {
                        id: "thumbnail",
                        label: qsTr("Thumbnail")
                    }
                ]

                TextButton {
                    required property var modelData

                    text: modelData.label
                    toggle: true
                    checked: Config.background.wallpaperTransitionOrigin === modelData.id
                    type: TextButton.Tonal
                    Accessible.name: qsTr("Wallpaper reveal origin: %1").arg(modelData.label)
                    onClicked: {
                        Config.background.wallpaperTransitionOrigin = modelData.id;
                        Config.save();
                    }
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
        checked: rootPane.animDurationsScale > 0.05 && rootPane.animDurationsScale <= 0.35
        enabled: rootPane.animDurationsScale > 0.05
        onToggled: checked => {
            rootPane.animDurationsScale = checked ? 0.3 : 1.0;
            rootPane.saveConfig();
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
