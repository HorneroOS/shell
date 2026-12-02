pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.config
import qs.services
import QtQuick
import QtQuick.Layouts

// Animated vertical bar chart with MotionAnim height settle, visibility gating,
// tabular hover readout, and an explicit empty/unavailable state.
StyledRect {
    id: root

    property var values: []
    property real maxValue: 0
    property bool available: true
    property string emptyText: qsTr("No data")
    property string unit: ""
    property color barColor: Signal.palette.signal
    property color highlightColor: Signal.palette.glow
    property color trackColor: Signal.palette.sunken
    property string accessibleName: qsTr("Activity chart")
    property bool showLabels: false

    property int hoveredIndex: -1

    readonly property bool hasData: root.available && Array.isArray(root.values) && root.values.length > 0
    readonly property real resolvedMax: {
        if (root.maxValue > 0)
            return root.maxValue;
        if (!root.hasData)
            return 1;
        let peak = 0;
        for (let i = 0; i < root.values.length; i++) {
            const entry = root.values[i];
            const v = typeof entry === "number" ? entry : (entry?.value ?? 0);
            if (isFinite(v) && v > peak)
                peak = v;
        }
        return Math.max(1, peak);
    }

    function valueAt(entry: var): real {
        const raw = typeof entry === "number" ? entry : (entry?.value ?? 0);
        return isFinite(raw) ? Math.max(0, raw) : 0;
    }

    function labelAt(entry: var, index: int): string {
        if (entry && typeof entry === "object" && entry.label)
            return String(entry.label);
        return String(index + 1);
    }

    implicitWidth: 220
    implicitHeight: 96
    radius: Appearance.rounding.small
    color: root.trackColor
    border.width: 1
    border.color: Signal.palette.rule

    Accessible.role: Accessible.Chart
    Accessible.name: root.accessibleName
    Accessible.description: root.hasData ? qsTr("%1 bars, peak %2%3").arg(root.values.length).arg(Math.round(root.resolvedMax * 10) / 10).arg(root.unit) : root.emptyText

    StyledText {
        anchors.centerIn: parent
        visible: !root.hasData
        text: root.emptyText
        mono: true
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.small
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Appearance.padding.normal
        spacing: Appearance.spacing.small
        visible: root.hasData

        RowLayout {
            Layout.fillWidth: true
            // Reserve readout space via opacity instead of toggling visibility
            // so hovering near the top of a bar never shrinks barsRow under
            // the pointer and causes hover-oscillation.
            opacity: (root.hoveredIndex >= 0 && root.hoveredIndex < root.values.length) ? 1 : 0

            Behavior on opacity {
                FadeAnim {
                    leaving: root.hoveredIndex < 0
                }
            }

            StyledText {
                text: root.hoveredIndex >= 0 && root.hoveredIndex < root.values.length ? root.labelAt(root.values[root.hoveredIndex], root.hoveredIndex) : ""
                mono: true
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                readonly property real val: root.hoveredIndex >= 0 && root.hoveredIndex < root.values.length ? root.valueAt(root.values[root.hoveredIndex]) : 0

                text: `${Math.round(val * 10) / 10}${root.unit}`
                tabular: true
                mono: true
                font.pointSize: Appearance.font.size.small
                font.weight: Appearance.font.weight.strong
                color: Signal.palette.ink
            }
        }

        Row {
            id: barsRow

            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Appearance.spacing.small

            readonly property real barWidth: root.hasData ? Math.max(4, (width - spacing * Math.max(0, root.values.length - 1)) / root.values.length) : 4

            Repeater {
                model: root.hasData ? root.values : []

                Item {
                    id: slot

                    required property int index
                    required property var modelData

                    readonly property real ratio: Math.max(0, Math.min(1, root.valueAt(modelData) / root.resolvedMax))
                    readonly property bool hovered: hover.hovered || root.hoveredIndex === index

                    width: barsRow.barWidth
                    height: barsRow.height

                    HoverHandler {
                        id: hover

                        onHoveredChanged: {
                            if (hovered)
                                root.hoveredIndex = slot.index;
                            else if (root.hoveredIndex === slot.index)
                                root.hoveredIndex = -1;
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: Math.max(2, Math.round(parent.height * slot.ratio))
                        radius: Appearance.rounding.small
                        color: slot.hovered ? root.highlightColor : root.barColor

                        Behavior on height {
                            enabled: root.visible && Choreography.animated
                            MotionAnim {
                                kind: "settleFast"
                            }
                        }

                        Behavior on color {
                            enabled: root.visible && Choreography.animated
                            ColorAnimation {
                                duration: Choreography.brief
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Choreography.curves.standard
                            }
                        }
                    }
                }
            }
        }

        Row {
            visible: root.showLabels && root.hasData
            Layout.fillWidth: true
            spacing: barsRow.spacing

            Repeater {
                model: root.showLabels && root.hasData ? root.values : []

                StyledText {
                    required property int index
                    required property var modelData

                    width: barsRow.barWidth
                    horizontalAlignment: Text.AlignHCenter
                    text: (modelData && typeof modelData === "object" && modelData.shortLabel) ? String(modelData.shortLabel) : root.labelAt(modelData, index)
                    mono: true
                    font.pointSize: Math.max(8, Appearance.font.size.small - 2)
                    color: root.hoveredIndex === index ? Signal.palette.ink : Signal.palette.inkMuted
                    elide: Text.ElideRight
                }
            }
        }
    }
}
