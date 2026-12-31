pragma ComponentBehavior: Bound

import "dashboardcustomize.js" as DashboardCustomize
import qs.components
import qs.components.atmosphere
import qs.components.controls
import qs.components.filedialog
import qs.components.motion
import qs.modules.plugins
// Qualified: unqualified qs.services would shadow this directory's
// Media/Weather page types with its same-named singletons.
import qs.services as Services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property PersistentProperties visibilities
    required property PersistentProperties state
    required property FileDialog facePicker
    property bool customizing: false
    readonly property real nonAnimWidth: view.implicitWidth + viewWrapper.anchors.margins * 2
    readonly property real nonAnimHeight: tabs.implicitHeight + tabs.anchors.topMargin + (tabCustomizeStrip.visible ? tabCustomizeStrip.implicitHeight + Appearance.spacing.small : 0) + view.implicitHeight + viewWrapper.anchors.margins * 2

    implicitWidth: nonAnimWidth
    implicitHeight: nonAnimHeight

    // Focusable root for S4 keyboard navigation. Escape delivery
    // does NOT depend on Qt item focus: the HyprlandFocusGrab (see
    // Drawers.qml) routes physical keys to this surface on explicit
    // opens, and the central cascade handles them (INTERACTION.md).
    focus: true

    // Tab model (shell#709): native pages first, contributed
    // extension pages (PluginKit 5) next, Extensions last — exactly
    // the pre-contribution order when no extension contributes a tab.
    // Selection resolves by stable key; the legacy integer is only a
    // fallback for state written before keys existed, and a key that
    // names a removed tab falls back to the first tab instead of
    // landing on a neighbour that reused its old index.
    // Room a contributed page may claim: the screen minus the tab
    // strip, drawer margins and a bottom reserve. Native panes are
    // designed to fit; extension pages scroll inside this height.
    readonly property int paneAvailableHeight: Math.max(280, Screen.height - 220)
    readonly property int paneAvailableWidth: Math.max(640, Screen.width - 260)
    readonly property real dashScale: Math.max(0.75, Math.min(1.35, Config.dashboard.scale))
    readonly property int targetPaneWidth: Math.round(Math.max(720, Math.min(1400, Config.dashboard.paneWidth)) * dashScale)
    // Minimum pane footprint so empty/loading tabs (e.g. Extensions) never
    // collapse the top dashboard drawer or squash the tab bar.
    readonly property int minPaneWidth: Math.max(540, Math.round(720 * dashScale))
    readonly property int minPaneHeight: Math.max(220, Math.round(300 * dashScale))
    readonly property var extensionTabs: extStable.list
    readonly property var nativeTabDefs: [
        { key: "dash", glyph: "dashboard", label: "Dashboard" },
        { key: "media", glyph: "playlist", label: "Media" },
        { key: "performance", glyph: "gauge", label: "Performance" },
        { key: "weather", glyph: "cloud", label: "Weather" },
        { key: "workspaces", glyph: "layout-grid", label: "Workspaces" }
    ]
    readonly property var tailTabDefs: [
        { key: "extensions", glyph: "puzzle", label: "Extensions" }
    ]
    readonly property var allTabDefs: DashboardCustomize.canonicalTabs(
        root.nativeTabDefs,
        root.extensionTabs.map(t => ({ key: t.key, glyph: t.glyph, label: t.title })),
        root.tailTabDefs
    )
    readonly property var rawTabKeys: root.allTabDefs.map(t => t.key)
    // Native labels stay untranslated keys here; Tabs.qml renders
    // them through qsTr (its historical translation context), while
    // contributed titles are the extension's own manifest strings.
    readonly property var tabItems: DashboardCustomize.resolvedTabs(
        root.nativeTabDefs,
        root.extensionTabs.map(t => ({ key: t.key, glyph: t.glyph, label: t.title })),
        root.tailTabDefs,
        Config.dashboard.tabOrder,
        Config.dashboard.hiddenTabs
    )
    readonly property int currentIndex: {
        const key = "currentTabKey" in root.state ? root.state.currentTabKey : "";
        if (key !== "") {
            const byKey = root.tabItems.findIndex(t => t.key === key);
            return byKey >= 0 ? byKey : 0;
        }
        return Math.max(0, Math.min(root.state.currentTab, root.tabItems.length - 1));
    }
    readonly property string currentTabKey: root.tabItems[root.currentIndex]?.key ?? "dash"

    function rawIndexFor(key: string): int {
        const idx = root.rawTabKeys.indexOf(key);
        return idx >= 0 ? idx : 0;
    }

    function tabOrderFor(key: string): int {
        return root.tabItems.findIndex(t => t.key === key);
    }

    function paneForKey(key: string): Item {
        for (let i = 0; i < row.children.length; i++) {
            const ch = row.children[i];
            if (ch && "paneKey" in ch && ch.paneKey === key)
                return ch;
        }
        return null;
    }

    function paneX(key: string): real {
        let pos = 0;
        for (let i = 0; i < root.tabItems.length; i++) {
            const t = root.tabItems[i];
            if (t.key === key)
                return pos;
            const p = paneForKey(t.key);
            pos += Math.max(p ? p.implicitWidth : 0, root.minPaneWidth);
        }
        return pos;
    }

    function totalRowWidth(): real {
        let total = 0;
        for (let i = 0; i < root.tabItems.length; i++) {
            const p = paneForKey(root.tabItems[i].key);
            total += Math.max(p ? p.implicitWidth : 0, root.minPaneWidth);
        }
        return Math.max(total, root.minPaneWidth);
    }

    function selectTab(index: int): void {
        const clamped = Math.max(0, Math.min(index, root.tabItems.length - 1));
        root.state.currentTab = clamped;
        if ("currentTabKey" in root.state)
            root.state.currentTabKey = root.tabItems[clamped]?.key ?? "";
    }

    // Deep link (`qs ipc call drawers dashboardTab <key>`): the IPC
    // handler records the key and opens the drawer; consume it here
    // once this content (and its tab model) exists.
    function consumePendingTab(): void {
        const key = Services.Plugins.pendingDashboardTabKey;
        if (key === "")
            return;
        const index = root.tabItems.findIndex(t => t.key === key);
        if (index >= 0) {
            root.selectTab(index);
            Services.Plugins.pendingDashboardTabKey = "";
        }
    }

    Component.onCompleted: consumePendingTab()
    onTabItemsChanged: consumePendingTab()

    Connections {
        target: Services.Plugins

        function onPendingDashboardTabKeyChanged(): void {
            root.consumePendingTab();
        }
    }

    StableList {
        id: extStable

        source: Services.Plugins.dashboardTabList()
    }

    AtmosphereTexture {
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: Services.VisualTokens.surfaceRadius
        bottomRightRadius: Services.VisualTokens.surfaceRadius
    }

    Tabs {
        id: tabs

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: customizeBtn.left
        anchors.topMargin: Appearance.padding.normal
        anchors.leftMargin: Appearance.padding.large
        anchors.rightMargin: Appearance.spacing.small

        nonAnimWidth: Math.max(200, root.nonAnimWidth - Appearance.padding.large * 2 - customizeBtn.implicitWidth - Appearance.spacing.small)
        state: root.state
        tabItems: root.tabItems
        selectedIndex: root.currentIndex
    }

    IconTextButton {
        id: customizeBtn

        anchors.right: parent.right
        anchors.verticalCenter: tabs.verticalCenter
        anchors.rightMargin: Appearance.padding.large

        icon: "adjustments"
        text: qsTr("Customize")
        type: IconTextButton.Tonal
        toggle: true
        checked: root.customizing
        horizontalPadding: Appearance.padding.normal
        verticalPadding: Appearance.padding.smaller
        font.pointSize: Appearance.font.size.small
        Accessible.name: root.customizing ? qsTr("Done customizing dashboard") : qsTr("Customize dashboard tiles and tabs")
        onClicked: root.customizing = !root.customizing
    }

    TabCustomizeStrip {
        id: tabCustomizeStrip

        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: Appearance.spacing.small
        anchors.leftMargin: Appearance.padding.large
        anchors.rightMargin: Appearance.padding.large
        visible: root.customizing
        allTabs: root.allTabDefs
    }

    Item {
        id: viewWrapper

        anchors.top: tabCustomizeStrip.visible ? tabCustomizeStrip.bottom : tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Appearance.padding.large
        anchors.topMargin: tabCustomizeStrip.visible ? Appearance.spacing.small : Appearance.padding.large

        clip: true
        layer.enabled: view.sliding

        Flickable {
            id: view

            // Real clip (the rounded ClippingRectangle clips by shader and
            // leaves clip false): FocusMode skips off-screen neighbour panes.
            clip: true

            readonly property int currentIndex: root.rawIndexFor(root.currentTabKey)
            readonly property Item currentItem: root.paneForKey(root.currentTabKey) ?? row.children[0]
            readonly property bool sliding: moving || dragging || (currentItem ? Math.abs(contentX - currentItem.x) > 0.5 : false)

            anchors.fill: parent

            flickableDirection: Flickable.HorizontalFlick

            implicitWidth: Math.max(currentItem ? currentItem.implicitWidth : 0, root.minPaneWidth)
            implicitHeight: Math.max(currentItem ? currentItem.implicitHeight : 0, root.minPaneHeight)

            contentX: currentItem ? currentItem.x : 0
            contentWidth: row.implicitWidth
            contentHeight: row.implicitHeight

            onContentXChanged: {
                if (!moving)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 2)
                    root.selectTab(Math.min(root.currentIndex + 1, tabs.count - 1));
                else if (x < -currentItem.implicitWidth / 2)
                    root.selectTab(Math.max(root.currentIndex - 1, 0));
            }

            onDragEnded: {
                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 10)
                    root.selectTab(Math.min(root.currentIndex + 1, tabs.count - 1));
                else if (x < -currentItem.implicitWidth / 10)
                    root.selectTab(Math.max(root.currentIndex - 1, 0));
                else
                    contentX = Qt.binding(() => currentItem ? currentItem.x : 0);
            }

            Item {
                id: row

                implicitWidth: root.totalRowWidth()
                implicitHeight: view.currentItem ? view.currentItem.implicitHeight : root.minPaneHeight

                Pane {
                    index: 0
                    tabKey: "dash"
                    sourceComponent: Dash {
                        visibilities: root.visibilities
                        state: root.state
                        facePicker: root.facePicker
                        customizing: root.customizing
                        dashScale: root.dashScale
                        paneWidth: root.targetPaneWidth
                    }
                }

                Pane {
                    index: 1
                    tabKey: "media"
                    sourceComponent: Media {
                        visibilities: root.visibilities
                        paneWidth: root.targetPaneWidth
                    }
                }

                Pane {
                    index: 2
                    tabKey: "performance"
                    sourceComponent: Performance {
                        maxHeight: root.paneAvailableHeight
                        paneWidth: root.targetPaneWidth
                    }
                }

                Pane {
                    index: 3
                    tabKey: "weather"
                    sourceComponent: Weather {
                        paneWidth: root.targetPaneWidth
                    }
                }

                Pane {
                    index: 4
                    tabKey: "workspaces"
                    sourceComponent: Workspaces {
                        paneWidth: root.targetPaneWidth
                    }
                }

                Repeater {
                    model: root.extensionTabs

                    ExtPane {}
                }

                Pane {
                    index: 5 + root.extensionTabs.length
                    tabKey: "extensions"
                    sourceComponent: Extensions {
                        paneWidth: root.targetPaneWidth
                    }
                }
            }

            // Pane slide is position: settle (§11 table, dashboard tabs).
            Behavior on contentX {
                MotionAnim {
                    kind: "settle"
                }
            }
        }
    }

    // Tab content size switch is size: settle (§11 table).
    Behavior on implicitWidth {
        MotionAnim {
            kind: "settle"
        }
    }

    Behavior on implicitHeight {
        MotionAnim {
            kind: "settle"
        }
    }

    component Pane: Loader {
        id: pane

        required property int index
        required property string tabKey
        readonly property string paneKey: tabKey
        readonly property int orderIndex: root.tabOrderFor(tabKey)
        readonly property bool isCurrent: pane.index === view.currentIndex

        visible: orderIndex >= 0
        x: orderIndex >= 0 ? root.paneX(tabKey) : 0
        y: 0

        Component.onCompleted: active = Qt.binding(() => {
            // Keep the current tab and its neighbours loaded. Deliberately
            // geometry-free: deriving this from visibleArea loops back into
            // the panes' implicit sizes (binding loop).
            return pane.orderIndex >= 0 && Math.abs(pane.orderIndex - root.currentIndex) <= 1;
        })

        // Keep Loader.visible true for visible tabs so coordinates stay valid for
        // horizontal slides, while hiding settled offscreen pane items so
        // Shape.CurveRenderer never bleeds outside the Dashboard clip.
        Binding {
            target: pane.item
            property: "visible"
            value: pane.isCurrent || view.sliding
            when: pane.item !== null
        }
    }

    // One contributed page (shell#709), hosted exactly like a native
    // Pane: lazy (current ± neighbour) in its own failure-isolated
    // Loader (PluginDashboardTab owns the plugin Loader and errors).
    component ExtPane: Loader {
        id: extPane

        required property var modelData
        required property int index
        readonly property string paneKey: modelData.key
        readonly property int orderIndex: root.tabOrderFor(extPane.paneKey)
        readonly property int tabIndex: 5 + index
        readonly property bool isCurrent: extPane.tabIndex === view.currentIndex

        visible: orderIndex >= 0
        x: orderIndex >= 0 ? root.paneX(extPane.paneKey) : 0
        y: 0

        sourceComponent: PluginDashboardTab {
            tab: extPane.modelData
            availableHeight: root.paneAvailableHeight
            availableWidth: root.paneAvailableWidth
        }

        Component.onCompleted: active = Qt.binding(() => extPane.orderIndex >= 0 && Math.abs(extPane.orderIndex - root.currentIndex) <= 1)

        Binding {
            target: extPane.item
            property: "visible"
            value: extPane.isCurrent || view.sliding
            when: extPane.item !== null
        }
    }

    // Atmosphere: warm lamp, soft inner light, vignette, grain (section 17).
    AtmosphereLayer {
        lampOrigin: "topLeft"
        lampReach: 0.8
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: Services.VisualTokens.surfaceRadius
        bottomRightRadius: Services.VisualTokens.surfaceRadius
    }
}
