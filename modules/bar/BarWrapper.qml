pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.config
import qs.services
import "popouts" as BarPopouts
import Quickshell
import QtQuick

Item {
    id: root

    required property ShellScreen screen
    required property PersistentProperties visibilities
    required property BarPopouts.Wrapper popouts
    required property bool disabled
    required property bool frameVisible
    // Resolved bar spec (Config.bar.barsFor): edge, style, reserve, margin,
    // thickness, density, groups.
    required property var spec

    signal contextMenuRequested(string edge, real winX, real winY, var entryInfo)

    readonly property string screenName: screen?.name ?? ""
    readonly property string position: spec.edge
    readonly property string style: spec.style
    readonly property bool vertical: position === "left" || position === "right"
    readonly property bool floating: style !== "attached"
    readonly property bool clear: spec.backdrop === "clear"
    readonly property bool reserves: spec.reserve
    readonly property int frameInset: frameVisible ? Config.border.thickness : 0
    // Body padding is gone: the bar is exactly its density-scaled thickness.
    readonly property int padding: 0
    // Gap between a floating pill and the screen edge; part of the strip so
    // the reservation and panel insets include it.
    readonly property int gap: floating ? spec.margin : 0
    // Size of the bar across its screen edge (including the float gap)
    readonly property int thickness: (root.screen ? Density.thicknessFor(spec.thickness, root.screen) : Density.thickness(spec.thickness)) + padding * 2 + gap
    readonly property int contentWidth: thickness // kept for external references
    readonly property string autoHideMode: spec.autoHide ?? "inherit"
    readonly property bool dodgeMode: autoHideMode === "dodge-active" || autoHideMode === "dodge-windows"
    readonly property bool dodgedByWindows: dodgeMode && Compositor.shouldDodgeBar(root.screen, root.position, root.thickness, root.autoHideMode)
    readonly property bool effectiveAutoHide: {
        if (autoHideMode === "never")
            return false;
        if (autoHideMode === "always")
            return true;
        if (dodgeMode)
            return dodgedByWindows;
        return !Config.bar.persistent;
    }
    readonly property bool hasCustomOpacity: typeof spec.opacity === "number" && spec.opacity >= 0
    readonly property bool hasCustomBorder: typeof spec.borderWidth === "number" && spec.borderWidth >= 0
    readonly property bool hasBarElementAlpha: Signal.transparency.enabled && Math.abs(Signal.elementAlpha("bar") - Signal.transparency.base) > 0.001
    readonly property bool usesOwnSurface: floating || clear || hasCustomOpacity || hasBarElementAlpha || hasCustomBorder
    readonly property int exclusiveZone: reserves && !disabled && (!effectiveAutoHide || visibilities.bar) ? thickness : frameInset
    readonly property bool shouldBeVisible: !disabled && (!effectiveAutoHide || visibilities.bar || revealReady)
    property bool isHovered: false
    property bool edgeHovered: false
    readonly property bool hoverActive: isHovered || edgeHovered
    property bool revealReady: false

    onHoverActiveChanged: {
        if (hoverActive) {
            hideDelayTimer.stop();
            if (revealReady)
                return;
            const delay = Math.max(0, Math.min(600, Config.bar.revealDelayMs));
            if (delay <= 0)
                revealReady = true;
            else
                revealDelayTimer.restart();
        } else {
            revealDelayTimer.stop();
            if (!revealReady)
                return;
            const delay = Math.max(0, Math.min(1200, Config.bar.hideDelayMs));
            if (delay <= 0)
                revealReady = false;
            else
                hideDelayTimer.restart();
        }
    }

    Timer {
        id: revealDelayTimer

        repeat: false
        interval: Math.max(0, Math.min(600, Config.bar.revealDelayMs))
        onTriggered: {
            if (root.hoverActive)
                root.revealReady = true;
        }
    }

    Timer {
        id: hideDelayTimer

        repeat: false
        interval: Math.max(0, Math.min(1200, Config.bar.hideDelayMs))
        onTriggered: {
            if (!root.hoverActive)
                root.revealReady = false;
        }
    }

    clip: true

    // Animated size along the bar's main axis
    readonly property int currentThickness: vertical ? implicitWidth : implicitHeight
    readonly property Item visualItem: content.item?.visualItem ?? null
    readonly property real visualX: x + (visualItem?.x ?? 0)
    readonly property real visualY: y + (visualItem?.y ?? 0)
    readonly property real visualWidth: visualItem?.width ?? 0
    readonly property real visualHeight: visualItem?.height ?? 0
    // Every visible island, in the parent's (drawers window) coordinates
    readonly property var visualRects: visible ? (content.item?.visualRects ?? []).map(r => ({
                x: x + r.x,
                y: y + r.y,
                width: r.width,
                height: r.height
            })) : []

    // Shell panels avoid the visible bar even when a floating bar overlays clients.
    readonly property int marginLeft: position === "left" ? currentThickness : frameInset
    readonly property int marginRight: position === "right" ? currentThickness : frameInset
    readonly property int marginTop: position === "top" ? currentThickness : frameInset
    readonly property int marginBottom: position === "bottom" ? currentThickness : frameInset

    // Layer-shell reservations are independent from shell panel placement.
    readonly property int reservedLeft: position === "left" ? exclusiveZone : frameInset
    readonly property int reservedRight: position === "right" ? exclusiveZone : frameInset
    readonly property int reservedTop: position === "top" ? exclusiveZone : frameInset
    readonly property int reservedBottom: position === "bottom" ? exclusiveZone : frameInset

    function containsVisualPoint(px: real, py: real): bool {
        if (!root.visible || !content.item)
            return false;
        return content.item.containsPoint(px - x, py - y);
    }

    function closeTray(): void {
        content.item?.closeTray();
    }

    function checkPopoutAt(px: real, py: real): void {
        content.item?.checkPopoutAt(px - x, py - y);
    }

    function handleWheelAt(px: real, py: real, angleDelta: point): void {
        content.item?.handleWheelAt(px - x, py - y, angleDelta);
    }

    visible: (vertical ? width : height) > frameInset
    implicitWidth: frameInset
    implicitHeight: frameInset

    states: [
        State {
            name: "visibleV"
            when: root.vertical && root.shouldBeVisible

            PropertyChanges {
                root.implicitWidth: root.thickness
            }
        },
        State {
            name: "visibleH"
            when: !root.vertical && root.shouldBeVisible

            PropertyChanges {
                root.implicitHeight: root.thickness
            }
        }
    ]

    transitions: [
        Transition {
            from: ""
            to: "visibleV,visibleH"

            MotionAnim {
                target: root
                properties: "implicitWidth,implicitHeight"
                kind: "settle"
            }
        },
        Transition {
            from: "visibleV,visibleH"
            to: ""

            MotionAnim {
                target: root
                properties: "implicitWidth,implicitHeight"
                kind: "standard"
            }
        }
    ]

    Loader {
        id: content

        // The bar always fills the wrapper (which is the edge strip). Bar.qml
        // positions its inner "pill" itself, which keeps anchors static and
        // avoids anchor conflicts during live config reloads.
        anchors.fill: parent

        active: root.shouldBeVisible || root.visible

        sourceComponent: Bar {
            screen: root.screen
            visibilities: root.visibilities
            popouts: root.popouts
            spec: root.spec
            onContextMenuRequested: (edge, bx, by, entryInfo) => root.contextMenuRequested(edge, root.x + bx, root.y + by, entryInfo)
        }
    }
}
