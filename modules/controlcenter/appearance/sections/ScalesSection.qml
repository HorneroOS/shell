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

    // Density presets (rack rhythm, signal-visual-language §7.1): one step
    // writes the spacing and padding scales together, so every gap and inset
    // keeps its 8 / 12 / 16 / 24 ratio. Cosy is the factory default. The
    // sliders below stay the fine control; any other pair reads as Custom.
    readonly property var densities: [
        {
            id: "compact",
            label: qsTr("Compact"),
            scale: 0.75
        },
        {
            id: "cosy",
            label: qsTr("Cosy"),
            scale: 1.0
        },
        {
            id: "airy",
            label: qsTr("Airy"),
            scale: 1.25
        }
    ]
    readonly property int densityIndex: {
        const eq = (a, b) => Math.abs(a - b) < 0.005;
        for (let i = 0; i < densities.length; i++)
            if (eq(rootPane.spacingScale, densities[i].scale) && eq(rootPane.paddingScale, densities[i].scale))
                return i;
        return -1;
    }

    readonly property var roundingPresets: [
        {
            id: "sharp",
            label: qsTr("Sharp 0×"),
            scale: 0.0
        },
        {
            id: "crisp",
            label: qsTr("Crisp 0.5×"),
            scale: 0.5
        },
        {
            id: "default",
            label: qsTr("Default 1×"),
            scale: 1.0
        },
        {
            id: "soft",
            label: qsTr("Soft 1.4×"),
            scale: 1.4
        },
        {
            id: "plush",
            label: qsTr("Plush 1.8×"),
            scale: 1.8
        }
    ]

    readonly property bool isFactoryScales: Math.abs(rootPane.roundingScale - 1.0) < 0.005
        && Math.abs(rootPane.spacingScale - 1.0) < 0.005
        && Math.abs(rootPane.paddingScale - 1.0) < 0.005
        && Math.abs(rootPane.fontSizeScale - 1.0) < 0.005

    function applyDensity(index: int): void {
        const d = root.densities[index];
        if (!d)
            return;
        rootPane.spacingScale = d.scale;
        rootPane.paddingScale = d.scale;
        rootPane.saveConfig();
    }

    function applyRoundingPreset(scale: real): void {
        rootPane.roundingScale = scale;
        rootPane.saveConfig();
    }

    function resetScales(): void {
        Undo.offerValues("scales-reset", qsTr("Scales reset to factory"), [
            {
                "obj": Config.appearance.rounding,
                "keys": ["scale"]
            },
            {
                "obj": Config.appearance.spacing,
                "keys": ["scale"]
            },
            {
                "obj": Config.appearance.padding,
                "keys": ["scale"]
            },
            {
                "obj": Config.appearance.font.size,
                "keys": ["scale"]
            }
        ], qsTr("Undo restores your corner rounding, spacing, padding, and font scales."));
        rootPane.roundingScale = 1.0;
        rootPane.spacingScale = 1.0;
        rootPane.paddingScale = 1.0;
        rootPane.fontSizeScale = 1.0;
        rootPane.saveConfig();
    }

    title: qsTr("Scales")
    showBackground: true

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        StyledText {
            text: qsTr("Density")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }

        SegmentedControl {
            accessibleName: qsTr("Density")
            model: root.densities
            currentIndex: root.densityIndex
            onActivated: index => root.applyDensity(index)
        }

        StyledText {
            Layout.fillWidth: true
            text: root.densityIndex < 0 ? qsTr("Custom: spacing %1×, padding %2×. Pick a preset or reset to Cosy.").arg(rootPane.spacingScale.toFixed(2)).arg(rootPane.paddingScale.toFixed(2)) : qsTr("Spacing and padding move together, so gaps keep their rhythm: 8 inside a module, 12 between modules, 16 inset.")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            wrapMode: Text.WordWrap
        }

        TextButton {
            text: qsTr("Reset density")
            type: TextButton.Tonal
            enabled: root.densityIndex !== 1
            Accessible.name: qsTr("Reset density to Cosy")
            onClicked: root.applyDensity(1)
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        StyledText {
            text: qsTr("Corner radius")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }

        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Repeater {
                model: root.roundingPresets

                TextButton {
                    required property var modelData

                    text: modelData.label
                    toggle: true
                    checked: Math.abs(rootPane.roundingScale - modelData.scale) < 0.05
                    type: TextButton.Tonal
                    Accessible.name: qsTr("Corner radius preset: %1").arg(modelData.label)
                    onClicked: root.applyRoundingPreset(modelData.scale)
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Choose sharp 0× corners, crisp edges, or softer curves across cards, menus, and buttons.")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            wrapMode: Text.WordWrap
        }

        TextButton {
            text: qsTr("Reset scales")
            type: TextButton.Tonal
            disabled: root.isFactoryScales
            Accessible.name: qsTr("Reset corner rounding, spacing, padding, and font scales to defaults")
            onClicked: root.resetScales()
        }
    }

    AdvancedDisclosure {
        title: qsTr("Advanced spacing & corner scales")
        summary: qsTr("Fine-tune padding, corner rounding, and spacing multipliers")
        session: root.rootPane?.session ?? null
        sectionId: "scales-advanced"

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Padding scale")
                value: rootPane.paddingScale
                from: 0.5
                to: 2.0
                decimals: 1
                suffix: "×"
                validator: DoubleValidator {
                    bottom: 0.5
                    top: 2.0
                }

                onValueModified: newValue => {
                    rootPane.paddingScale = newValue;
                    rootPane.saveConfig();
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Rounding scale")
                value: rootPane.roundingScale
                from: 0
                to: 5.0
                decimals: 1
                suffix: "×"
                validator: DoubleValidator {
                    bottom: 0
                    top: 5.0
                }

                onValueModified: newValue => {
                    rootPane.roundingScale = newValue;
                    rootPane.saveConfig();
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Spacing scale")
                value: rootPane.spacingScale
                from: 0.1
                to: 2.0
                decimals: 1
                suffix: "×"
                validator: DoubleValidator {
                    bottom: 0.1
                    top: 2.0
                }

                onValueModified: newValue => {
                    rootPane.spacingScale = newValue;
                    rootPane.saveConfig();
                }
            }
        }
    }
}
