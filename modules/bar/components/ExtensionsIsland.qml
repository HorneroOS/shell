pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import qs.modules.plugins
import QtQuick

// Bar island for extension indicators (shell#441): a structural copy of the
// system tray island (Tray.qml). Same chip and padding, the same Column/Row
// with scale-in add and animated move transitions, the same compact chevron
// whose expansion the bar drives (opens over the chevron, stays open while
// the pointer is in the island or its popout, closes on another entry), and
// the same expressive size animation. Configured like the tray
// (bar.extensions.background / compact / recolour / hiddenIcons).
StyledRect {
    id: root

    // Region tone: the plain Signal palette, or per-region ink on Cockpit Clear.
    property var tone: ClearInk.neutral

    required property ShellScreen screen
    readonly property alias layout: layout
    readonly property alias expandIcon: expandIcon
    property bool vertical: Config.bar.isVerticalFor(screen?.name ?? "")
    // Clear bars draw no chips, as for the tray.
    property bool clear: false
    property var fallbackSections: []
    // False when the owning layout renders no island here (Bar.qml uses
    // this island as the end-group fallback in layouts without an
    // "extensions" entry, gated to the end group).
    property bool surfaceActive: true
    // Responsive host context forwarded to the plugin hosts (#372).
    property string hostEdge: ""
    property bool hostCompact: false
    property int hostThickness: 0
    property string hostScreenName: ""

    // Main-axis ceiling imposed by neighbouring bar groups (-1 = uncapped).
    property real maxMain: -1

    readonly property bool chip: Config.bar.extensions.background && !clear
    // Overflow guard: many enabled indicators used to run over the bar's
    // other groups (18 text indicators overlapped the left group and the
    // clock). When the row would take more than its budget of the bar's main axis
    // it collapses behind the chevron exactly like bar.extensions.compact.
    // The budget is bar.extensions.islandBudget (default 40%). The island is
    // also the overflow sink of the other islands (shell#531).
    readonly property real configuredLimit: (root.vertical ? (root.screen?.height ?? 0) : (root.screen?.width ?? 0)) * Config.bar.extensions.islandBudget / 100
    readonly property real crowdedLimit: root.maxMain >= 0 ? Math.min(configuredLimit, root.maxMain) : configuredLimit
    readonly property bool crowded: !Config.bar.extensions.compact && root.count > 0
        && (root.vertical ? layout.implicitHeight : layout.implicitWidth) + root.padding * 2 > root.crowdedLimit
    readonly property bool compact: Config.bar.extensions.compact || root.crowded
    readonly property int padding: root.chip ? Appearance.padding.normal : Appearance.padding.small
    readonly property int expandSpacing: Appearance.spacing.small
    readonly property int spacing: root.expandSpacing
    readonly property int count: layout.item?.hostCount ?? 0
    readonly property bool showExpand: root.compact && root.count > 0
    readonly property real expandReserveMain: root.showExpand ? ((root.vertical ? expandIcon.implicitHeight : expandIcon.implicitWidth) + root.expandSpacing) : 0
    readonly property bool scrollable: (!root.compact || root.expanded) && (root.vertical ? (layoutFlick.contentHeight > layoutFlick.height + 1) : (layoutFlick.contentWidth > layoutFlick.width + 1))

    function scrollBy(angleDelta: point): bool {
        if ((root.compact && !root.expanded) || !root.scrollable)
            return false;
        const delta = angleDelta.y !== 0 ? angleDelta.y : angleDelta.x;
        if (delta === 0)
            return false;
        const step = -delta * 0.4;
        if (root.vertical) {
            const maxY = Math.max(0, layoutFlick.contentHeight - layoutFlick.height);
            layoutFlick.contentY = Math.max(0, Math.min(maxY, layoutFlick.contentY + step));
        } else {
            const maxX = Math.max(0, layoutFlick.contentWidth - layoutFlick.width);
            layoutFlick.contentX = Math.max(0, Math.min(maxX, layoutFlick.contentX + step));
        }
        return true;
    }

    // Driven by the bar exactly like Tray.expanded (Bar.closeTray resets it).
    property bool expanded

    onExpandedChanged: {
        if (!expanded && root.compact) {
            layoutFlick.contentX = 0;
            layoutFlick.contentY = 0;
        }
    }

    readonly property real rawHeight: {
        if (!root.compact)
            return layout.implicitHeight + root.padding * 2;
        return (root.expanded ? expandIcon.implicitHeight + layout.implicitHeight + root.expandSpacing : expandIcon.implicitHeight) + root.padding * 2;
    }
    readonly property real rawWidth: {
        if (!root.compact)
            return layout.implicitWidth + root.padding * 2;
        return (root.expanded ? expandIcon.implicitWidth + layout.implicitWidth + root.expandSpacing : expandIcon.implicitWidth) + root.padding * 2;
    }
    readonly property real nonAnimHeight: root.maxMain >= 0 ? Math.min(rawHeight, root.maxMain) : rawHeight
    readonly property real nonAnimWidth: root.maxMain >= 0 ? Math.min(rawWidth, root.maxMain) : rawWidth

    // Island cross-axis size (Density.chip): the cell size, shrunk so the
    // island keeps its inset from the bar edge. Set by Bar.qml.
    property int cross: Density.inner

    readonly property real targetImplicitWidth: root.vertical ? root.cross : root.nonAnimWidth
    readonly property real targetImplicitHeight: root.vertical ? root.nonAnimHeight : root.cross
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

    visible: root.surfaceActive && root.count > 0 && (root.vertical ? height > 0 : width > 0)
    implicitWidth: root.targetImplicitWidth
    implicitHeight: root.targetImplicitHeight
    color: Qt.alpha(Signal.tPalette.panel, (root.chip && root.count > 0) ? Signal.tPalette.panel.a : 0)
    radius: Appearance.rounding.small

    Accessible.role: Accessible.Grouping
    Accessible.name: qsTr("Extensions")

    // Overflow sink (shell#531): while this island renders, other islands
    // of the same bar may hand it the indicators they cannot fit. Keyed per
    // bar ("<screen>|<edge>"), matching PluginBarWidgets.barKey.
    property string barEdge: root.hostEdge
    readonly property string sinkKey: `${root.hostScreenName !== "" ? root.hostScreenName : (root.screen?.name ?? "")}|${root.barEdge}`
    // null while not registered.
    property var registeredSink: null
    function syncSink(): void {
        const want = root.surfaceActive && root.screen ? root.sinkKey : null;
        if (want === root.registeredSink)
            return;
        if (root.registeredSink !== null)
            Plugins.setOverflowSink(root.registeredSink, false);
        root.registeredSink = want;
        if (want !== null)
            Plugins.setOverflowSink(want, true);
    }
    onSurfaceActiveChanged: root.syncSink()
    onSinkKeyChanged: root.syncSink()
    Component.onCompleted: root.syncSink()
    Component.onDestruction: {
        if (root.registeredSink !== null)
            Plugins.setOverflowSink(root.registeredSink, false);
    }

    Item {
        id: layoutClip

        x: root.vertical ? (parent.width - width) / 2 : root.padding
        y: root.vertical ? root.padding : (parent.height - height) / 2
        width: root.vertical ? Math.max(root.cross, 28) : Math.max(0, root.width - root.padding * 2 - root.expandReserveMain)
        height: root.vertical ? Math.max(0, root.height - root.padding * 2 - root.expandReserveMain) : Math.max(root.cross, 28)
        clip: true

        Flickable {
            id: layoutFlick

            anchors.fill: parent
            clip: true
            flickableDirection: root.vertical ? Flickable.VerticalFlick : Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: root.vertical ? width : layout.implicitWidth
            contentHeight: root.vertical ? layout.implicitHeight : height
            interactive: root.vertical ? (contentHeight > height + 1) : (contentWidth > width + 1)

            Loader {
                id: layout

                x: root.vertical ? (parent.width - width) / 2 : 0
                y: root.vertical ? 0 : (parent.height - height) / 2

                opacity: root.expanded || !root.compact ? 1 : 0
                enabled: opacity > 0
                sourceComponent: root.vertical ? columnComp : rowComp

                Behavior on opacity {
                    FadeAnim {
                        leaving: !(root.expanded || !root.compact)
                    }
                }
            }
        }
    }

    Component {
        id: columnComp

        Column {
            readonly property int hostCount: items.count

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

            PluginBarWidgets {
                id: items

                vertical: root.vertical
                section: "end"
                acceptOverflow: true
                centerChildren: true
                surfaceActive: root.surfaceActive
                fallbackSections: root.fallbackSections
                hiddenIds: Config.bar.extensions.hiddenIcons
                // Recolour mirrors the tray: icons take the secondary tint;
                // without it the island leaves plugin icon colours alone.
                iconColour: Config.bar.extensions.recolour ? root.tone.ink : "transparent"
                textColour: root.tone.ink
                iconSize: Density.iconPt
                textSize: Density.textPt
                microSize: Density.microPt
                textFamily: Density.dataFamily
                textWeight: Density.textWeight
                edge: root.hostEdge
                barEdge: root.barEdge
                compact: root.hostCompact
                thickness: root.hostThickness > 0 ? root.hostThickness : Density.inner
                screenName: root.hostScreenName !== "" ? root.hostScreenName : (root.screen?.name ?? "")
            }
        }
    }

    Component {
        id: rowComp

        Row {
            readonly property int hostCount: hItems.count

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

            PluginBarWidgets {
                id: hItems

                vertical: root.vertical
                section: "end"
                acceptOverflow: true
                centerChildren: true
                surfaceActive: root.surfaceActive
                fallbackSections: root.fallbackSections
                hiddenIds: Config.bar.extensions.hiddenIcons
                // Recolour mirrors the tray: icons take the secondary tint;
                // without it the island leaves plugin icon colours alone.
                iconColour: Config.bar.extensions.recolour ? root.tone.ink : "transparent"
                textColour: root.tone.ink
                iconSize: Density.iconPt
                textSize: Density.textPt
                microSize: Density.microPt
                textFamily: Density.dataFamily
                textWeight: Density.textWeight
                edge: root.hostEdge
                barEdge: root.barEdge
                compact: root.hostCompact
                thickness: root.hostThickness > 0 ? root.hostThickness : Density.inner
                screenName: root.hostScreenName !== "" ? root.hostScreenName : (root.screen?.name ?? "")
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

        active: root.compact && root.count > 0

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
