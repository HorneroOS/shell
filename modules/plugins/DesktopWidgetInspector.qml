pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

// Lazy per-widget appearance & placement inspector popover for Desktop Studio.
// Instantiated only when the user opens it from a widget's edit bar.
Rectangle {
    id: root

    required property string instanceKey
    required property string widgetKey
    required property string widgetTitle
    required property string screenName
    required property bool deck
    required property Item anchorItem
    required property Item area
    required property string surface
    required property real opacityVal
    required property real scaleVal
    required property string accent
    required property string density
    required property string variantId
    required property var variants
    required property bool locked
    required property int zOrder
    required property string pinnedScreen
    required property bool canDuplicate
    required property bool isExtraInstance
    property int radiusVal: -1
    property string borderStyle: "default"
    property string shadowStyle: "default"
    property int paddingVal: -1
    property string tintColor: ""
    property bool showHeader: true
    property bool clickThrough: false
    property bool wcagClamped: false
    property real effectiveAlpha: 1.0

    signal closeRequested
    signal beforeMutate
    signal duplicateRequested
    signal resetGeometryRequested
    signal removeRequested

    readonly property int popoverWidth: 296
    readonly property int gap: Appearance.spacing.normal
    readonly property bool placeLeft: anchorItem && area ? (anchorItem.x + anchorItem.width + gap + popoverWidth > area.width && anchorItem.x - gap - popoverWidth >= 0) : false
    readonly property real preferredX: anchorItem ? (root.placeLeft ? anchorItem.x - root.popoverWidth - root.gap : anchorItem.x + anchorItem.width + root.gap) : 0
    readonly property real preferredY: anchorItem ? anchorItem.y : 0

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

    function setStyleField(key: string, value: var): void {
        root.beforeMutate();
        if (root.deck) {
            Experience.setDeckStyle(Experience.mode, root.widgetKey, key, value);
            return;
        }
        const patch = ({});
        patch[key] = value;
        Config.plugins.setDesktopWidgetStyle(root.instanceKey, patch);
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
                    text: root.widgetTitle
                }

                InspectorChip {
                    glyph: "x"
                    accessibleName: qsTr("Close widget inspector")
                    onActivated: root.closeRequested()
                }
            }

            // Surface style (user widgets; High Contrast overrides to solid).
            SectionLabel {
                visible: !root.deck
                text: Config.appearance.highContrast ? qsTr("Surface (forced solid by High Contrast)") : qsTr("Surface")
            }

            Flow {
                Layout.fillWidth: true
                visible: !root.deck
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "solid", label: qsTr("Solid") },
                        { id: "glass", label: qsTr("Glass") },
                        { id: "blur", label: qsTr("Blur") },
                        { id: "frosted", label: qsTr("Frosted") },
                        { id: "clear", label: qsTr("Clear") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: root.surface === modelData.id
                        enabled: !Config.appearance.highContrast
                        onActivated: root.setStyleField("surface", modelData.id)
                    }
                }
            }

            // Opacity (0–100% for user widgets, 30–100% for deck).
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
                from: root.deck ? 30 : 0
                to: 100
                stepSize: 1
                value: Math.round(root.opacityVal * 100)
                accessibleName: qsTr("Widget opacity")
                enabled: !Config.appearance.highContrast
                onMoved: root.setStyleField("opacity", Math.round(value) / 100)
            }

            // Honest inline indicator when WCAG 2.2 AA contrast floor clamps alpha above the slider.
            Rectangle {
                Layout.fillWidth: true
                visible: root.wcagClamped && !root.deck
                implicitHeight: wcagRow.implicitHeight + Appearance.padding.smaller * 2
                radius: Appearance.rounding.small
                color: Qt.alpha(Signal.palette.cue, 0.14)
                border.width: 1
                border.color: Qt.alpha(Signal.palette.cue, 0.55)

                RowLayout {
                    id: wcagRow

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.smaller
                    spacing: Appearance.spacing.smaller

                    Glyph {
                        name: "shield-check"
                        size: Appearance.font.size.small
                        color: Signal.palette.cue
                    }

                    StyledText {
                        Layout.fillWidth: true
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.ink
                        wrapMode: Text.WordWrap
                        text: qsTr("WCAG contrast floor active (%1%)").arg(Math.round(root.effectiveAlpha * 100))
                    }
                }
            }

            // Scale (75–150%, user widgets).
            RowLayout {
                Layout.fillWidth: true
                visible: !root.deck

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Content scale")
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
                visible: !root.deck
                from: 75
                to: 150
                stepSize: 5
                value: Math.round(root.scaleVal * 100)
                accessibleName: qsTr("Widget content scale")
                onMoved: root.setStyleField("scale", Math.round(value) / 100)
            }

            // Corner radius (Auto or 0–32 px).
            RowLayout {
                Layout.fillWidth: true
                visible: !root.deck

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Corner radius")
                }

                InspectorPill {
                    label: qsTr("Auto")
                    active: root.radiusVal < 0
                    onActivated: root.setStyleField("radius", -1)
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: root.radiusVal < 0 ? qsTr("Auto") : `${root.radiusVal}px`
                }
            }

            StyledSlider {
                id: radiusSlider

                Layout.fillWidth: true
                visible: !root.deck
                from: 0
                to: 32
                stepSize: 1
                value: root.radiusVal >= 0 ? root.radiusVal : Math.round(Appearance.rounding.small)
                accessibleName: qsTr("Widget corner radius")
                onMoved: root.setStyleField("radius", Math.round(value))
            }

            // Border style.
            SectionLabel {
                visible: !root.deck
                text: qsTr("Border")
            }

            Flow {
                Layout.fillWidth: true
                visible: !root.deck
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "default", label: qsTr("Default") },
                        { id: "none", label: qsTr("None") },
                        { id: "hairline", label: qsTr("Hairline") },
                        { id: "accent", label: qsTr("Accent") },
                        { id: "strong", label: qsTr("Strong") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: root.borderStyle === modelData.id
                        onActivated: root.setStyleField("borderStyle", modelData.id)
                    }
                }
            }

            // Shadow.
            SectionLabel {
                visible: !root.deck
                text: qsTr("Shadow")
            }

            Flow {
                Layout.fillWidth: true
                visible: !root.deck
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "default", label: qsTr("Default") },
                        { id: "none", label: qsTr("None") },
                        { id: "subtle", label: qsTr("Subtle") },
                        { id: "elevated", label: qsTr("Elevated") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: root.shadowStyle === modelData.id
                        onActivated: root.setStyleField("shadow", modelData.id)
                    }
                }
            }

            // Padding (Auto = density default, or 0–32 px).
            RowLayout {
                Layout.fillWidth: true
                visible: !root.deck

                SectionLabel {
                    Layout.fillWidth: true
                    text: qsTr("Padding")
                }

                InspectorPill {
                    label: qsTr("Auto")
                    active: root.paddingVal < 0
                    onActivated: root.setStyleField("padding", -1)
                }

                StyledText {
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: root.paddingVal < 0 ? qsTr("Auto") : `${root.paddingVal}px`
                }
            }

            StyledSlider {
                id: paddingSlider

                Layout.fillWidth: true
                visible: !root.deck
                from: 0
                to: 32
                stepSize: 2
                value: root.paddingVal >= 0 ? root.paddingVal : Math.round(Appearance.padding.larger)
                accessibleName: qsTr("Widget inner padding")
                onMoved: root.setStyleField("padding", Math.round(value))
            }

            // Surface tint.
            SectionLabel {
                visible: !root.deck
                text: qsTr("Tint")
            }

            Flow {
                Layout.fillWidth: true
                visible: !root.deck
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "", label: qsTr("Default") },
                        { id: "surface", label: qsTr("Surface") },
                        { id: "signal", label: qsTr("Signal") },
                        { id: "cue", label: qsTr("Cue") },
                        { id: "phosphor", label: qsTr("Phosphor") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: root.tintColor === modelData.id
                        onActivated: root.setStyleField("tintColor", modelData.id)
                    }
                }
            }

            // Accent.
            SectionLabel {
                text: qsTr("Accent")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "default", label: qsTr("Plain") },
                        { id: "signal", label: qsTr("Signal") },
                        { id: "cue", label: qsTr("Cue") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: root.accent === modelData.id
                        onActivated: root.setStyleField("accent", modelData.id)
                    }
                }
            }

            // Density.
            SectionLabel {
                text: qsTr("Density")
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: [
                        { id: "compact", label: qsTr("Compact") },
                        { id: "cozy", label: qsTr("Cozy") },
                        { id: "roomy", label: qsTr("Roomy") }
                    ]

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label
                        active: root.density === modelData.id
                        onActivated: root.setStyleField("density", modelData.id)
                    }
                }
            }

            // Variant picker when declared.
            SectionLabel {
                visible: !root.deck && Array.isArray(root.variants) && root.variants.length > 1
                text: qsTr("Variant")
            }

            Flow {
                Layout.fillWidth: true
                visible: !root.deck && Array.isArray(root.variants) && root.variants.length > 1
                spacing: Appearance.spacing.smaller

                Repeater {
                    model: Array.isArray(root.variants) && root.variants.length > 1 ? root.variants : []

                    delegate: InspectorPill {
                        required property var modelData

                        label: modelData.label || modelData.id
                        active: root.variantId === modelData.id
                        onActivated: root.setStyleField("variant", modelData.id)
                    }
                }
            }

            // Chrome & pointer options (user widgets).
            SectionLabel {
                visible: !root.deck
                text: qsTr("Header & interaction")
            }

            Flow {
                Layout.fillWidth: true
                visible: !root.deck
                spacing: Appearance.spacing.smaller

                InspectorPill {
                    label: root.showHeader ? qsTr("Header: On") : qsTr("Header: Off")
                    active: root.showHeader
                    onActivated: root.setStyleField("showHeader", !root.showHeader)
                }

                InspectorPill {
                    label: root.clickThrough ? qsTr("Click-through: On") : qsTr("Click-through: Off")
                    active: root.clickThrough
                    onActivated: root.setStyleField("clickThrough", !root.clickThrough)
                }
            }

            // Layer order & lock (user widgets).
            SectionLabel {
                visible: !root.deck
                text: qsTr("Placement")
            }

            Flow {
                Layout.fillWidth: true
                visible: !root.deck
                spacing: Appearance.spacing.smaller

                InspectorPill {
                    label: qsTr("Front")
                    onActivated: {
                        root.beforeMutate();
                        Config.plugins.bringDesktopWidgetToFront(root.instanceKey);
                    }
                }

                InspectorPill {
                    label: qsTr("Back")
                    onActivated: {
                        root.beforeMutate();
                        Config.plugins.sendDesktopWidgetToBack(root.instanceKey);
                    }
                }

                InspectorPill {
                    label: root.locked ? qsTr("Unlock") : qsTr("Lock")
                    active: root.locked
                    onActivated: root.setStyleField("locked", !root.locked)
                }

                InspectorPill {
                    visible: Quickshell.screens.length > 1
                    label: root.pinnedScreen === root.screenName ? qsTr("All monitors") : qsTr("This monitor")
                    active: root.pinnedScreen === root.screenName
                    onActivated: root.setStyleField("screen", root.pinnedScreen === root.screenName ? "" : root.screenName)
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
                    visible: root.canDuplicate && !root.deck
                    label: qsTr("Duplicate")
                    onActivated: root.duplicateRequested()
                }

                InspectorPill {
                    label: qsTr("Reset size & pos")
                    onActivated: root.resetGeometryRequested()
                }

                InspectorPill {
                    visible: !root.deck
                    label: root.isExtraInstance ? qsTr("Remove copy") : qsTr("Hide")
                    danger: true
                    onActivated: root.removeRequested()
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
        opacity: pill.enabled ? 1 : 0.45

        Keys.onReturnPressed: event => {
            if (pill.enabled)
                pill.activated();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (pill.enabled)
                pill.activated();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            if (pill.enabled)
                pill.activated();
            event.accepted = true;
        }

        Accessible.role: Accessible.Button
        Accessible.name: pill.label
        Accessible.onPressAction: {
            if (pill.enabled)
                pill.activated();
        }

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
            enabled: pill.enabled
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
