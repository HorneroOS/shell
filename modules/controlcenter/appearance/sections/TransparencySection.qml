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

    title: qsTr("Transparency")
    showBackground: true

    readonly property var surfaces: [
        {key: "bar", label: qsTr("Bar")},
        {key: "launcher", label: qsTr("Launcher")},
        {key: "dashboard", label: qsTr("Dashboard")},
        {key: "session", label: qsTr("Session")},
        {key: "sidebar", label: qsTr("Sidebar")},
        {key: "utilities", label: qsTr("Utilities")},
        {key: "notifications", label: qsTr("Notifications")},
        {key: "osd", label: qsTr("OSD")},
        {key: "lock", label: qsTr("Lock screen")},
        {key: "layoutpicker", label: qsTr("Layout picker")},
        {key: "popouts", label: qsTr("Bar popouts")},
        {key: "toasts", label: qsTr("Toasts")},
        {key: "overlays", label: qsTr("Overlays")},
        {key: "controlcenter", label: qsTr("Control Center")}
    ]

    function elementValue(key: string): real {
        const v = rootPane.transparencyElements[key];
        return typeof v === "number" ? v : rootPane.transparencyBase;
    }

    function isCustom(key: string): bool {
        return typeof rootPane.transparencyElements[key] === "number";
    }

    // Reassign (never mutate) so QML bindings re-evaluate.
    function setElement(key: string, value: var): void {
        const els = Object.assign({}, rootPane.transparencyElements);
        if (value === undefined)
            delete els[key];
        else
            els[key] = value;
        rootPane.transparencyElements = els;
        rootPane.saveConfig();
    }

    readonly property bool isFactory: !rootPane.transparencyEnabled
        && Math.abs(rootPane.transparencyBase - 0.85) < 0.005
        && Math.abs(rootPane.transparencyLayers - 0.4) < 0.005
        && Object.keys(rootPane.transparencyElements || {}).length === 0

    function resetTransparency(): void {
        Undo.offerValues("transparency-reset", qsTr("Transparency reset to factory"), [
            {
                "obj": Config.appearance.transparency,
                "keys": ["enabled", "base", "layers", "elements"]
            }
        ], qsTr("Undo restores your transparency switch, opacity sliders, and per-surface overrides."));
        rootPane.transparencyEnabled = false;
        rootPane.transparencyBase = 0.85;
        rootPane.transparencyLayers = 0.4;
        rootPane.transparencyElements = ({});
        rootPane.saveConfig();
    }

    SwitchRow {
        label: qsTr("Transparency enabled")
        checked: rootPane.transparencyEnabled
        onToggled: checked => {
            rootPane.transparencyEnabled = checked;
            rootPane.saveConfig();
        }
    }

    Rectangle {
        id: legibilityWarning

        Layout.fillWidth: true
        visible: rootPane.transparencyEnabled && rootPane.transparencyBase < 0.35
        implicitHeight: warnRow.implicitHeight + Appearance.padding.normal * 2
        radius: VisualTokens.wellRadius
        color: Signal.palette.alertWell
        border.width: 1
        border.color: Signal.palette.alert

        Accessible.role: Accessible.AlertMessage
        Accessible.name: qsTr("Legibility warning: very low opacity may reduce contrast on bright wallpapers.")

        RowLayout {
            id: warnRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.small

            Glyph {
                name: "alert-triangle"
                color: Signal.palette.onAlertWell
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Very low opacity may reduce text contrast on bright or busy wallpapers.")
                color: Signal.palette.onAlertWell
                font.pointSize: Appearance.font.size.small
                wrapMode: Text.WordWrap
            }
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.normal

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Transparency base")
            value: rootPane.transparencyBase * 100
            from: 0
            to: 100
            suffix: "%"
            validator: IntValidator {
                bottom: 0
                top: 100
            }
            formatValueFunction: val => Math.round(val).toString()
            parseValueFunction: text => parseInt(text)

            onValueModified: newValue => {
                rootPane.transparencyBase = newValue / 100;
                rootPane.saveConfig();
            }
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.normal

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Transparency layers")
            value: rootPane.transparencyLayers * 100
            from: 0
            to: 100
            suffix: "%"
            validator: IntValidator {
                bottom: 0
                top: 100
            }
            formatValueFunction: val => Math.round(val).toString()
            parseValueFunction: text => parseInt(text)

            onValueModified: newValue => {
                rootPane.transparencyLayers = newValue / 100;
                rootPane.saveConfig();
            }
        }
    }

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
                    text: qsTr("Per-widget surface styles")
                    font.pointSize: Appearance.font.size.normal
                }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Switch individual desktop widgets between Solid, Glass, Blur, Frosted, and Clear in Desktop Studio.")
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }
            }

            IconTextButton {
                icon: "layout-grid"
                text: qsTr("Desktop Studio")
                type: IconTextButton.Tonal
                Accessible.name: qsTr("Open Desktop Studio to customize per-widget surface styles")
                onClicked: Plugins.setDesktopEditing(true)
            }
        }

        TextButton {
            text: qsTr("Reset transparency")
            type: TextButton.Tonal
            disabled: root.isFactory
            Accessible.name: qsTr("Reset transparency enabled state, base, layers, and per-surface overrides to factory defaults")
            onClicked: root.resetTransparency()
        }
    }

    AdvancedDisclosure {
        title: qsTr("Advanced per-surface transparency")
        summary: qsTr("Override opacity individually for each desktop surface")
        session: root.rootPane?.session ?? null
        sectionId: "transparency-elements"

        Repeater {
            model: root.surfaces

            delegate: ColumnLayout {
                id: row

                required property var modelData

                readonly property string elKey: modelData.key
                readonly property bool custom: root.isCustom(elKey)

                Layout.fillWidth: true
                spacing: 0

                SwitchRow {
                    label: qsTr("Custom %1 alpha").arg(row.modelData.label)
                    checked: row.custom
                    onToggled: checked => {
                        // Seed from the base so enabling never jumps visually.
                        root.setElement(row.elKey, checked ? rootPane.transparencyBase : undefined);
                    }
                }

                SectionContainer {
                    contentSpacing: Appearance.spacing.normal

                    SliderInput {
                        Layout.fillWidth: true
                        enabled: row.custom

                        label: row.modelData.label
                        value: root.elementValue(row.elKey) * 100
                        from: 0
                        to: 100
                        suffix: "%"
                        validator: IntValidator {
                            bottom: 0
                            top: 100
                        }
                        formatValueFunction: val => Math.round(val).toString()
                        parseValueFunction: text => parseInt(text)

                        onValueModified: newValue => {
                            root.setElement(row.elKey, newValue / 100);
                        }
                    }
                }
            }
        }
    }
}
