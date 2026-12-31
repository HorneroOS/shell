pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import Quickshell.Services.SystemTray
import QtQuick

StyledRect {
    id: root

    // Region tone: the plain Signal palette, or per-region ink on Cockpit Clear.
    property var tone: ClearInk.neutral

    required property ShellScreen screen

    readonly property alias layout: layout
    readonly property alias expandIcon: expandIcon
    // Repeater of the active orientation (exposed by the loaded Column/Row)
    readonly property var items: layout.item?.trayItems ?? null

    ScriptModel {
        id: visibleTrayModel

        values: {
            const hidden = Config.bar.toArray(Config.bar.tray.hiddenIcons)
                .map(s => String(s ?? "").trim().toLowerCase())
                .filter(s => s.length > 0);
            const all = SystemTray.items?.values ?? [];
            if (hidden.length === 0)
                return [...all];
            return [...all].filter(it => {
                if (!it)
                    return false;
                const id = String(it.id ?? "").toLowerCase();
                const title = String(it.title ?? "").toLowerCase();
                return !hidden.some(h => id === h || title === h || id.includes(h));
            });
        }
    }

    // Orientation of the owning bar (set by Bar.qml); defaults to the
    // primary bar for standalone use.
    property bool vertical: Config.bar.isVerticalFor(screen.name)
    // Clear bars draw no chips (set by Bar.qml): the tray sits on the
    // wallpaper like the rest of the bar even with bar.tray.background.
    property bool clear: false
    readonly property bool chip: Config.bar.tray.background && !clear

    readonly property int padding: root.chip ? Appearance.padding.normal : Appearance.padding.small
    readonly property int expandSpacing: Appearance.spacing.small
    readonly property int spacing: root.expandSpacing
    readonly property bool showExpand: Config.bar.tray.compact && (items?.count ?? 0) > 0
    readonly property real expandReserveMain: root.showExpand ? ((root.vertical ? expandIcon.implicitHeight : expandIcon.implicitWidth) + root.expandSpacing) : 0

    property bool expanded

    readonly property real nonAnimHeight: {
        if (!Config.bar.tray.compact)
            return (items?.count ?? 0) > 0 ? layout.implicitHeight + padding * 2 : 0;
        return (items?.count ?? 0) > 0 ? ((expanded ? expandIcon.implicitHeight + layout.implicitHeight + expandSpacing : expandIcon.implicitHeight) + padding * 2) : 0;
    }
    readonly property real nonAnimWidth: {
        if (!Config.bar.tray.compact)
            return (items?.count ?? 0) > 0 ? layout.implicitWidth + padding * 2 : 0;
        return (items?.count ?? 0) > 0 ? ((expanded ? expandIcon.implicitWidth + layout.implicitWidth + expandSpacing : expandIcon.implicitWidth) + padding * 2) : 0;
    }

    // Island cross-axis size (Density.chip): the cell size, shrunk so the
    // island keeps its inset from the bar edge. Set by Bar.qml.
    property int cross: Density.inner

    readonly property real targetImplicitWidth: vertical ? cross : nonAnimWidth
    readonly property real targetImplicitHeight: vertical ? nonAnimHeight : cross
    property string _widthKind: "settle"
    property string _heightKind: "settle"
    onTargetImplicitWidthChanged: {
        const delta = Math.abs(targetImplicitWidth - width);
        _widthKind = (delta > 200 || delta * Choreography.curves.settleOvershoot > 8) ? "enter" : "settle";
    }
    onTargetImplicitHeightChanged: {
        const delta = Math.abs(targetImplicitHeight - height);
        _heightKind = (delta > 200 || delta * Choreography.curves.settleOvershoot > 8) ? "enter" : "settle";
    }

    visible: vertical ? height > 0 : width > 0

    implicitWidth: targetImplicitWidth
    implicitHeight: targetImplicitHeight

    color: Qt.alpha(Signal.tPalette.panel, (root.chip && items.count > 0) ? Signal.tPalette.panel.a : 0)
    radius: Appearance.rounding.small

    Item {
        id: layoutClip

        x: root.vertical ? (parent.width - width) / 2 : root.padding
        y: root.vertical ? root.padding : (parent.height - height) / 2
        width: root.vertical ? Math.max(root.cross, 28) : Math.max(0, root.width - root.padding * 2 - root.expandReserveMain)
        height: root.vertical ? Math.max(0, root.height - root.padding * 2 - root.expandReserveMain) : Math.max(root.cross, 28)
        clip: true

        Loader {
            id: layout

            x: root.vertical ? (parent.width - width) / 2 : 0
            y: root.vertical ? 0 : (parent.height - height) / 2

            opacity: root.expanded || !Config.bar.tray.compact ? 1 : 0
            enabled: opacity > 0

            sourceComponent: root.vertical ? columnComp : rowComp

            Behavior on opacity {
                FadeAnim {
                    leaving: !(root.expanded || !Config.bar.tray.compact)
                }
            }
        }
    }

    Component {
        id: columnComp

        Column {
            readonly property alias trayItems: items

            spacing: Appearance.spacing.small

            add: Transition {
                Anim {
                    properties: "scale"
                    from: 0
                    to: 1
                    easing.bezierCurve: Appearance.anim.curves.enter
                }
            }

            move: Transition {
                Anim {
                    properties: "scale"
                    to: 1
                    easing.bezierCurve: Appearance.anim.curves.enter
                }
                Anim {
                    properties: "x,y"
                }
            }

            Repeater {
                id: items

                model: visibleTrayModel

                TrayItem {
                    tone: root.tone
                }
            }
        }
    }

    Component {
        id: rowComp

        Row {
            readonly property alias trayItems: hItems

            spacing: Appearance.spacing.small

            add: Transition {
                Anim {
                    properties: "scale"
                    from: 0
                    to: 1
                    easing.bezierCurve: Appearance.anim.curves.enter
                }
            }

            move: Transition {
                Anim {
                    properties: "scale"
                    to: 1
                    easing.bezierCurve: Appearance.anim.curves.enter
                }
                Anim {
                    properties: "x,y"
                }
            }

            Repeater {
                id: hItems

                model: visibleTrayModel

                TrayItem {
                    tone: root.tone
                }
            }
        }
    }

    Loader {
        id: expandIcon

        anchors.horizontalCenter: root.vertical ? parent.horizontalCenter : undefined
        anchors.bottom: root.vertical ? parent.bottom : undefined
        anchors.bottomMargin: root.vertical ? root.padding : 0
        anchors.verticalCenter: root.vertical ? undefined : parent.verticalCenter
        anchors.right: root.vertical ? undefined : parent.right
        anchors.rightMargin: root.vertical ? 0 : root.padding

        active: Config.bar.tray.compact && (items?.count ?? 0) > 0

        sourceComponent: Item {
            implicitWidth: expandIconInner.implicitWidth
            implicitHeight: expandIconInner.implicitHeight

            Glyph {
                id: expandIconInner

                anchors.centerIn: parent
                name: root.vertical ? "chevron-up" : "chevron-right"
                color: root.tone.ink
                font.pointSize: Density.iconPt
                rotation: root.expanded ? 180 : 0

                Behavior on rotation {
                    Anim {}
                }
            }
        }
    }

    Behavior on implicitHeight {
        MotionAnim {
            kind: root._heightKind
            speed: "settle"
        }
    }

    Behavior on implicitWidth {
        MotionAnim {
            kind: root._widthKind
            speed: "settle"
        }
    }
}
