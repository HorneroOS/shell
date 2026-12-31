pragma ComponentBehavior: Bound

import "cards"
import "utilitiescustomize.js" as UtilitiesCustomize
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property var props
    required property var visibilities
    required property Item popouts
    property var wrapper: null

    readonly property bool isPinned: root.props?.pinned === true
    readonly property bool isCollapsed: root.props?.collapsed === true
    readonly property var visibleTabIds: UtilitiesCustomize.visibleTabs(Config.utilities.tabOrder, Config.utilities.hiddenTabs)
    readonly property string rawActiveTab: root.props?.activeTab || "controls"
    readonly property string activeTab: visibleTabIds.includes(rawActiveTab) ? rawActiveTab : (visibleTabIds[0] ?? "controls")
    readonly property real maxBodyHeight: Math.max(240, (Screen ? Screen.height : 900) - 220)
    property bool customizing: false
    property bool _tabMotionReady: false

    readonly property var hiddenCardIds: UtilitiesCustomize.hiddenCardIds(Config.utilities.cardOrder, Config.utilities.hiddenCards)
    readonly property bool hasCustomization: UtilitiesCustomize.hasCustomization(
        Config.utilities.cardOrder,
        Config.utilities.cardDensity,
        Config.utilities.hiddenCards,
        Config.utilities.toggleSpans,
        Config.utilities.toggleOrder,
        Config.utilities.hiddenToggles,
        Config.utilities.tabOrder,
        Config.utilities.hiddenTabs
    )

    function tabLabel(tabId: string): string {
        switch (tabId) {
        case "controls":
            return qsTr("Controls");
        case "tools":
            return qsTr("Tools");
        case "window":
            return qsTr("Window");
        default:
            return tabId;
        }
    }

    function cardLabel(cardId: string): string {
        switch (cardId) {
        case "idleInhibit":
            return qsTr("Keep awake");
        case "nightLight":
            return qsTr("Night light");
        case "record":
            return qsTr("Screen recorder");
        case "toggles":
            return qsTr("Quick toggles");
        case "quickCalc":
            return qsTr("Quick calc & units");
        case "timerNotes":
            return qsTr("Timer & notes");
        case "quickWindow":
            return qsTr("Focused window");
        default:
            return cardId;
        }
    }

    function cardIcon(cardId: string): string {
        return UtilitiesCustomize.CARD_CATALOG[cardId]?.icon ?? "apps";
    }

    function densityLabel(density: string): string {
        switch (density) {
        case "compact":
            return qsTr("Compact");
        case "collapsed":
            return qsTr("Collapsed");
        default:
            return qsTr("Normal");
        }
    }

    function moveCard(tabId: string, cardId: string, delta: int): void {
        Config.utilities.cardOrder = UtilitiesCustomize.moveCardInTab(
            Config.utilities.cardOrder,
            Config.utilities.hiddenCards,
            tabId,
            cardId,
            delta
        );
        Config.save();
    }

    function cycleDensity(cardId: string): void {
        const cur = UtilitiesCustomize.densityFor(cardId, Config.utilities.cardDensity);
        const next = UtilitiesCustomize.nextDensity(cur);
        Config.utilities.cardDensity = UtilitiesCustomize.setCardDensity(Config.utilities.cardDensity, cardId, next);
        Config.save();
    }

    function setDensity(cardId: string, density: string): void {
        Config.utilities.cardDensity = UtilitiesCustomize.setCardDensity(Config.utilities.cardDensity, cardId, density);
        Config.save();
    }

    function setCardHidden(cardId: string, hidden: bool): void {
        Config.utilities.hiddenCards = UtilitiesCustomize.setCardHidden(Config.utilities.hiddenCards, cardId, hidden);
        Config.save();
    }

    function resetLayout(): void {
        Config.utilities.cardOrder = [];
        Config.utilities.cardDensity = ({});
        Config.utilities.hiddenCards = [];
        Config.utilities.toggleSpans = ({});
        Config.utilities.toggleOrder = UtilitiesCustomize.DEFAULT_TOGGLE_ORDER.slice();
        Config.utilities.hiddenToggles = [];
        Config.utilities.tabOrder = UtilitiesCustomize.DEFAULT_TAB_ORDER.slice();
        Config.utilities.hiddenTabs = [];
        Config.save();
    }

    Component.onCompleted: Qt.callLater(() => {
        if (root)
            root._tabMotionReady = true;
    })

    function _selectTab(tab: string): void {
        if (root.wrapper && typeof root.wrapper.setActiveTab === "function")
            root.wrapper.setActiveTab(tab);
        else if (root.props)
            root.props.activeTab = tab;
        if (root.isCollapsed)
            root._toggleCollapsed(false);
    }

    function _toggleCollapsed(next: bool): void {
        if (root.wrapper && typeof root.wrapper.setCollapsed === "function")
            root.wrapper.setCollapsed(next);
        else if (root.props)
            root.props.collapsed = next;
    }

    function _togglePinned(next: bool): void {
        if (root.wrapper && typeof root.wrapper.setPinned === "function")
            root.wrapper.setPinned(next);
        else if (root.props)
            root.props.pinned = next;
    }

    implicitWidth: Math.max(deckHeader.implicitWidth, controlsTab.implicitWidth, toolsTab.implicitWidth, windowTab.implicitWidth)
    implicitHeight: deckHeader.implicitHeight + (tabBody.implicitHeight > 0 ? Math.min(Appearance.spacing.normal, tabBody.implicitHeight) + tabBody.implicitHeight : 0)

    // Focusable root for S4 keyboard navigation. Escape delivery
    // comes from the HyprlandFocusGrab, not Qt item focus (INTERACTION.md).
    focus: true

    // Signal Bezel Deck Header: channel tabs + collapse + pin.
    // Anchored stably to the top of Content so switching tabs never
    // reflows or jumps the header out from under the pointer.
    StyledRect {
        id: deckHeader

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        implicitWidth: headerRow.implicitWidth + Appearance.padding.smaller * 2
        implicitHeight: headerRow.implicitHeight + Appearance.padding.smaller * 2

        radius: Appearance.rounding.small
        color: Signal.palette.sunken
        border.width: 1
        border.color: Signal.palette.rule

        RowLayout {
            id: headerRow

            anchors.fill: parent
            anchors.margins: Appearance.padding.smaller
            spacing: Appearance.spacing.smaller

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small / 2

                Accessible.role: Accessible.PageTabList
                Accessible.name: qsTr("Quick actions sections")

                Repeater {
                    model: root.visibleTabIds

                    delegate: StyledRect {
                        id: tabBtn

                        required property string modelData
                        readonly property bool selected: root.activeTab === modelData
                        readonly property string label: root.tabLabel(modelData)

                        Layout.fillWidth: true
                        implicitWidth: tabLabelText.implicitWidth + Appearance.padding.normal * 2
                        implicitHeight: Math.max(28, tabLabelText.implicitHeight + Appearance.padding.smaller * 2)

                        radius: Appearance.rounding.small
                        color: selected ? Signal.palette.signalWell : "transparent"

                        Accessible.role: Accessible.PageTab
                        Accessible.name: tabBtn.label
                        Accessible.selected: tabBtn.selected

                        Interactive {
                            radius: Appearance.rounding.small
                            color: tabBtn.selected ? Signal.palette.onSignalWell : Signal.palette.ink

                            function onClicked(): void {
                                root._selectTab(tabBtn.modelData);
                            }
                        }

                        StyledText {
                            id: tabLabelText

                            anchors.centerIn: parent
                            mono: true
                            text: tabBtn.label
                            color: tabBtn.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: Appearance.font.size.small * 0.08
                        }

                        OnAirBar {
                            edge: "bottom"
                            active: tabBtn.selected
                        }
                    }
                }
            }

            IconButton {
                id: customizeBtn

                icon: "adjustments"
                accessibleName: root.customizing ? qsTr("Done customizing utilities") : qsTr("Customize utilities cards and toggles")
                toggle: true
                checked: root.customizing
                type: IconButton.Tonal
                inactiveColour: Signal.palette.panel
                implicitWidth: Math.max(28, implicitHeight)
                implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                font.pointSize: Appearance.font.size.normal
                onClicked: {
                    root.customizing = !root.customizing;
                    if (root.customizing && root.isCollapsed)
                        root._toggleCollapsed(false);
                }
            }

            IconButton {
                id: collapseBtn

                icon: root.isCollapsed ? "chevron-up" : "chevron-down"
                accessibleName: root.isCollapsed ? qsTr("Expand quick actions deck") : qsTr("Collapse quick actions deck")
                type: IconButton.Text
                implicitWidth: Math.max(28, implicitHeight)
                implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                font.pointSize: Appearance.font.size.normal
                onClicked: root._toggleCollapsed(!root.isCollapsed)
            }

            IconButton {
                id: pinBtn

                icon: root.isPinned ? "pinned" : "pin"
                accessibleName: root.isPinned ? qsTr("Unpin quick actions deck") : qsTr("Pin quick actions deck")
                toggle: true
                checked: root.isPinned
                inactiveColour: Signal.palette.panel
                implicitWidth: Math.max(28, implicitHeight)
                implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                font.pointSize: Appearance.font.size.normal
                onClicked: root._togglePinned(!root.isPinned)
            }
        }
    }

    Item {
        id: tabBody

        readonly property Item activePage: root.activeTab === "tools" ? toolsTab : root.activeTab === "window" ? windowTab : controlsTab
        readonly property real naturalHeight: root.isCollapsed ? 0 : (activePage ? activePage.implicitHeight : 0)
        readonly property real targetHeight: Math.min(naturalHeight, root.maxBodyHeight)

        anchors.top: deckHeader.bottom
        anchors.topMargin: tabBody.implicitHeight > 0 ? Math.min(Appearance.spacing.normal, tabBody.implicitHeight) : 0
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        implicitHeight: targetHeight

        Behavior on implicitHeight {
            enabled: root._tabMotionReady && Choreography.animated && (!root.wrapper || root.wrapper.state === "visible")
            MotionAnim {
                kind: "settle"
            }
        }

        StyledFlickable {
            id: bodyFlick

            anchors.fill: parent
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: tabBody.naturalHeight
            interactive: contentHeight > height + 1
            clip: true

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: bodyFlick
            }

            ColumnLayout {
                id: controlsTab

                readonly property bool active: !root.isCollapsed && root.activeTab === "controls"
                readonly property var cards: UtilitiesCustomize.cardsForTab("controls", Config.utilities.cardOrder, Config.utilities.hiddenCards)

                width: bodyFlick.width
                spacing: Appearance.spacing.normal
                opacity: active ? 1 : 0
                visible: opacity > 0
                enabled: active

                Behavior on opacity {
                    FadeAnim {
                        leaving: !controlsTab.active
                    }
                }

                CustomizeStrip {}

                Repeater {
                    model: controlsTab.cards

                    CardSlot {
                        tabId: "controls"
                        cardCount: controlsTab.cards.length
                    }
                }
            }

            ColumnLayout {
                id: toolsTab

                readonly property bool active: !root.isCollapsed && root.activeTab === "tools"
                readonly property var cards: UtilitiesCustomize.cardsForTab("tools", Config.utilities.cardOrder, Config.utilities.hiddenCards)

                width: bodyFlick.width
                spacing: Appearance.spacing.normal
                opacity: active ? 1 : 0
                visible: opacity > 0
                enabled: active

                Behavior on opacity {
                    FadeAnim {
                        leaving: !toolsTab.active
                    }
                }

                CustomizeStrip {}

                Repeater {
                    model: toolsTab.cards

                    CardSlot {
                        tabId: "tools"
                        cardCount: toolsTab.cards.length
                    }
                }
            }

            ColumnLayout {
                id: windowTab

                readonly property bool active: !root.isCollapsed && root.activeTab === "window"
                readonly property var cards: UtilitiesCustomize.cardsForTab("window", Config.utilities.cardOrder, Config.utilities.hiddenCards)

                width: bodyFlick.width
                spacing: Appearance.spacing.normal
                opacity: active ? 1 : 0
                visible: opacity > 0
                enabled: active

                Behavior on opacity {
                    FadeAnim {
                        leaving: !windowTab.active
                    }
                }

                CustomizeStrip {}

                Repeater {
                    model: windowTab.cards

                    CardSlot {
                        tabId: "window"
                        cardCount: windowTab.cards.length
                    }
                }
            }
        }
    }

    RecordingDeleteModal {
        props: root.props
    }

    component CustomizeStrip: StyledRect {
        id: strip

        Layout.fillWidth: true
        visible: root.customizing
        implicitHeight: stripFlow.implicitHeight + Appearance.padding.normal * 2
        radius: Appearance.rounding.small
        color: Signal.palette.sunken
        border.width: 1
        border.color: Signal.palette.rule

        Flow {
            id: stripFlow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.small

            StyledText {
                text: root.hiddenCardIds.length > 0 ? qsTr("Hidden cards") : qsTr("Customize cards & toggles")
                mono: true
                color: Signal.palette.signal
                font.pointSize: Appearance.font.size.small
            }

            Repeater {
                model: root.hiddenCardIds

                TextButton {
                    required property string modelData

                    text: "+ " + root.cardLabel(modelData)
                    type: TextButton.Tonal
                    horizontalPadding: Appearance.padding.small
                    verticalPadding: 2
                    font.pointSize: Appearance.font.size.smaller
                    Accessible.name: qsTr("Restore %1 card").arg(root.cardLabel(modelData))
                    onClicked: root.setCardHidden(modelData, false)
                }
            }

            TextButton {
                visible: root.hasCustomization
                text: qsTr("Reset layout")
                type: TextButton.Text
                horizontalPadding: Appearance.padding.small
                verticalPadding: 2
                font.pointSize: Appearance.font.size.smaller
                Accessible.name: qsTr("Reset utilities cards and toggle spans to defaults")
                onClicked: root.resetLayout()
            }
        }
    }

    component CardSlot: ColumnLayout {
        id: slot

        required property string modelData
        required property int index
        required property string tabId
        required property int cardCount

        readonly property string cardId: modelData
        readonly property string density: UtilitiesCustomize.densityFor(cardId, Config.utilities.cardDensity)
        readonly property bool isCompact: density === "compact"
        readonly property bool isCollapsed: density === "collapsed"

        Layout.fillWidth: true
        spacing: Appearance.spacing.smaller
        z: cardId === "record" ? 1 : 0

        // Inline card editor toolbar in Customize mode
        StyledRect {
            Layout.fillWidth: true
            visible: root.customizing
            implicitHeight: editRow.implicitHeight + Appearance.padding.smaller * 2
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            RowLayout {
                id: editRow

                anchors.fill: parent
                anchors.margins: Appearance.padding.smaller
                spacing: Appearance.spacing.smaller / 2

                Glyph {
                    name: root.cardIcon(slot.cardId)
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.cardLabel(slot.cardId)
                    mono: true
                    elide: Text.ElideRight
                    font.pointSize: Appearance.font.size.smaller
                    color: Signal.palette.ink
                }

                IconButton {
                    icon: "arrow-up"
                    type: IconButton.Text
                    accessibleName: qsTr("Move %1 up").arg(root.cardLabel(slot.cardId))
                    disabled: slot.index <= 0
                    implicitWidth: 24
                    implicitHeight: 24
                    font.pointSize: Appearance.font.size.small
                    onClicked: root.moveCard(slot.tabId, slot.cardId, -1)
                }

                IconButton {
                    icon: "arrow-down"
                    type: IconButton.Text
                    accessibleName: qsTr("Move %1 down").arg(root.cardLabel(slot.cardId))
                    disabled: slot.index >= slot.cardCount - 1
                    implicitWidth: 24
                    implicitHeight: 24
                    font.pointSize: Appearance.font.size.small
                    onClicked: root.moveCard(slot.tabId, slot.cardId, 1)
                }

                TextButton {
                    text: root.densityLabel(slot.density)
                    type: TextButton.Tonal
                    horizontalPadding: Appearance.padding.small
                    verticalPadding: 2
                    font.pointSize: Appearance.font.size.smaller
                    Accessible.name: qsTr("%1 density: %2, click to cycle").arg(root.cardLabel(slot.cardId)).arg(root.densityLabel(slot.density))
                    onClicked: root.cycleDensity(slot.cardId)
                }

                IconButton {
                    icon: "eye-off"
                    type: IconButton.Text
                    accessibleName: qsTr("Hide %1 card").arg(root.cardLabel(slot.cardId))
                    implicitWidth: 24
                    implicitHeight: 24
                    font.pointSize: Appearance.font.size.small
                    onClicked: root.setCardHidden(slot.cardId, true)
                }
            }
        }

        // Collapsed header bar when density === "collapsed"
        StyledRect {
            Layout.fillWidth: true
            visible: slot.isCollapsed
            implicitHeight: collapsedRow.implicitHeight + Appearance.padding.normal * 2
            radius: Appearance.rounding.small
            color: Signal.palette.panel
            border.width: 1
            border.color: Signal.palette.rule

            RowLayout {
                id: collapsedRow

                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                spacing: Appearance.spacing.small

                Glyph {
                    name: root.cardIcon(slot.cardId)
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.cardLabel(slot.cardId)
                    font.pointSize: Appearance.font.size.normal
                    elide: Text.ElideRight
                }

                StyledText {
                    text: qsTr("Collapsed")
                    mono: true
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.smaller
                }

                IconButton {
                    icon: "chevron-down"
                    type: IconButton.Text
                    accessibleName: qsTr("Expand %1 card").arg(root.cardLabel(slot.cardId))
                    implicitWidth: 24
                    implicitHeight: 24
                    onClicked: root.setDensity(slot.cardId, "normal")
                }
            }
        }

        Loader {
            id: cardLoader

            Layout.fillWidth: true
            active: true
            visible: !slot.isCollapsed
            sourceComponent: {
                switch (slot.cardId) {
                case "idleInhibit":
                    return idleInhibitComp;
                case "nightLight":
                    return nightLightComp;
                case "record":
                    return recordComp;
                case "toggles":
                    return togglesComp;
                case "quickCalc":
                    return quickCalcComp;
                case "timerNotes":
                    return timerNotesComp;
                case "quickWindow":
                    return quickWindowComp;
                default:
                    return null;
                }
            }

            Binding {
                target: cardLoader.item
                property: "compact"
                value: slot.isCompact
                when: cardLoader.item !== null
            }

            Binding {
                target: cardLoader.item
                property: "customizing"
                value: root.customizing
                when: cardLoader.item !== null && slot.cardId === "toggles"
            }
        }
    }

    Component {
        id: idleInhibitComp
        IdleInhibit {
            props: root.props
        }
    }

    Component {
        id: nightLightComp
        NightLightQuickCard {}
    }

    Component {
        id: recordComp
        Record {
            props: root.props
            visibilities: root.visibilities
        }
    }

    Component {
        id: togglesComp
        Toggles {
            visibilities: root.visibilities
            popouts: root.popouts
        }
    }

    Component {
        id: quickCalcComp
        QuickCalcCard {}
    }

    Component {
        id: timerNotesComp
        TimerNotesCard {
            props: root.props
        }
    }

    Component {
        id: quickWindowComp
        QuickWindowCard {}
    }
}
