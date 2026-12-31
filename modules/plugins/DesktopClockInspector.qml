pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Lazy floating inspector popover for the built-in DesktopClock.
// Matches DesktopWidgetInspector's Signal aesthetic so built-in elements have
// full Desktop Studio customization parity.
Rectangle {
    id: root

    required property Item anchorItem
    required property Item area

    signal closeRequested
    signal beforeMutate
    signal resetAnchorRequested

    readonly property int popoverWidth: 296
    readonly property int gap: Appearance.spacing.normal
    readonly property bool placeLeft: anchorItem && area ? (anchorItem.x + anchorItem.width + gap + popoverWidth > area.width && anchorItem.x - gap - popoverWidth >= 0) : false
    readonly property real preferredX: anchorItem ? (root.placeLeft ? anchorItem.x - root.popoverWidth - root.gap : anchorItem.x + anchorItem.width + root.gap) : 0
    readonly property real preferredY: anchorItem ? anchorItem.y : 0
    readonly property bool freePlaced: Config.background.desktopClock.fx >= 0 && Config.background.desktopClock.fy >= 0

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

    function updateClock(mutateFn: var): void {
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
                    text: qsTr("Desktop Clock")
                }

                InspectorChip {
                    glyph: "x"
                    accessibleName: qsTr("Close Desktop Clock inspector")
                    onActivated: root.closeRequested()
                }
            }

            // Time format & visibility toggles.
            SectionLabel {
                text: qsTr("Time format")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "auto", label: qsTr("Auto") },
                        { id: "12h", label: qsTr("12h") },
                        { id: "24h", label: qsTr("24h") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.desktopClock.timeFormat === modelData.id
                        onActivated: root.updateClock(() => Config.background.desktopClock.timeFormat = modelData.id)
                    }
                }

                InspectorPill {
                    label: qsTr("Seconds")
                    active: Config.background.desktopClock.showSeconds
                    onActivated: root.updateClock(() => Config.background.desktopClock.showSeconds = !Config.background.desktopClock.showSeconds)
                }

                InspectorPill {
                    label: qsTr("Date")
                    active: Config.background.desktopClock.showDate
                    onActivated: root.updateClock(() => Config.background.desktopClock.showDate = !Config.background.desktopClock.showDate)
                }
            }

            // Layout & alignment.
            SectionLabel {
                text: qsTr("Layout & align")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "horizontal", label: qsTr("Horizontal") },
                        { id: "stacked", label: qsTr("Stacked") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.desktopClock.layout === modelData.id
                        onActivated: root.updateClock(() => Config.background.desktopClock.layout = modelData.id)
                    }
                }

                Repeater {
                    model: [
                        { id: "left", label: qsTr("Left") },
                        { id: "center", label: qsTr("Center") },
                        { id: "right", label: qsTr("Right") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.desktopClock.align === modelData.id
                        onActivated: root.updateClock(() => Config.background.desktopClock.align = modelData.id)
                    }
                }
            }

            // Scale slider (60–200%).
            RowLayout {
                Layout.fillWidth: true

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Scale")
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: `${Math.round(scaleSlider.value)}%`
                }
            }

            StyledSlider {
                id: scaleSlider

                Layout.fillWidth: true
                from: 60
                to: 200
                stepSize: 5
                value: Math.round(Config.background.desktopClock.scale * 100)
                accessibleName: qsTr("Desktop Clock scale")
                onMoved: root.updateClock(() => Config.background.desktopClock.scale = Math.round(value) / 100)
            }

            // Font weight (300..700).
            SectionLabel {
                text: qsTr("Font weight")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { w: 300, label: qsTr("Light") },
                        { w: 400, label: qsTr("Regular") },
                        { w: 500, label: qsTr("Medium") },
                        { w: 600, label: qsTr("Semi") },
                        { w: 700, label: qsTr("Bold") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.desktopClock.fontWeight === modelData.w
                        onActivated: root.updateClock(() => Config.background.desktopClock.fontWeight = modelData.w)
                    }
                }
            }

            // Surface style.
            SectionLabel {
                text: qsTr("Surface")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "inherit", label: qsTr("Inherit") },
                        { id: "none", label: qsTr("None") },
                        { id: "solid", label: qsTr("Solid") },
                        { id: "glass", label: qsTr("Glass") },
                        { id: "blur", label: qsTr("Blur") },
                        { id: "frosted", label: qsTr("Frosted") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: Config.background.desktopClock.surface === modelData.id
                        onActivated: root.updateClock(() => Config.background.desktopClock.surface = modelData.id)
                    }
                }
            }

            // Background opacity.
            RowLayout {
                Layout.fillWidth: true

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Plate opacity")
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: `${Math.round(bgOpacitySlider.value)}%`
                }
            }

            StyledSlider {
                id: bgOpacitySlider

                Layout.fillWidth: true
                from: 0
                to: 100
                stepSize: 5
                value: Math.round(Config.background.desktopClock.background.opacity * 100)
                accessibleName: qsTr("Desktop Clock plate opacity")
                onMoved: root.updateClock(() => Config.background.desktopClock.background.opacity = Math.round(value) / 100)
            }

            // Corner radius.
            RowLayout {
                Layout.fillWidth: true

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Corner radius")
                }

                InspectorPill {
                    label: qsTr("Auto")
                    active: Config.background.desktopClock.cornerRadius < 0
                    onActivated: root.updateClock(() => Config.background.desktopClock.cornerRadius = -1)
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: Config.background.desktopClock.cornerRadius < 0 ? qsTr("Auto") : `${Config.background.desktopClock.cornerRadius}px`
                }
            }

            StyledSlider {
                Layout.fillWidth: true
                from: 0
                to: 32
                stepSize: 1
                value: Config.background.desktopClock.cornerRadius >= 0 ? Config.background.desktopClock.cornerRadius : Math.round(VisualTokens.surfaceRadius)
                accessibleName: qsTr("Desktop Clock corner radius")
                onMoved: root.updateClock(() => Config.background.desktopClock.cornerRadius = Math.round(value))
            }

            // Color & Shadow.
            SectionLabel {
                text: qsTr("Color & shadow")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                InspectorPill {
                    label: qsTr("Shadow")
                    active: Config.background.desktopClock.shadow.enabled
                    onActivated: root.updateClock(() => Config.background.desktopClock.shadow.enabled = !Config.background.desktopClock.shadow.enabled)
                }

                InspectorPill {
                    label: qsTr("Invert")
                    active: Config.background.desktopClock.invertColors
                    onActivated: root.updateClock(() => Config.background.desktopClock.invertColors = !Config.background.desktopClock.invertColors)
                }

                InspectorPill {
                    label: qsTr("Auto color")
                    active: Config.background.desktopClock.customColor === ""
                    onActivated: root.updateClock(() => Config.background.desktopClock.customColor = "")
                }

                Repeater {
                    model: ["#FFFFFF", "#14171A", "#E8A03C", "#7FD69A", "#6CB6FF", "#F47067"]

                    delegate: Rectangle {
                        id: swatch

                        required property string modelData

                        readonly property bool picked: Config.background.desktopClock.customColor.toLowerCase() === modelData.toLowerCase()

                        width: 24
                        height: 24
                        radius: Appearance.rounding.small
                        color: modelData
                        border.width: swatch.picked ? 2 : 1
                        border.color: swatch.picked ? Signal.palette.signal : Signal.palette.ruleStrong
                        activeFocusOnTab: true

                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Clock custom color %1").arg(modelData)
                        Accessible.onPressAction: root.updateClock(() => Config.background.desktopClock.customColor = modelData)

                        Keys.onReturnPressed: event => {
                            root.updateClock(() => Config.background.desktopClock.customColor = modelData);
                            event.accepted = true;
                        }
                        Keys.onSpacePressed: event => {
                            root.updateClock(() => Config.background.desktopClock.customColor = modelData);
                            event.accepted = true;
                        }

                        FocusRing {
                            radius: swatch.radius + 2
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.updateClock(() => Config.background.desktopClock.customColor = modelData)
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
                    visible: root.freePlaced
                    label: qsTr("Reset to anchor")
                    onActivated: root.resetAnchorRequested()
                }

                InspectorPill {
                    label: qsTr("Hide clock")
                    danger: true
                    onActivated: {
                        root.updateClock(() => Config.background.desktopClock.enabled = false);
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
