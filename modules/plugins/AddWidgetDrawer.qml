pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import qs.modules.controlcenter
import QtQuick
import QtQuick.Layouts

// Live searchable slide-open "+ Add Widget" drawer for Desktop Studio.
// Lists built-in Desktop Clock & Audio Visualiser toggles alongside every
// enabled plugin's `desktopWidgets` and `surfaces.desktop` descriptors, with
// category filter pills, live status badges ("On screen" / "No room" /
// "Disabled"), and direct handoff to Control Center › Extensions.
Rectangle {
    id: root

    required property string screenName
    required property real hostWidth
    required property real hostHeight

    signal closeRequested
    signal beforeMutate
    signal widgetAdded(string widgetKey)

    property string searchQuery: ""
    property string activeCategory: "all"

    readonly property var categoryPills: [
        { id: "all", label: qsTr("All") },
        { id: "builtin", label: qsTr("Built-in") },
        { id: "system", label: qsTr("System") },
        { id: "media", label: qsTr("Media") },
        { id: "productivity", label: qsTr("Productivity") },
        { id: "catalog", label: qsTr("Catalog") }
    ]

    readonly property var builtinItems: [
        {
            id: "builtin:clock",
            title: qsTr("Desktop Clock"),
            pluginName: qsTr("Built-in"),
            category: "builtin",
            description: qsTr("Draggable clock and date overlay on the desktop canvas."),
            glyph: "clock",
            enabled: Config.background.desktopClock.enabled,
            sizeText: `${Math.round(Config.background.desktopClock.scale * 100)}%`
        },
        {
            id: "builtin:visualiser",
            title: qsTr("Audio Visualiser"),
            pluginName: qsTr("Built-in"),
            category: "builtin",
            description: qsTr("Live spectrum bars that can sit split-bottom or float freely."),
            glyph: "wave-sine",
            enabled: Config.background.visualiser.enabled,
            sizeText: Config.background.visualiser.layoutMode === "floating" ? `${Config.background.visualiser.width} × ${Config.background.visualiser.height}` : qsTr("Split bottom")
        }
    ]

    readonly property var allDescriptors: Plugins.allDesktopWidgetDescriptors()
    readonly property var catalogDescriptors: Plugins.catalogDesktopWidgetDescriptors()

    function matchesQuery(item: var, query: string): bool {
        if (query === "")
            return true;
        const hay = `${item.title ?? ""} ${item.pluginName ?? ""} ${item.description ?? ""} ${item.widgetId ?? ""} ${item.category ?? ""}`.toLowerCase();
        return hay.includes(query);
    }

    function matchesCategory(item: var, isBuiltin: bool): bool {
        if (root.activeCategory === "all")
            return true;
        if (root.activeCategory === "builtin")
            return isBuiltin;
        if (root.activeCategory === "catalog")
            return false;
        return !isBuiltin && (item.category || "productivity") === root.activeCategory;
    }

    function statusFor(widgetKey: string, enabled: bool): string {
        if (!enabled)
            return "disabled";
        if (Array.isArray(Plugins.desktopNoRoom) && Plugins.desktopNoRoom.includes(widgetKey))
            return "no-room";
        return "on-screen";
    }

    function openExtensions(): void {
        WindowFactory.create(null, {
            pane: "extensions"
        });
    }

    readonly property string normalizedQuery: root.searchQuery.trim().toLowerCase()
    readonly property var filteredBuiltins: root.builtinItems.filter(it => root.matchesCategory(it, true) && root.matchesQuery(it, root.normalizedQuery))
    readonly property var filteredPlugins: root.allDescriptors.filter(it => root.matchesCategory(it, false) && root.matchesQuery(it, root.normalizedQuery))
    readonly property var filteredCatalog: root.activeCategory === "catalog" || root.activeCategory === "all"
        ? root.catalogDescriptors.filter(it => root.matchesQuery(it, root.normalizedQuery))
        : []

    width: Math.min(380, Math.max(270, root.hostWidth - Appearance.padding.larger * 2))
    height: Math.min(root.hostHeight - Appearance.padding.normal * 2, 600)
    radius: Appearance.rounding.normal
    color: Signal.palette.lifted
    border.width: 1
    border.color: Signal.palette.ruleStrong
    z: 2100

    Component.onCompleted: Qt.callLater(() => searchField.forceActiveFocus())

    Keys.onEscapePressed: event => {
        root.closeRequested();
        event.accepted = true;
    }

    function toggleBuiltin(id: string): void {
        root.beforeMutate();
        if (id === "builtin:clock")
            Config.background.desktopClock.enabled = !Config.background.desktopClock.enabled;
        else if (id === "builtin:visualiser")
            Config.background.visualiser.enabled = !Config.background.visualiser.enabled;
        Config.save();
    }

    function togglePluginWidget(desc: var): void {
        root.beforeMutate();
        const nextEnabled = !desc.enabled;
        Config.plugins.setDesktopWidgetEnabled(desc.widgetKey, nextEnabled);
        if (nextEnabled)
            root.widgetAdded(desc.widgetKey);
    }

    function addExtraCopy(desc: var): void {
        root.beforeMutate();
        const count = Config.plugins.instancesOf(desc.widgetKey).length + 2;
        const id = Config.plugins.addInstance(desc.widgetKey, `${desc.title} #${count}`, desc.widgetKey);
        if (id !== "") {
            const key = Config.plugins.instanceKey(desc.widgetKey, id);
            if (root.screenName !== "") {
                Config.plugins.setDesktopWidgetStyle(key, {
                    screen: root.screenName
                });
            }
            root.widgetAdded(key);
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Appearance.padding.larger
        spacing: Appearance.spacing.normal

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Rectangle {
                width: 2
                height: 16
                color: Signal.palette.signal
            }

            StyledText {
                Layout.fillWidth: true
                mono: true
                font.pointSize: Appearance.font.size.small
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.ink
                text: qsTr("Add widget")
            }

            DrawerButton {
                label: qsTr("Close")
                accessibleName: qsTr("Close Add Widget drawer")
                onActivated: root.closeRequested()
            }
        }

        SearchBar {
            id: searchField

            Layout.fillWidth: true
            placeholderText: qsTr("Search widgets & packs…")
            text: root.searchQuery
            onTextChanged: root.searchQuery = text
            Keys.onEscapePressed: event => {
                if (root.searchQuery !== "") {
                    root.searchQuery = "";
                    searchField.text = "";
                } else {
                    root.closeRequested();
                }
                event.accepted = true;
            }
        }

        // Category filter pills.
        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.smaller

            Repeater {
                model: root.categoryPills

                delegate: DrawerButton {
                    required property var modelData

                    label: modelData.label
                    primary: root.activeCategory === modelData.id
                    onActivated: root.activeCategory = modelData.id
                }
            }
        }

        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: listColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: listColumn

                width: parent.width
                spacing: Appearance.spacing.normal

                // Built-in desktop elements.
                StyledText {
                    visible: root.filteredBuiltins.length > 0
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Appearance.font.size.small * 0.06
                    color: Signal.palette.inkMuted
                    text: qsTr("Built-in")
                }

                Repeater {
                    model: root.filteredBuiltins

                    delegate: Rectangle {
                        required property var modelData

                        Layout.fillWidth: true
                        implicitHeight: builtinRow.implicitHeight + Appearance.padding.normal * 2
                        radius: Appearance.rounding.small
                        color: Signal.palette.panel
                        border.width: 1
                        border.color: modelData.enabled ? Signal.palette.signal : Signal.palette.rule

                        RowLayout {
                            id: builtinRow

                            anchors.fill: parent
                            anchors.margins: Appearance.padding.normal
                            spacing: Appearance.spacing.normal

                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                width: 32
                                height: 32
                                radius: Appearance.rounding.small
                                color: Signal.palette.raised

                                Glyph {
                                    anchors.centerIn: parent
                                    name: modelData.glyph
                                    size: Appearance.font.size.normal
                                    color: modelData.enabled ? Signal.palette.signal : Signal.palette.inkMuted
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.smaller

                                    StyledText {
                                        Layout.fillWidth: true
                                        font.weight: Font.Medium
                                        color: Signal.palette.ink
                                        text: modelData.title
                                        elide: Text.ElideRight
                                    }

                                    StatusBadge {
                                        status: modelData.enabled ? "on-screen" : "disabled"
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkMuted
                                    wrapMode: Text.WordWrap
                                    text: modelData.description
                                }

                                StyledText {
                                    mono: true
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkFaint
                                    text: `${modelData.pluginName} · ${modelData.sizeText}`
                                }
                            }

                            DrawerButton {
                                Layout.alignment: Qt.AlignVCenter
                                primary: !modelData.enabled
                                label: modelData.enabled ? qsTr("Hide") : qsTr("Show")
                                accessibleName: modelData.enabled ? qsTr("Hide %1").arg(modelData.title) : qsTr("Show %1").arg(modelData.title)
                                onActivated: root.toggleBuiltin(modelData.id)
                            }
                        }
                    }
                }

                // Plugin widgets & multi-widget packs.
                StyledText {
                    visible: root.activeCategory !== "builtin" && root.activeCategory !== "catalog" && (root.filteredPlugins.length > 0 || root.normalizedQuery === "")
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Appearance.font.size.small * 0.06
                    color: Signal.palette.inkMuted
                    text: qsTr("Extensions (%1)").arg(root.filteredPlugins.length)
                }

                Repeater {
                    model: root.filteredPlugins

                    delegate: Rectangle {
                        id: card

                        required property var modelData
                        readonly property string badgeStatus: root.statusFor(card.modelData.widgetKey, card.modelData.enabled === true)

                        Layout.fillWidth: true
                        implicitHeight: cardCol.implicitHeight + Appearance.padding.normal * 2
                        radius: Appearance.rounding.small
                        color: Signal.palette.panel
                        border.width: 1
                        border.color: card.badgeStatus === "no-room" ? Signal.palette.alert : card.modelData.enabled ? Signal.palette.signal : Signal.palette.rule

                        ColumnLayout {
                            id: cardCol

                            anchors.fill: parent
                            anchors.margins: Appearance.padding.normal
                            spacing: Appearance.spacing.smaller

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.normal

                                Rectangle {
                                    Layout.alignment: Qt.AlignTop
                                    width: 32
                                    height: 32
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.raised

                                    Glyph {
                                        anchors.centerIn: parent
                                        name: card.modelData.glyph || "layout-dashboard"
                                        size: Appearance.font.size.normal
                                        color: card.modelData.enabled ? Signal.palette.signal : Signal.palette.inkMuted
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Appearance.spacing.smaller

                                        StyledText {
                                            Layout.fillWidth: true
                                            font.weight: Font.Medium
                                            color: Signal.palette.ink
                                            text: card.modelData.title
                                            elide: Text.ElideRight
                                        }

                                        StatusBadge {
                                            status: card.badgeStatus
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.inkMuted
                                        text: card.modelData.pluginName
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        visible: Boolean(card.modelData.description)
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.inkMuted
                                        wrapMode: Text.WordWrap
                                        text: card.modelData.description || ""
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.smaller

                                StyledText {
                                    mono: true
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkFaint
                                    text: `${card.modelData.width} × ${card.modelData.height}`
                                }

                                Rectangle {
                                    visible: card.modelData.instances === true
                                    width: multiLabel.implicitWidth + Appearance.padding.normal
                                    height: 18
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.raised

                                    StyledText {
                                        id: multiLabel

                                        anchors.centerIn: parent
                                        mono: true
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.cue
                                        text: qsTr("Multi")
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                DrawerButton {
                                    visible: card.modelData.instances === true && card.modelData.enabled === true
                                    label: qsTr("+ Copy")
                                    accessibleName: qsTr("Add copy of %1").arg(card.modelData.title)
                                    onActivated: root.addExtraCopy(card.modelData)
                                }

                                DrawerButton {
                                    primary: !card.modelData.enabled
                                    label: card.modelData.enabled ? qsTr("Hide") : qsTr("Add")
                                    accessibleName: card.modelData.enabled ? qsTr("Hide %1").arg(card.modelData.title) : qsTr("Add %1").arg(card.modelData.title)
                                    onActivated: root.togglePluginWidget(card.modelData)
                                }
                            }
                        }
                    }
                }

                // Catalog / installed-but-disabled desktop extensions.
                StyledText {
                    visible: root.activeCategory === "catalog" || root.filteredCatalog.length > 0
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Appearance.font.size.small * 0.06
                    color: Signal.palette.inkMuted
                    text: qsTr("Catalog (%1)").arg(root.filteredCatalog.length)
                }

                Repeater {
                    model: root.filteredCatalog

                    delegate: Rectangle {
                        required property var modelData

                        Layout.fillWidth: true
                        implicitHeight: catRow.implicitHeight + Appearance.padding.normal * 2
                        radius: Appearance.rounding.small
                        color: Signal.palette.panel
                        border.width: 1
                        border.color: Signal.palette.rule

                        RowLayout {
                            id: catRow

                            anchors.fill: parent
                            anchors.margins: Appearance.padding.normal
                            spacing: Appearance.spacing.normal

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.smaller

                                    StyledText {
                                        Layout.fillWidth: true
                                        font.weight: Font.Medium
                                        color: Signal.palette.ink
                                        text: modelData.title
                                        elide: Text.ElideRight
                                    }

                                    StatusBadge {
                                        status: "disabled"
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    visible: Boolean(modelData.description)
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkMuted
                                    wrapMode: Text.WordWrap
                                    text: modelData.description || ""
                                }
                            }

                            DrawerButton {
                                label: qsTr("Enable")
                                onActivated: root.openExtensions()
                            }
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: (root.activeCategory === "catalog" && root.filteredCatalog.length === 0)
                        || (root.activeCategory !== "builtin" && root.activeCategory !== "catalog" && root.filteredPlugins.length === 0 && root.normalizedQuery === "")
                    spacing: Appearance.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                        wrapMode: Text.WordWrap
                        text: root.activeCategory === "catalog"
                            ? qsTr("Install or enable desktop widget packs from the official Extensions catalog.")
                            : qsTr("No extension widgets are enabled yet. Install or enable widget packs in Control Center › Extensions.")
                    }

                    DrawerButton {
                        primary: true
                        label: qsTr("Open in Extensions")
                        onActivated: root.openExtensions()
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.filteredBuiltins.length === 0 && root.filteredPlugins.length === 0 && root.filteredCatalog.length === 0 && root.normalizedQuery !== ""
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                    text: qsTr("No widgets match “%1”.").arg(root.searchQuery)
                }
            }
        }
    }

    component StatusBadge: Rectangle {
        id: badge

        property string status: "disabled"

        readonly property string label: badge.status === "on-screen" ? qsTr("On screen") : badge.status === "no-room" ? qsTr("No room") : qsTr("Disabled")
        readonly property color fg: badge.status === "on-screen" ? Signal.palette.signal : badge.status === "no-room" ? Signal.palette.alert : Signal.palette.inkMuted

        width: badgeText.implicitWidth + Appearance.padding.normal
        height: 18
        radius: Appearance.rounding.small
        color: Qt.alpha(badge.fg, 0.14)
        border.width: 1
        border.color: Qt.alpha(badge.fg, 0.45)

        StyledText {
            id: badgeText

            anchors.centerIn: parent
            mono: true
            font.pointSize: Appearance.font.size.small
            color: badge.fg
            text: badge.label
        }
    }

    component DrawerButton: Rectangle {
        id: btn

        property string label: ""
        property string accessibleName: btn.label
        property bool primary: false

        signal activated

        width: Math.max(24, btnLabel.implicitWidth + Appearance.padding.normal * 2)
        height: 24
        radius: Appearance.rounding.small
        color: btn.primary ? Signal.palette.signal : btnMouse.containsMouse ? Signal.palette.raised : Signal.palette.panel
        border.width: btn.primary ? 0 : 1
        border.color: Signal.palette.ruleStrong
        activeFocusOnTab: true

        Keys.onReturnPressed: event => {
            btn.activated();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            btn.activated();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            btn.activated();
            event.accepted = true;
        }

        Accessible.role: Accessible.Button
        Accessible.name: btn.accessibleName
        Accessible.onPressAction: btn.activated()

        StyledText {
            id: btnLabel

            anchors.centerIn: parent
            font.pointSize: Appearance.font.size.small
            font.weight: btn.primary ? Font.Medium : Font.Normal
            color: btn.primary ? Signal.palette.onSignal : Signal.palette.ink
            text: btn.label
        }

        FocusRing {
            radius: btn.radius + 2
        }

        MouseArea {
            id: btnMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.activated()
        }
    }
}
