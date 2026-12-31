pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Lazy floating inspector popover for the built-in Audio Visualiser.
// Matches DesktopWidgetInspector's Signal aesthetic.
Rectangle {
    id: root

    required property Item anchorItem
    required property Item area

    signal closeRequested
    signal beforeMutate
    signal resetLayoutRequested

    readonly property int popoverWidth: 296
    readonly property int gap: Appearance.spacing.normal
    readonly property bool placeLeft: anchorItem && area ? (anchorItem.x + anchorItem.width + gap + popoverWidth > area.width && anchorItem.x - gap - popoverWidth >= 0) : false
    readonly property real preferredX: anchorItem ? (root.placeLeft ? anchorItem.x - root.popoverWidth - root.gap : anchorItem.x + anchorItem.width + root.gap) : 0
    readonly property real preferredY: anchorItem ? anchorItem.y : 0
    readonly property bool isFloating: Config.background.visualiser.layoutMode === "floating"

    x: root.area ? Math.max(0, Math.min(root.area.width - width, Math.round(root.preferredX))) : 0
    y: root.area ? Math.max(0, Math.min(root.area.height - height, Math.round(root.preferredY))) : 0
    width: root.popoverWidth
    height: Math.min(root.area ? Math.max(200, root.area.height - Appearance.padding.normal * 2) : 640, body.implicitHeight + Appearance.padding.larger * 2)
    z: 2200

    radius: Appearance.rounding.normal
    color: Signal.palette.lifted
    border.width: 1
    border.color: Signal.palette.ruleStrong
    focus: true

    Keys.onEscapePressed: event => {
        root.closeRequested();
        event.accepted = true;
    }

    function updateVis(mutateFn: var): void {
        root.beforeMutate();
        mutateFn();
        Config.save();
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: Appearance.padding.larger
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: body

            width: parent.width
            spacing: Appearance.spacing.normal

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Rectangle {
                    width: 2
                    height: 14
                    color: Signal.palette.signal
                }

                StyledText {
                    Layout.fillWidth: true
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Appearance.font.size.small * 0.08
                    color: Signal.palette.ink
                    elide: Text.ElideRight
                    text: qsTr("Audio Visualiser")
                }

                InspectorChip {
                    glyph: "x"
                    accessibleName: qsTr("Close Audio Visualiser inspector")
                    onActivated: root.closeRequested()
                }
            }

            // Layout mode.
            SectionLabel {
                text: qsTr("Layout")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "split-bottom", label: qsTr("Split bottom") },
                        { id: "floating", label: qsTr("Floating") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.visualiser.layoutMode === modelData.id
                        onActivated: root.updateVis(() => Config.background.visualiser.layoutMode = modelData.id)
                    }
                }
            }

            // Style & Direction.
            SectionLabel {
                text: qsTr("Style & direction")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "bars", label: qsTr("Bars") },
                        { id: "segmented", label: qsTr("Segmented") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.visualiser.style === modelData.id
                        onActivated: root.updateVis(() => Config.background.visualiser.style = modelData.id)
                    }
                }

                Repeater {
                    model: [
                        { id: "bottom", label: qsTr("Bottom") },
                        { id: "top", label: qsTr("Top") },
                        { id: "left", label: qsTr("Left") },
                        { id: "right", label: qsTr("Right") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.visualiser.direction === modelData.id
                        onActivated: root.updateVis(() => Config.background.visualiser.direction = modelData.id)
                    }
                }
            }

            // Bands (0 = Auto, or 16..128).
            RowLayout {
                Layout.fillWidth: true

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Bands")
                }

                InspectorPill {
                    label: qsTr("Auto")
                    active: Config.background.visualiser.bands === 0
                    onActivated: root.updateVis(() => Config.background.visualiser.bands = 0)
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: Config.background.visualiser.bands === 0 ? qsTr("Auto (%1)").arg(Config.services.visualiserBars) : String(Config.background.visualiser.bands)
                }
            }

            StyledSlider {
                Layout.fillWidth: true
                from: 16
                to: 128
                stepSize: 4
                value: Config.background.visualiser.bands > 0 ? Config.background.visualiser.bands : Config.services.visualiserBars
                accessibleName: qsTr("Audio Visualiser bands")
                onMoved: root.updateVis(() => Config.background.visualiser.bands = Math.round(value))
            }

            // Rounding (0..10 px).
            RowLayout {
                Layout.fillWidth: true

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Bar rounding")
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: `${Math.round(roundingSlider.value)}px`
                }
            }

            StyledSlider {
                id: roundingSlider

                Layout.fillWidth: true
                from: 0
                to: 10
                stepSize: 1
                value: Math.round(Config.background.visualiser.rounding)
                accessibleName: qsTr("Audio Visualiser bar rounding")
                onMoved: root.updateVis(() => Config.background.visualiser.rounding = Math.round(value))
            }

            // Spacing (0..2).
            RowLayout {
                Layout.fillWidth: true

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Spacing")
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: `${Math.round(spacingSlider.value * 100)}%`
                }
            }

            StyledSlider {
                id: spacingSlider

                Layout.fillWidth: true
                from: 0
                to: 2
                stepSize: 0.1
                value: Config.background.visualiser.spacing
                accessibleName: qsTr("Audio Visualiser spacing")
                onMoved: root.updateVis(() => Config.background.visualiser.spacing = Math.round(value * 10) / 10)
            }

            // Opacity (10..100%).
            RowLayout {
                Layout.fillWidth: true

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Opacity")
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: `${Math.round(opacitySlider.value)}%`
                }
            }

            StyledSlider {
                id: opacitySlider

                Layout.fillWidth: true
                from: 10
                to: 100
                stepSize: 5
                value: Math.round(Config.background.visualiser.opacity * 100)
                accessibleName: qsTr("Audio Visualiser opacity")
                onMoved: root.updateVis(() => Config.background.visualiser.opacity = Math.round(value) / 100)
            }

            // Options.
            SectionLabel {
                text: qsTr("Options")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                InspectorPill {
                    label: qsTr("Peak hold")
                    active: Config.background.visualiser.peakHold
                    onActivated: root.updateVis(() => Config.background.visualiser.peakHold = !Config.background.visualiser.peakHold)
                }

                InspectorPill {
                    label: qsTr("Auto-hide")
                    active: Config.background.visualiser.autoHide
                    onActivated: root.updateVis(() => Config.background.visualiser.autoHide = !Config.background.visualiser.autoHide)
                }

                InspectorPill {
                    label: qsTr("Blur")
                    active: Config.background.visualiser.blur
                    onActivated: root.updateVis(() => Config.background.visualiser.blur = !Config.background.visualiser.blur)
                }
            }

            // Color role & custom swatches.
            SectionLabel {
                text: qsTr("Color")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "phosphor", label: qsTr("Phosphor") },
                        { id: "signal", label: qsTr("Signal") },
                        { id: "cue", label: qsTr("Cue") },
                        { id: "ink", label: qsTr("Ink") },
                        { id: "custom", label: qsTr("Custom") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.visualiser.colorRole === modelData.id
                        onActivated: root.updateVis(() => Config.background.visualiser.colorRole = modelData.id)
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                visible: Config.background.visualiser.colorRole === "custom"
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: ["#7FD69A", "#E8A03C", "#6CB6FF", "#F47067", "#C678DD", "#FFFFFF"]

                    delegate: Rectangle {
                        id: swatch

                        required property string modelData

                        readonly property bool picked: Config.background.visualiser.customColor.toLowerCase() === modelData.toLowerCase()

                        width: 24
                        height: 24
                        radius: Appearance.rounding.small
                        color: modelData
                        border.width: swatch.picked ? 2 : 1
                        border.color: swatch.picked ? Signal.palette.signal : Signal.palette.ruleStrong
                        activeFocusOnTab: true

                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Visualiser custom color %1").arg(modelData)
                        Accessible.onPressAction: root.updateVis(() => Config.background.visualiser.customColor = modelData)

                        Keys.onReturnPressed: event => {
                            root.updateVis(() => Config.background.visualiser.customColor = modelData);
                            event.accepted = true;
                        }
                        Keys.onSpacePressed: event => {
                            root.updateVis(() => Config.background.visualiser.customColor = modelData);
                            event.accepted = true;
                        }

                        FocusRing {
                            radius: swatch.radius + 2
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.updateVis(() => Config.background.visualiser.customColor = modelData)
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Signal.palette.rule
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                InspectorPill {
                    visible: root.isFloating
                    label: qsTr("Reset to split bottom")
                    onActivated: root.resetLayoutRequested()
                }

                InspectorPill {
                    label: qsTr("Hide visualiser")
                    danger: true
                    onActivated: {
                        root.updateVis(() => Config.background.visualiser.enabled = false);
                        root.closeRequested();
                    }
                }
            }
        }
    }

    component SectionLabel: StyledText {
        mono: true
        font.pointSize: Appearance.font.size.small
        font.capitalization: Font.AllUppercase
        font.letterSpacing: Appearance.font.size.small * 0.06
        color: Signal.palette.inkMuted
    }

    component InspectorPill: Rectangle {
        id: pill

        property string label: ""
        property bool active: false
        property bool danger: false

        signal activated

        width: Math.max(24, pillText.implicitWidth + Appearance.padding.normal * 2)
        height: 24
        radius: Appearance.rounding.small
        color: pill.active ? Signal.palette.signal : pill.danger ? (pillMouse.containsMouse ? Signal.palette.alertWell : Signal.palette.panel) : pillMouse.containsMouse ? Signal.palette.raised : Signal.palette.panel
        border.width: 1
        border.color: pill.active ? Signal.palette.signal : pill.danger ? Signal.palette.alert : Signal.palette.ruleStrong
        activeFocusOnTab: true

        Keys.onReturnPressed: event => {
            pill.activated();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            pill.activated();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            pill.activated();
            event.accepted = true;
        }

        Accessible.role: Accessible.Button
        Accessible.name: pill.label
        Accessible.onPressAction: pill.activated()

        StyledText {
            id: pillText

            anchors.centerIn: parent
            font.pointSize: Appearance.font.size.small
            color: pill.active ? Signal.palette.onSignal : pill.danger ? Signal.palette.alert : Signal.palette.ink
            text: pill.label
        }

        FocusRing {
            radius: pill.radius + 2
        }

        MouseArea {
            id: pillMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pill.activated()
        }
    }

    component InspectorChip: Rectangle {
        id: chip

        property string glyph: ""
        property string accessibleName: ""

        signal activated

        width: 24
        height: 24
        radius: Appearance.rounding.small
        color: chipMouse.containsMouse ? Signal.palette.raised : Signal.palette.panel
        border.width: 1
        border.color: Signal.palette.ruleStrong
        activeFocusOnTab: true

        Keys.onReturnPressed: event => {
            chip.activated();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            chip.activated();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            chip.activated();
            event.accepted = true;
        }

        Accessible.role: Accessible.Button
        Accessible.name: chip.accessibleName
        Accessible.onPressAction: chip.activated()

        Glyph {
            anchors.centerIn: parent
            name: chip.glyph
            size: Appearance.font.size.small
            color: Signal.palette.ink
        }

        FocusRing {
            radius: chip.radius + 2
        }

        MouseArea {
            id: chipMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.activated()
        }
    }
}
