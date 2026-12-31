pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Dedicated Signal Bezel surface for Hornero Clipboard.
// Keyboard-first workflow: Up/Down navigate, Enter copies & closes, P pins,
// O opens safe http(s) URLs, Delete removes selected, Shift+Delete clears
// unpinned, 1..6 filter categories, / or Ctrl+F focuses search, Escape
// clears search first and then closes.
FocusScope {
    id: sheet

    signal closeRequested
    signal exited

    property bool closing: false
    property bool _shown: false
    readonly property bool _visibleState: sheet._shown && !sheet.closing
    property string query: ""
    property string activeFilter: "all"
    property int selectedIndex: 0
    property real nowMs: Date.now()

    readonly property var filterTabs: [
        { id: "all", key: "1", label: qsTr("All") },
        { id: "pinned", key: "2", label: qsTr("Pinned") },
        { id: "text", key: "3", label: qsTr("Text") },
        { id: "image", key: "4", label: qsTr("Images") },
        { id: "url", key: "5", label: qsTr("Links") },
        { id: "color", key: "6", label: qsTr("Colors") }
    ]

    readonly property var filteredEntries: {
        // Explicit dependency on Clipboard.entries, query, activeFilter
        const _deps = Clipboard.entries;
        return Clipboard.queryFiltered(sheet.query, sheet.activeFilter);
    }
    readonly property var currentEntry: sheet.filteredEntries.length > 0
        ? sheet.filteredEntries[Math.max(0, Math.min(sheet.selectedIndex, sheet.filteredEntries.length - 1))]
        : null
    readonly property bool splitHorizontal: sheet.width >= 720
    readonly property int unpinnedCount: Math.max(0, Clipboard.entries.length - Clipboard.pinnedCount)

    focus: true

    onFilteredEntriesChanged: {
        if (sheet.filteredEntries.length === 0)
            sheet.selectedIndex = 0;
        else if (sheet.selectedIndex >= sheet.filteredEntries.length)
            sheet.selectedIndex = sheet.filteredEntries.length - 1;
    }

    onQueryChanged: sheet.selectedIndex = 0
    onActiveFilterChanged: sheet.selectedIndex = 0
    onSelectedIndexChanged: {
        if (listView.count > 0)
            listView.positionViewAtIndex(sheet.selectedIndex, ListView.Contain);
    }

    function moveSelection(delta: int): void {
        const len = sheet.filteredEntries.length;
        if (len === 0)
            return;
        sheet.selectedIndex = (sheet.selectedIndex + delta + len) % len;
    }

    function copySelectedAndClose(): void {
        const entry = sheet.currentEntry;
        if (!entry)
            return;
        Clipboard.copyEntry(entry);
        sheet.closeRequested();
    }

    function togglePinSelected(): void {
        const entry = sheet.currentEntry;
        if (!entry)
            return;
        Clipboard.togglePin(entry.id);
    }

    function deleteSelected(): void {
        const entry = sheet.currentEntry;
        if (!entry)
            return;
        Clipboard.removeEntry(entry.id);
    }

    function openSelectedLink(): void {
        const entry = sheet.currentEntry;
        if (!entry || entry.kind !== "url")
            return;
        if (!Clipboard.isSafeHttpUrl(entry.text))
            return;
        Qt.openUrlExternally(entry.text.trim());
    }

    function selectFilterByNumber(num: int): void {
        if (num >= 1 && num <= sheet.filterTabs.length)
            sheet.activeFilter = sheet.filterTabs[num - 1].id;
    }

    function focusSearch(): void {
        searchField.forceActiveFocus();
        searchField.selectAll();
    }

    function _focusSearchOnOpen(): void {
        Qt.callLater(() => {
            if (!sheet.closing && sheet.visible)
                searchField.forceActiveFocus();
        });
    }

    function handleEscape(): void {
        if (searchField.text !== "") {
            searchField.text = "";
            searchField.forceActiveFocus();
            return;
        }
        sheet.closeRequested();
    }

    function kindGlyph(kind: string): string {
        if (kind === "image")
            return "photo";
        if (kind === "color")
            return "palette";
        if (kind === "url")
            return "link";
        if (kind === "code")
            return "code";
        return "file-text";
    }

    function kindBadge(entry: var): string {
        if (!entry)
            return "";
        const kind = entry.kind || "text";
        if (kind === "image")
            return qsTr("IMG");
        if (kind === "color")
            return (entry.colorHex || "").toUpperCase();
        if (kind === "url")
            return entry.domain || qsTr("LINK");
        if (kind === "code")
            return qsTr("CODE");
        return qsTr("TEXT");
    }

    Timer {
        interval: 30000
        repeat: true
        running: !sheet.closing && sheet.visible
        onTriggered: sheet.nowMs = Date.now()
    }

    function _checkExited(): void {
        if (sheet.closing && panel.opacity <= 0)
            sheet.exited();
    }

    Component.onCompleted: {
        sheet._shown = true;
        sheet.nowMs = Date.now();
        sheet._focusSearchOnOpen();
        if (sheet.closing && panel.opacity <= 0)
            Qt.callLater(sheet._checkExited);
    }
    onVisibleChanged: {
        if (sheet.visible && !sheet.closing)
            sheet._focusSearchOnOpen();
    }
    onClosingChanged: {
        if (!closing) {
            sheet.nowMs = Date.now();
            sheet._focusSearchOnOpen();
        } else if (panel.opacity <= 0) {
            Qt.callLater(sheet._checkExited);
        }
    }

    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;

        if (event.key === Qt.Key_Escape) {
            sheet.handleEscape();
        } else if (event.key === Qt.Key_Down || (ctrl && event.key === Qt.Key_N) || (!ctrl && !alt && event.key === Qt.Key_J)) {
            sheet.moveSelection(1);
        } else if (event.key === Qt.Key_Up || (!ctrl && !alt && event.key === Qt.Key_K)) {
            sheet.moveSelection(-1);
        } else if (event.key === Qt.Key_PageDown) {
            sheet.moveSelection(8);
        } else if (event.key === Qt.Key_PageUp) {
            sheet.moveSelection(-8);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            sheet.copySelectedAndClose();
        } else if ((ctrl && event.key === Qt.Key_F) || (!ctrl && !alt && event.key === Qt.Key_Slash)) {
            sheet.focusSearch();
        } else if ((ctrl && event.key === Qt.Key_P) || (event.key === Qt.Key_P && !ctrl && !alt)) {
            sheet.togglePinSelected();
        } else if (event.key === Qt.Key_O && !alt) {
            sheet.openSelectedLink();
        } else if (event.key === Qt.Key_Delete && shift) {
            Clipboard.clearUnpinned();
        } else if (event.key === Qt.Key_Delete) {
            sheet.deleteSelected();
        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_6) {
            sheet.selectFilterByNumber(event.key - Qt.Key_0);
        } else {
            return;
        }
        event.accepted = true;
    }

    StyledRect {
        id: panel

        anchors.fill: parent
        color: Signal.surface(Signal.palette.panel, "overlays")
        radius: Appearance.rounding.large
        border.width: 1
        border.color: Signal.palette.ruleStrong

        opacity: sheet._visibleState ? 1 : 0
        scale: Choreography.morph ? (sheet._visibleState ? 1 : 0.97) : 1
        onOpacityChanged: {
            if (sheet.closing && opacity <= 0)
                sheet.exited();
        }

        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("Hornero Clipboard")

        Behavior on opacity {
            NumberAnimation {
                duration: sheet._visibleState ? Choreography.fadeIn : Choreography.fade
                easing.type: Easing.BezierSpline
                easing.bezierCurve: sheet._visibleState ? Choreography.curves.enter : Choreography.curves.exit
            }
        }
        Behavior on scale {
            enabled: Choreography.morph
            MotionAnim {
                kind: "settleFast"
            }
        }

        // Swallow clicks inside the card so the backdrop scrim does not close it.
        MouseArea {
            anchors.fill: parent
            Accessible.role: Accessible.Pane
            Accessible.name: qsTr("Clipboard panel")
            onPressed: mouse => {
                mouse.accepted = false;
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Appearance.padding.large + Appearance.padding.normal
            spacing: Appearance.spacing.normal

            // --- Header bar --------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.normal

                StyledRect {
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: Appearance.rounding.small
                    color: Clipboard.paused ? Signal.palette.signal : Signal.palette.signalWell

                    Glyph {
                        anchors.centerIn: parent
                        name: "clipboard"
                        color: Clipboard.paused ? Signal.palette.onSignal : Signal.palette.onSignalWell
                        size: Appearance.font.size.large
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: false
                    spacing: 2

                    Eyebrow {
                        channel: "09"
                        label: qsTr("Clipboard")
                    }

                    StyledText {
                        mono: true
                        tabular: true
                        text: Clipboard.paused
                            ? qsTr("PAUSED · %1/%2").arg(Clipboard.entries.length).arg(Clipboard.maxEntries)
                            : qsTr("%1/%2 items · %3 pinned").arg(Clipboard.entries.length).arg(Clipboard.maxEntries).arg(Clipboard.pinnedCount)
                        color: Clipboard.paused ? Signal.palette.signal : Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                    }
                }

                // Live search input (auto-focused on open; Ctrl+F)
                StyledRect {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 100
                    implicitHeight: 38
                    radius: Appearance.rounding.small
                    color: Signal.palette.sunken
                    border.width: 1
                    border.color: Signal.palette.rule

                    FocusRing {
                        radius: parent.radius + 2
                        visible: parent.visible && searchField.activeFocus && searchField.enabled
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Appearance.padding.normal
                        anchors.rightMargin: Appearance.padding.small
                        spacing: Appearance.spacing.small

                        Glyph {
                            name: "search"
                            color: searchField.activeFocus ? Signal.palette.signal : Signal.palette.inkMuted
                            size: Appearance.font.size.normal
                        }

                        StyledTextField {
                            id: searchField

                            focus: true
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            placeholderText: qsTr("Type to search history… (Ctrl+F)")
                            font.pointSize: Appearance.font.size.normal
                            Accessible.name: qsTr("Search clipboard history")
                            onTextChanged: sheet.query = text

                            Keys.onPressed: event => {
                                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                                const alt = (event.modifiers & Qt.AltModifier) !== 0;
                                const shift = (event.modifiers & Qt.ShiftModifier) !== 0;

                                if (event.key === Qt.Key_Escape) {
                                    sheet.handleEscape();
                                } else if (event.key === Qt.Key_Down || (ctrl && event.key === Qt.Key_N)) {
                                    sheet.moveSelection(1);
                                } else if (event.key === Qt.Key_Up) {
                                    sheet.moveSelection(-1);
                                } else if (event.key === Qt.Key_PageDown) {
                                    sheet.moveSelection(8);
                                } else if (event.key === Qt.Key_PageUp) {
                                    sheet.moveSelection(-8);
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    sheet.copySelectedAndClose();
                                } else if (ctrl && event.key === Qt.Key_F) {
                                    searchField.selectAll();
                                } else if (ctrl && (event.key === Qt.Key_P || event.key === Qt.Key_K)) {
                                    sheet.togglePinSelected();
                                } else if (ctrl && event.key === Qt.Key_O) {
                                    sheet.openSelectedLink();
                                } else if (event.key === Qt.Key_Delete && shift && (ctrl || searchField.text === "")) {
                                    Clipboard.clearUnpinned();
                                } else if (event.key === Qt.Key_Delete && (ctrl || searchField.text === "")) {
                                    sheet.deleteSelected();
                                } else if ((ctrl || alt) && event.key >= Qt.Key_1 && event.key <= Qt.Key_6) {
                                    sheet.selectFilterByNumber(event.key - Qt.Key_0);
                                } else {
                                    return;
                                }
                                event.accepted = true;
                            }
                        }

                        IconButton {
                            visible: searchField.text.length > 0
                            implicitWidth: Math.max(24, label.implicitWidth + padding * 2)
                            implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                            icon: "x"
                            type: IconButton.Text
                            accessibleName: qsTr("Clear search")
                            onClicked: {
                                searchField.text = "";
                                searchField.forceActiveFocus();
                            }
                        }
                    }
                }

                // Pause Recording toggle button (amber highlight when paused)
                IconTextButton {
                    id: pauseBtn

                    icon: Clipboard.paused ? "player-play" : "player-pause"
                    text: Clipboard.paused ? qsTr("Paused") : qsTr("Pause")
                    toggle: true
                    checked: Clipboard.paused
                    type: IconTextButton.Filled
                    activeColour: Signal.palette.signal
                    activeOnColour: Signal.palette.onSignal
                    inactiveColour: Signal.palette.raised
                    inactiveOnColour: Signal.palette.ink
                    Accessible.name: Clipboard.paused ? qsTr("Resume clipboard recording") : qsTr("Pause clipboard recording")
                    Accessible.checked: Clipboard.paused
                    onClicked: Clipboard.togglePaused()

                    Tooltip {
                        target: pauseBtn
                        text: Clipboard.paused
                            ? qsTr("Recording paused — click to resume")
                            : qsTr("Pause clipboard recording for sensitive work")
                    }
                }

                // Clear unpinned button
                IconButton {
                    id: clearBtn

                    implicitWidth: Math.max(24, label.implicitWidth + padding * 2)
                    implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                    icon: "trash-x"
                    type: IconButton.Tonal
                    disabled: sheet.unpinnedCount === 0
                    accessibleName: qsTr("Clear unpinned entries")
                    onClicked: Clipboard.clearUnpinned()

                    Tooltip {
                        target: clearBtn
                        text: qsTr("Clear unpinned (Ctrl+Shift+Del)")
                    }
                }

                // Close button
                IconButton {
                    id: closeBtn

                    implicitWidth: Math.max(24, label.implicitWidth + padding * 2)
                    implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                    icon: "x"
                    type: IconButton.Text
                    accessibleName: qsTr("Close clipboard")
                    onClicked: sheet.closeRequested()

                    Tooltip {
                        target: closeBtn
                        text: qsTr("Close (Esc)")
                    }
                }
            }

            // --- Category filter strip (1..6) --------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.normal

                Well {
                    id: filterBar

                    Layout.preferredHeight: filterRow.implicitHeight + 2
                    Layout.preferredWidth: filterRow.implicitWidth + 2

                    Accessible.role: Accessible.Grouping
                    Accessible.name: qsTr("Category filters")

                    Row {
                        id: filterRow

                        anchors.centerIn: parent
                        spacing: 0

                        Repeater {
                            model: sheet.filterTabs

                            StyledRect {
                                id: tabCell

                                required property int index
                                required property var modelData

                                readonly property bool selected: sheet.activeFilter === modelData.id

                                implicitWidth: tabContent.implicitWidth + Appearance.padding.normal * 2
                                implicitHeight: tabContent.implicitHeight + Appearance.padding.smaller * 2
                                radius: Appearance.rounding.small
                                color: selected ? Signal.palette.signalWell : "transparent"

                                Accessible.role: Accessible.RadioButton
                                Accessible.name: qsTr("%1 (%2)").arg(modelData.label).arg(modelData.key)
                                Accessible.checked: selected

                                Hairline {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: parent.height - Appearance.padding.smaller * 2
                                    vertical: true
                                    visible: tabCell.index > 0
                                }

                                Interactive {
                                    color: tabCell.selected ? Signal.palette.onSignalWell : Signal.palette.ink

                                    function onClicked(): void {
                                        sheet.activeFilter = tabCell.modelData.id;
                                        searchField.forceActiveFocus();
                                    }
                                }

                                Row {
                                    id: tabContent

                                    anchors.centerIn: parent
                                    spacing: 6

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: tabCell.modelData.key
                                        mono: true
                                        tabular: true
                                        color: tabCell.selected ? Signal.palette.signal : Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.smaller
                                    }

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: tabCell.modelData.label
                                        mono: true
                                        color: tabCell.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.small
                                        font.capitalization: Font.AllUppercase
                                        font.letterSpacing: Appearance.font.size.small * 0.08
                                    }
                                }
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    mono: true
                    tabular: true
                    text: qsTr("%1 shown").arg(sheet.filteredEntries.length)
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }
            }

            Hairline {
                Layout.fillWidth: true
            }

            // --- Responsive Split View ---------------------------------
            GridLayout {
                id: splitGrid

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                columns: sheet.splitHorizontal ? 3 : 1
                rows: sheet.splitHorizontal ? 1 : 3
                columnSpacing: Appearance.spacing.normal
                rowSpacing: Appearance.spacing.normal

                // Entry List
                Item {
                    id: listPane

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    Layout.minimumHeight: 0
                    Layout.preferredWidth: sheet.splitHorizontal ? Math.round(sheet.width * 0.56) : -1
                    Layout.preferredHeight: sheet.splitHorizontal ? -1 : Math.round(sheet.height * 0.45)
                    clip: true

                    ListView {
                        id: listView

                        anchors.fill: parent
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: sheet.filteredEntries

                        StyledScrollBar.vertical: StyledScrollBar {
                            flickable: listView
                        }

                        delegate: StyledRect {
                            id: row

                            required property int index
                            required property var modelData

                            readonly property bool isSelected: index === sheet.selectedIndex
                            readonly property string kind: modelData?.kind ?? "text"
                            readonly property bool isPinned: modelData?.pinned === true
                            readonly property string badgeText: sheet.kindBadge(modelData)

                            width: listView.width
                            implicitHeight: rowLayout.implicitHeight + Appearance.padding.normal * 2
                            radius: Appearance.rounding.small
                            color: isSelected
                                ? Signal.palette.signalWell
                                : rowMouse.containsMouse
                                    ? Signal.palette.raised
                                    : "transparent"

                            Accessible.role: Accessible.ListItem
                            Accessible.name: qsTr("%1, %2%3")
                                .arg(modelData?.preview ?? "")
                                .arg(Clipboard.formatMeta(modelData))
                                .arg(isPinned ? qsTr(", pinned") : "")
                            Accessible.selected: isSelected

                            // On-air bar on selected row
                            Rectangle {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: 2
                                height: parent.height - 8
                                color: Signal.palette.signal
                                visible: row.isSelected
                            }

                            MouseArea {
                                id: rowMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    sheet.selectedIndex = row.index;
                                    searchField.forceActiveFocus();
                                }
                                onDoubleClicked: {
                                    sheet.selectedIndex = row.index;
                                    sheet.copySelectedAndClose();
                                }
                            }

                            Tooltip {
                                target: row
                                text: row.modelData?.preview ?? ""
                                delay: 750
                            }

                            RowLayout {
                                id: rowLayout

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Appearance.padding.normal
                                anchors.rightMargin: Appearance.padding.normal
                                spacing: Appearance.spacing.normal

                                // Leading visual cell (swatch / image thumb / glyph)
                                StyledRect {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    radius: Appearance.rounding.small
                                    color: row.kind === "color"
                                        ? Clipboard.qtColorFor(row.modelData?.colorHex ?? "")
                                        : Signal.palette.sunken
                                    border.width: 1
                                    border.color: row.kind === "color"
                                        ? Signal.palette.ruleStrong
                                        : Signal.palette.rule
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        visible: row.kind === "image" && Clipboard.isSafeImagePath(row.modelData?.imagePath ?? "")
                                        source: row.kind === "image" && Clipboard.isSafeImagePath(row.modelData?.imagePath ?? "")
                                            ? "file://" + row.modelData.imagePath
                                            : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: false
                                        sourceSize.width: 56
                                        sourceSize.height: 56
                                    }

                                    Glyph {
                                        anchors.centerIn: parent
                                        visible: row.kind !== "color" && row.kind !== "image"
                                        name: sheet.kindGlyph(row.kind)
                                        size: Appearance.font.size.normal
                                        color: row.isSelected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: row.modelData?.preview ?? ""
                                        color: row.isSelected ? Signal.palette.onSignalWell : Signal.palette.ink
                                        font.pointSize: Appearance.font.size.normal
                                        font.weight: row.isSelected ? Font.Medium : Font.Normal
                                        elide: Text.ElideRight
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        StyledRect {
                                            visible: row.kind !== "text" && row.badgeText !== ""
                                            implicitWidth: badgeLbl.implicitWidth + 10
                                            implicitHeight: badgeLbl.implicitHeight + 2
                                            radius: Appearance.rounding.small
                                            color: row.kind === "url"
                                                ? Signal.palette.cueWell
                                                : Signal.palette.sunken

                                            StyledText {
                                                id: badgeLbl

                                                anchors.centerIn: parent
                                                mono: true
                                                text: row.badgeText
                                                color: row.kind === "url"
                                                    ? Signal.palette.onCueWell
                                                    : Signal.palette.inkMuted
                                                font.pointSize: Appearance.font.size.smaller
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            mono: true
                                            tabular: true
                                            text: {
                                                if (sheet.nowMs < 0)
                                                    return "";
                                                const rel = Clipboard.formatRelativeTime(row.modelData?.timestamp ?? 0);
                                                const meta = Clipboard.formatMeta(row.modelData);
                                                return rel !== "" ? `${rel} · ${meta}` : meta;
                                            }
                                            color: row.isSelected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.smaller
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                Glyph {
                                    visible: row.isPinned
                                    name: "pinned"
                                    size: Appearance.font.size.normal
                                    color: Signal.palette.signal
                                }

                                StyledText {
                                    visible: row.isSelected
                                    mono: true
                                    text: "⏎"
                                    color: Signal.palette.signal
                                    font.pointSize: Appearance.font.size.small
                                    Accessible.ignored: true
                                }
                            }
                        }
                    }

                    // Empty list state
                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: sheet.filteredEntries.length === 0
                        spacing: Appearance.spacing.small

                        Glyph {
                            Layout.alignment: Qt.AlignHCenter
                            name: Clipboard.paused ? "player-pause" : "clipboard"
                            size: Appearance.font.size.extraLarge
                            color: Clipboard.paused ? Signal.palette.signal : Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Clipboard.entries.length === 0
                                ? qsTr("Clipboard history is empty")
                                : qsTr("No matching entries")
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.normal
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            visible: Clipboard.paused
                            mono: true
                            text: qsTr("Recording is paused")
                            color: Signal.palette.signal
                            font.pointSize: Appearance.font.size.small
                        }
                    }
                }

                // Divider
                Hairline {
                    Layout.fillWidth: !sheet.splitHorizontal
                    Layout.fillHeight: sheet.splitHorizontal
                    vertical: sheet.splitHorizontal
                }

                // Preview Pane
                StyledRect {
                    id: previewPane

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    Layout.minimumHeight: 0
                    Layout.preferredWidth: sheet.splitHorizontal ? Math.round(sheet.width * 0.44) : -1
                    Layout.preferredHeight: sheet.splitHorizontal ? -1 : Math.round(sheet.height * 0.55)
                    radius: Appearance.rounding.small
                    color: Signal.palette.sunken
                    border.width: 1
                    border.color: Signal.palette.rule
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Appearance.padding.normal
                        spacing: Appearance.spacing.normal
                        clip: true

                        // Empty preview fallback
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: sheet.currentEntry === null

                            StyledText {
                                anchors.centerIn: parent
                                text: qsTr("Select an entry to preview")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.normal
                            }
                        }

                        // Active preview content
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: sheet.currentEntry !== null
                            clip: true

                            // 1) Image preview
                            ColumnLayout {
                                anchors.fill: parent
                                visible: (sheet.currentEntry?.kind ?? "") === "image"
                                spacing: Appearance.spacing.small

                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    Image {
                                        id: previewImage

                                        anchors.fill: parent
                                        visible: (sheet.currentEntry?.kind ?? "") === "image" && Clipboard.isSafeImagePath(sheet.currentEntry?.imagePath ?? "")
                                        source: (sheet.currentEntry?.kind ?? "") === "image" && Clipboard.isSafeImagePath(sheet.currentEntry?.imagePath ?? "")
                                            ? "file://" + sheet.currentEntry.imagePath
                                            : ""
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        cache: false
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    mono: true
                                    tabular: true
                                    text: previewImage.status === Image.Ready && previewImage.implicitWidth > 0
                                        ? `${previewImage.implicitWidth} × ${previewImage.implicitHeight} · ${Clipboard.formatMeta(sheet.currentEntry)}`
                                        : Clipboard.formatMeta(sheet.currentEntry)
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                            }

                            // 2) Color swatch + hex readout
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: Math.min(parent.width - Appearance.padding.large * 2, 340)
                                visible: (sheet.currentEntry?.kind ?? "") === "color"
                                spacing: Appearance.spacing.normal

                                StyledRect {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 140
                                    radius: Appearance.rounding.small
                                    color: Clipboard.qtColorFor(sheet.currentEntry?.colorHex ?? "")
                                    border.width: 1
                                    border.color: Signal.palette.ruleStrong
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    mono: true
                                    tabular: true
                                    text: (sheet.currentEntry?.colorHex ?? "").toUpperCase()
                                    color: Signal.palette.ink
                                    font.pointSize: Appearance.font.size.large
                                    font.weight: Font.DemiBold
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    mono: true
                                    text: sheet.currentEntry?.text ?? ""
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                    wrapMode: Text.WrapAnywhere
                                }
                            }

                            // 3) Text / Code / URL scrollable preview
                            Flickable {
                                id: textPreviewFlick

                                anchors.fill: parent
                                visible: {
                                    const k = sheet.currentEntry?.kind ?? "";
                                    return k !== "image" && k !== "color" && sheet.currentEntry !== null;
                                }
                                clip: true
                                contentWidth: width
                                contentHeight: previewTextBlock.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds

                                StyledScrollBar.vertical: StyledScrollBar {
                                    flickable: textPreviewFlick
                                }

                                ColumnLayout {
                                    width: textPreviewFlick.width
                                    spacing: Appearance.spacing.small

                                    StyledRect {
                                        visible: (sheet.currentEntry?.kind ?? "") === "url"
                                        implicitWidth: Math.min(textPreviewFlick.width, urlDomainLbl.implicitWidth + 16)
                                        implicitHeight: urlDomainLbl.implicitHeight + 6
                                        radius: Appearance.rounding.small
                                        color: Signal.palette.cueWell
                                        clip: true

                                        StyledText {
                                            id: urlDomainLbl

                                            anchors.centerIn: parent
                                            width: Math.min(implicitWidth, Math.max(0, parent.width - 16))
                                            mono: true
                                            text: sheet.currentEntry?.domain ?? ""
                                            color: Signal.palette.onCueWell
                                            font.pointSize: Appearance.font.size.small
                                            elide: Text.ElideRight
                                        }
                                    }

                                    StyledText {
                                        id: previewTextBlock

                                        Layout.fillWidth: true
                                        text: sheet.currentEntry?.text ?? ""
                                        textFormat: Text.PlainText
                                        mono: (sheet.currentEntry?.kind ?? "") === "code" || (sheet.currentEntry?.kind ?? "") === "url"
                                        color: (sheet.currentEntry?.kind ?? "") === "url" ? Signal.palette.cue : Signal.palette.ink
                                        font.pointSize: (sheet.currentEntry?.kind ?? "") === "code"
                                            ? Appearance.font.size.small
                                            : Appearance.font.size.normal
                                        wrapMode: (sheet.currentEntry?.kind ?? "") === "url"
                                            ? Text.WrapAnywhere
                                            : Text.Wrap
                                    }
                                }
                            }
                        }

                        Hairline {
                            Layout.fillWidth: true
                            visible: sheet.currentEntry !== null
                        }

                        // Quick action buttons
                        RowLayout {
                            id: previewActionRow

                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            visible: sheet.currentEntry !== null
                            spacing: Appearance.spacing.small
                            clip: true

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                mono: true
                                tabular: true
                                text: Clipboard.formatMeta(sheet.currentEntry)
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.smaller
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            IconTextButton {
                                id: copyBtn

                                icon: "copy"
                                text: qsTr("Copy")
                                type: IconTextButton.Filled
                                Accessible.name: qsTr("Copy selected entry")
                                onClicked: sheet.copySelectedAndClose()

                                Tooltip {
                                    target: copyBtn
                                    text: qsTr("Copy & close (Enter)")
                                }
                            }

                            IconTextButton {
                                id: pinBtn

                                readonly property bool isPinned: sheet.currentEntry?.pinned === true

                                icon: isPinned ? "pinned" : "pin"
                                text: isPinned ? qsTr("Unpin") : qsTr("Pin")
                                type: IconTextButton.Tonal
                                checked: isPinned
                                Accessible.name: isPinned ? qsTr("Unpin entry") : qsTr("Pin entry")
                                onClicked: sheet.togglePinSelected()

                                Tooltip {
                                    target: pinBtn
                                    text: qsTr("Toggle pin (Ctrl+P)")
                                }
                            }

                            IconTextButton {
                                id: openLinkBtn

                                visible: (sheet.currentEntry?.kind ?? "") === "url" && Clipboard.isSafeHttpUrl(sheet.currentEntry?.text ?? "")
                                icon: "external-link"
                                text: qsTr("Open")
                                type: IconTextButton.Tonal
                                Accessible.name: qsTr("Open link in browser")
                                onClicked: sheet.openSelectedLink()

                                Tooltip {
                                    target: openLinkBtn
                                    text: qsTr("Open link (Ctrl+O)")
                                }
                            }

                            IconButton {
                                id: deleteBtn

                                implicitWidth: Math.max(24, label.implicitWidth + padding * 2)
                                implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                                icon: "trash"
                                type: IconButton.Text
                                accessibleName: qsTr("Delete selected entry")
                                onClicked: sheet.deleteSelected()

                                Tooltip {
                                    target: deleteBtn
                                    text: qsTr("Delete (Ctrl+Del)")
                                }
                            }
                        }
                    }
                }
            }

            // --- Footer hints ------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.normal

                StyledText {
                    Layout.fillWidth: true
                    mono: true
                    text: qsTr("Type to search · ↑↓ navigate · Enter copy · Ctrl+P pin · Ctrl+O open · Ctrl+Del remove · Alt+1-6 filter · Esc close")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.smaller
                    elide: Text.ElideRight
                }
            }
        }
    }
}
