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

    title: qsTr("Border")
    showBackground: true

    readonly property var factory: ({
            "frameEnabled": true,
            "rounding": 25,
            "thickness": 6,
            "edgeWidth": 1,
            "fillet": 6
        })

    readonly property bool isFactory: Config.border.frameEnabled === root.factory.frameEnabled
        && Math.abs(rootPane.borderRounding - root.factory.rounding) < 0.05
        && Math.abs(rootPane.borderThickness - root.factory.thickness) < 0.05
        && Config.border.edgeWidth === root.factory.edgeWidth
        && Config.border.fillet === root.factory.fillet

    function resetBorder(): void {
        Undo.offerValues("border-reset", qsTr("Border reset to factory"), [
            {
                "obj": Config.border,
                "keys": ["frameEnabled", "rounding", "thickness", "edgeWidth", "fillet"]
            }
        ], qsTr("Undo restores your screen bezel frame, thickness, rounding, edge line, and fillet."));
        Config.border.frameEnabled = root.factory.frameEnabled;
        Config.border.edgeWidth = root.factory.edgeWidth;
        Config.border.fillet = root.factory.fillet;
        rootPane.borderRounding = root.factory.rounding;
        rootPane.borderThickness = root.factory.thickness;
        rootPane.saveConfig();
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        SwitchRow {
            label: qsTr("Screen bezel frame")
            checked: Config.border.frameEnabled
            onToggled: checked => {
                Config.border.frameEnabled = checked;
                Config.save();
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Draw a continuous frame around the screen edge")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
            wrapMode: Text.WordWrap
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.normal

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Border rounding")
            value: rootPane.borderRounding
            from: 0
            to: 100
            decimals: 1
            suffix: "px"
            validator: DoubleValidator {
                bottom: 0
                top: 100
            }

            onValueModified: newValue => {
                rootPane.borderRounding = newValue;
                rootPane.saveConfig();
            }
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.normal

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Border thickness")
            value: rootPane.borderThickness
            from: 0
            to: 100
            decimals: 1
            suffix: "px"
            validator: DoubleValidator {
                bottom: 0
                top: 100
            }

            onValueModified: newValue => {
                rootPane.borderThickness = newValue;
                rootPane.saveConfig();
            }
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.normal

        SizeSlider {
            target: Config.border
            key: "edgeWidth"
            label: qsTr("Frame edge line")
            from: 0
            to: 4
            defaultValue: 1
            stepSize: 1
            suffix: "px"
        }

        StyledText {
            Layout.fillWidth: true
            text: qsTr("The line that separates the bar and frame from the desktop. High Contrast keeps it at 2 px or more.")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
            wrapMode: Text.WordWrap
        }

        TextButton {
            text: qsTr("Reset border")
            type: TextButton.Tonal
            disabled: root.isFactory
            Accessible.name: qsTr("Reset border frame, rounding, thickness, edge line, and fillet to factory defaults")
            onClicked: root.resetBorder()
        }
    }

    AdvancedDisclosure {
        title: qsTr("Advanced corner junctions")
        summary: qsTr("Adjust the machined fillet curve where drawers meet the bar or frame")
        session: root.rootPane?.session ?? null
        sectionId: "border-advanced"

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SizeSlider {
                target: Config.border
                key: "fillet"
                label: qsTr("Machined fillet")
                from: 0
                to: 16
                defaultValue: 6
                stepSize: 1
                suffix: "px"
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("The small curve where a drawer or popout meets the bar or the frame, so it grows out of the bezel. 0 keeps the flush square junction. Floating and clear bars never get one.")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                wrapMode: Text.WordWrap
            }
        }
    }
}
