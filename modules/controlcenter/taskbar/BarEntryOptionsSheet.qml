pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.config
import qs.services
import QtQuick
import QtQuick.Layouts

// Inline per-entry options sheet for BarOrderEditor.qml.
// Renders context-appropriate controls for each bar module's `options` map
// without introducing dead controls for modules that use global settings.
StyledRect {
    id: root

    property bool open: false
    property string entryId: ""
    property string entryLabel: ""
    property string groupName: ""
    property int entryIndex: -1
    property var options: ({})

    signal optionChanged(string key, var value)
    signal closeRequested

    readonly property var opts: options ?? ({})
    readonly property var knownResourceMetrics: [
        { id: "cpu", label: qsTr("CPU") },
        { id: "memory", label: qsTr("Memory") },
        { id: "disk", label: qsTr("Disk") },
        { id: "temp", label: qsTr("Temperature") }
    ]
    readonly property var knownQuickActions: [
        { id: "screenshot", label: qsTr("Screenshot") },
        { id: "layoutPicker", label: qsTr("Layouts") },
        { id: "settings", label: qsTr("Settings") },
        { id: "launcher", label: qsTr("Launcher") },
        { id: "dashboard", label: qsTr("Dashboard") },
        { id: "session", label: qsTr("Session") }
    ]

    function triStateIndex(key: string): int {
        if (typeof opts[key] !== "boolean")
            return 0;
        return opts[key] ? 1 : 2;
    }

    function setTriState(key: string, idx: int): void {
        if (idx === 0)
            root.optionChanged(key, null);
        else
            root.optionChanged(key, idx === 1);
    }

    function currentStringList(key: string, fallback: var): var {
        const raw = opts[key];
        if (raw && typeof raw === "object" && typeof raw.length === "number")
            return Array.prototype.slice.call(raw).map(x => String(x));
        return fallback.slice();
    }

    function toggleListValue(key: string, fallback: var, item: string): void {
        const list = currentStringList(key, fallback);
        const idx = list.indexOf(item);
        if (idx >= 0) {
            if (list.length > 1)
                list.splice(idx, 1);
        } else {
            list.push(item);
        }
        root.optionChanged(key, list);
    }

    visible: root.open && root.entryId !== ""
    Layout.fillWidth: true
    implicitHeight: visible ? sheetCol.implicitHeight + Appearance.padding.large * 2 : 0
    radius: Appearance.rounding.small
    color: Signal.palette.panel
    border.width: 1
    border.color: Signal.palette.signal

    ColumnLayout {
        id: sheetCol

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Appearance.padding.large
        spacing: Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Glyph {
                name: "adjustments-horizontal"
                color: Signal.palette.signal
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("%1 options").arg(root.entryLabel || root.entryId)
                font.pointSize: Appearance.font.size.normal
                font.weight: Appearance.font.weight.strong
            }

            IconButton {
                icon: "x"
                type: IconButton.Text
                accessibleName: qsTr("Close options")
                onClicked: root.closeRequested()
            }
        }

        // ── Clock ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "clock"
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Show date")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            SegmentedControl {
                accessibleName: qsTr("Clock show date override")
                model: [qsTr("Inherit"), qsTr("Show"), qsTr("Hide")]
                currentIndex: root.triStateIndex("showDate")
                onActivated: index => root.setTriState("showDate", index)
            }

            StyledText {
                text: qsTr("Show seconds")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            SegmentedControl {
                accessibleName: qsTr("Clock show seconds override")
                model: [qsTr("Inherit"), qsTr("Show"), qsTr("Hide")]
                currentIndex: root.triStateIndex("showSeconds")
                onActivated: index => root.setTriState("showSeconds", index)
            }

            StyledText {
                text: qsTr("Date format (empty inherits global)")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: clockFmtField.implicitHeight + Appearance.padding.small * 2
                radius: Appearance.rounding.small
                color: Signal.palette.sunken
                border.width: 1
                border.color: Signal.palette.rule

                StyledTextField {
                    id: clockFmtField

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.small
                    text: typeof root.opts.dateFormat === "string" ? root.opts.dateFormat : ""
                    placeholderText: Config.bar.clock.dateFormat || "ddd d MMM"
                    Accessible.name: qsTr("Clock date format override")
                    onEditingFinished: {
                        const v = text.trim();
                        root.optionChanged("dateFormat", v.length > 0 ? v : null);
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: ["ddd d MMM", "d MMM", "yyyy-MM-dd", "dd/MM"]

                    TextButton {
                        required property string modelData

                        text: modelData
                        type: TextButton.Tonal
                        onClicked: root.optionChanged("dateFormat", modelData)
                    }
                }
            }
        }

        // ── Workspaces ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "workspaces"
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Strip style")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            SegmentedControl {
                accessibleName: qsTr("Workspaces strip style")
                model: [qsTr("Pills"), qsTr("Labels")]
                currentIndex: root.opts.style === "labels" ? 1 : 0
                onActivated: index => root.optionChanged("style", index === 1 ? "labels" : "pills")
            }

            StyledText {
                text: qsTr("Active workspace only")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            SegmentedControl {
                accessibleName: qsTr("Workspaces active-only override")
                model: [qsTr("Inherit"), qsTr("Active only"), qsTr("All")]
                currentIndex: root.triStateIndex("activeOnly")
                onActivated: index => root.setTriState("activeOnly", index)
            }
        }

        // ── Active Window ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "activeWindow"
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Title compactness")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            SegmentedControl {
                accessibleName: qsTr("Active window compact title override")
                model: [qsTr("Inherit"), qsTr("Short"), qsTr("Full")]
                currentIndex: root.triStateIndex("compact")
                onActivated: index => root.setTriState("compact", index)
            }

            StyledText {
                text: qsTr("Application icon")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            SegmentedControl {
                accessibleName: qsTr("Active window icon override")
                model: [qsTr("Inherit"), qsTr("Show"), qsTr("Hide")]
                currentIndex: root.triStateIndex("showIcon")
                onActivated: index => root.setTriState("showIcon", index)
            }

            SpinBoxRow {
                label: qsTr("Max title width (px, 0 = inherit)")
                value: typeof root.opts.maxWidth === "number" ? root.opts.maxWidth : 0
                min: 0
                max: 800
                step: 20
                onValueModified: value => root.optionChanged("maxWidth", value > 0 ? Math.max(120, Math.round(value)) : null)
            }
        }

        // ── Inline sliders (audioSlider / brightnessSlider) ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "audioSlider" || root.entryId === "brightnessSlider"
            spacing: Appearance.spacing.small

            SwitchRow {
                label: qsTr("Show percentage readout")
                checked: root.opts.showValue === true
                onToggled: checked => root.optionChanged("showValue", checked)
            }
        }

        // ── Media ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "media"
            spacing: Appearance.spacing.small

            SwitchRow {
                label: qsTr("Compact play/pause icon only")
                checked: root.opts.compact === true
                onToggled: checked => root.optionChanged("compact", checked)
            }

            SwitchRow {
                label: qsTr("Show when idle")
                checked: root.opts.showWhenIdle === true
                onToggled: checked => root.optionChanged("showWhenIdle", checked)
            }

            SpinBoxRow {
                label: qsTr("Max track title width (px)")
                value: typeof root.opts.maxWidth === "number" ? root.opts.maxWidth : 280
                min: 120
                max: 500
                step: 20
                onValueModified: value => root.optionChanged("maxWidth", Math.round(value))
            }
        }

        // ── Resources ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "resources"
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Visible metrics")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: root.knownResourceMetrics

                    TextButton {
                        required property var modelData
                        readonly property var selectedList: root.currentStringList("show", ["cpu", "memory", "disk", "temp"])

                        text: modelData.label
                        toggle: true
                        checked: selectedList.includes(modelData.id)
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Show %1 metric").arg(modelData.label)
                        onClicked: root.toggleListValue("show", ["cpu", "memory", "disk", "temp"], modelData.id)
                    }
                }
            }
        }

        // ── Weather ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "weather"
            spacing: Appearance.spacing.small

            SwitchRow {
                label: qsTr("Compact icon-only mode")
                checked: root.opts.compact === true
                onToggled: checked => root.optionChanged("compact", checked)
            }
        }

        // ── Mode Indicator ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "modeIndicator"
            spacing: Appearance.spacing.small

            SwitchRow {
                label: qsTr("Always show (including Everyday mode)")
                checked: root.opts.always === true
                onToggled: checked => root.optionChanged("always", checked)
            }
        }

        // ── Pinned Apps ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "pinnedApps"
            spacing: Appearance.spacing.small

            SpinBoxRow {
                label: qsTr("Icon size (px, 0 = auto)")
                value: typeof root.opts.iconSize === "number" ? root.opts.iconSize : 0
                min: 0
                max: 40
                step: 2
                onValueModified: value => root.optionChanged("iconSize", value > 0 ? Math.max(16, Math.round(value)) : null)
            }

            StyledText {
                text: qsTr("Pinned desktop IDs (comma-separated)")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: pinnedAppsField.implicitHeight + Appearance.padding.small * 2
                radius: Appearance.rounding.small
                color: Signal.palette.sunken
                border.width: 1
                border.color: Signal.palette.rule

                StyledTextField {
                    id: pinnedAppsField

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.small
                    text: root.currentStringList("apps", []).join(", ")
                    placeholderText: "firefox, kitty, thunar"
                    Accessible.name: qsTr("Pinned application desktop IDs")
                    onEditingFinished: {
                        const list = text.split(",").map(s => s.trim()).filter(s => s.length > 0);
                        root.optionChanged("apps", list);
                    }
                }
            }
        }

        // ── Quick Actions ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "quickActions"
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Buttons shown")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: root.knownQuickActions

                    TextButton {
                        required property var modelData
                        readonly property var selectedList: root.currentStringList("actions", ["screenshot", "layoutPicker", "settings"])

                        text: modelData.label
                        toggle: true
                        checked: selectedList.includes(modelData.id)
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Toggle %1 quick action").arg(modelData.label)
                        onClicked: root.toggleListValue("actions", ["screenshot", "layoutPicker", "settings"], modelData.id)
                    }
                }
            }
        }

        // ── Spacer ──
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.entryId === "spacer"
            spacing: Appearance.spacing.small

            SpinBoxRow {
                label: qsTr("Fixed width/height (px, 0 = flexible)")
                value: typeof root.opts.size === "number" ? root.opts.size : 0
                min: 0
                max: 200
                step: 4
                onValueModified: value => root.optionChanged("size", value > 0 ? Math.round(value) : 0)
            }
        }

        // ── Fallback note for modules configured globally ──
        StyledText {
            Layout.fillWidth: true
            visible: !["clock", "workspaces", "activeWindow", "audioSlider", "brightnessSlider", "media", "resources", "weather", "modeIndicator", "pinnedApps", "quickActions", "spacer"].includes(root.entryId)
            text: qsTr("This section uses the global settings below in the Bars pane.")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
            wrapMode: Text.WordWrap
        }
    }
}
