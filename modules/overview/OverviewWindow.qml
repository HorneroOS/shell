pragma ComponentBehavior: Bound

import "overview.js" as OverviewModel
import qs.components
import qs.components.controls
import qs.components.motion
import qs.modules.instruments as Instruments
import qs.services
import qs.config
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Signal Bezel Visual Window Overview surface (HorneroOS/shell#737).
// Keyboard-first workflow: Left/Right/Up/Down navigate, Enter focuses the
// selected window and closes, Delete or Ctrl+W closes the selected window,
// / or Ctrl+F focuses the filter field, Escape clears filter first then closes.
FocusScope {
    id: sheet

    signal closeRequested
    signal exited

    property bool closing: false
    property bool _shown: false
    readonly property bool _visibleState: sheet._shown && !sheet.closing
    property string query: ""
    property int selectedIndex: 0

    readonly property var activeWsId: Compositor.activeWorkspaceId
    readonly property bool liveThumbnails: Compositor.supports("nativeWindowThumbnails")
    readonly property var windows: OverviewModel.filterAndOrderWindows(Compositor.allWindowSummaries(), sheet.activeWsId, sheet.query)
    readonly property int columns: OverviewModel.gridColumns(sheet.windows.length)
    readonly property var selectedWindow: sheet.windows.length > 0
        ? sheet.windows[Math.max(0, Math.min(sheet.selectedIndex, sheet.windows.length - 1))]
        : null

    focus: true

    onWindowsChanged: {
        if (sheet.windows.length === 0)
            sheet.selectedIndex = 0;
        else if (sheet.selectedIndex >= sheet.windows.length)
            sheet.selectedIndex = sheet.windows.length - 1;
    }

    onQueryChanged: sheet.selectedIndex = 0

    function moveSelection(direction: string): void {
        const next = OverviewModel.moveSelection(sheet.selectedIndex, direction, sheet.windows.length, sheet.columns);
        sheet.selectedIndex = next;
        if (grid.count > 0)
            grid.positionViewAtIndex(next, GridView.Contain);
    }

    function activateWindow(entry: var): void {
        if (!entry)
            return;
        const target = entry.id !== undefined && entry.id !== null ? entry.id : entry.address;
        if (target !== undefined && target !== null)
            Compositor.focusWindow(target);
        sheet.closeRequested();
    }

    function closeTargetWindow(entry: var): void {
        if (!entry)
            return;
        const target = entry.id !== undefined && entry.id !== null ? entry.id : entry.address;
        if (target !== undefined && target !== null)
            Compositor.closeWindow(target);
    }

    function focusSearch(): void {
        searchField.forceActiveFocus();
        searchField.selectAll();
    }

    function handleEscape(): void {
        if (searchField.text !== "") {
            searchField.text = "";
            sheet.forceActiveFocus();
            return;
        }
        sheet.closeRequested();
    }

    function _checkExited(): void {
        if (sheet.closing && panel.opacity <= 0)
            sheet.exited();
    }

    Component.onCompleted: {
        sheet._shown = true;
        sheet.forceActiveFocus();
        if (sheet.closing && panel.opacity <= 0)
            Qt.callLater(sheet._checkExited);
    }

    onClosingChanged: {
        if (!closing) {
            sheet.query = "";
            searchField.text = "";
            sheet.selectedIndex = 0;
            sheet.forceActiveFocus();
        } else if (panel.opacity <= 0) {
            Qt.callLater(sheet._checkExited);
        }
    }

    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;

        if (event.key === Qt.Key_Escape) {
            sheet.handleEscape();
        } else if (event.key === Qt.Key_Left || (!ctrl && !alt && event.key === Qt.Key_H)) {
            sheet.moveSelection("left");
        } else if (event.key === Qt.Key_Right || (!ctrl && !alt && event.key === Qt.Key_L)) {
            sheet.moveSelection("right");
        } else if (event.key === Qt.Key_Up || (!ctrl && !alt && event.key === Qt.Key_K)) {
            sheet.moveSelection("up");
        } else if (event.key === Qt.Key_Down || (!ctrl && !alt && event.key === Qt.Key_J)) {
            sheet.moveSelection("down");
        } else if (event.key === Qt.Key_Home) {
            sheet.moveSelection("home");
        } else if (event.key === Qt.Key_End) {
            sheet.moveSelection("end");
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            sheet.activateWindow(sheet.selectedWindow);
        } else if ((ctrl && event.key === Qt.Key_F) || (!ctrl && !alt && event.key === Qt.Key_Slash)) {
            sheet.focusSearch();
        } else if (event.key === Qt.Key_Delete || (ctrl && event.key === Qt.Key_W)) {
            sheet.closeTargetWindow(sheet.selectedWindow);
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
        Accessible.name: qsTr("Window overview")

        Behavior on opacity {
            NumberAnimation {
                duration: sheet.closing ? Choreography.fade : Choreography.fadeIn
                easing.type: Easing.BezierSpline
                easing.bezierCurve: sheet.closing ? Choreography.curves.exit : Choreography.curves.enter
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: sheet.closing ? Choreography.fade : Choreography.settle
                easing.type: Easing.BezierSpline
                easing.bezierCurve: sheet.closing ? Choreography.curves.exit : Choreography.curves.settle
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Appearance.padding.large
            spacing: Appearance.spacing.normal

            // Header row
            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.normal

                ColumnLayout {
                    spacing: 2

                    Instruments.Eyebrow {
                        channel: "03"
                        text: qsTr("WINDOW OVERVIEW")
                    }

                    StyledText {
                        text: qsTr("%1 open").arg(sheet.windows.length)
                        color: Signal.palette.inkMuted
                        mono: true
                        font.pointSize: Appearance.font.size.small
                    }
                }

                // Filter field
                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 38
                    color: Signal.palette.sunken
                    radius: Appearance.rounding.small
                    border.width: 1
                    border.color: searchField.activeFocus ? Signal.palette.focus : Signal.palette.rule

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

                            Layout.fillWidth: true
                            placeholderText: qsTr("Filter windows… (/ or Ctrl+F)")
                            font.pointSize: Appearance.font.size.normal
                            Accessible.name: qsTr("Filter open windows")
                            onTextChanged: sheet.query = text

                            Keys.onPressed: event => {
                                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                                if (event.key === Qt.Key_Escape) {
                                    sheet.handleEscape();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    sheet.activateWindow(sheet.selectedWindow);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up || event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                                    sheet.forceActiveFocus();
                                    if (event.key === Qt.Key_Down)
                                        sheet.moveSelection("down");
                                    else if (event.key === Qt.Key_Up)
                                        sheet.moveSelection("up");
                                    else if (event.key === Qt.Key_Left)
                                        sheet.moveSelection("left");
                                    else
                                        sheet.moveSelection("right");
                                    event.accepted = true;
                                } else if (ctrl && event.key === Qt.Key_W) {
                                    sheet.closeTargetWindow(sheet.selectedWindow);
                                    event.accepted = true;
                                }
                            }
                        }

                        IconButton {
                            visible: searchField.text.length > 0
                            type: IconButton.Text
                            icon: "x"
                            accessibleName: qsTr("Clear window filter")
                            onClicked: {
                                searchField.text = "";
                                sheet.forceActiveFocus();
                            }
                        }
                    }
                }

                IconButton {
                    type: IconButton.Text
                    icon: "x"
                    accessibleName: qsTr("Close overview")
                    onClicked: sheet.closeRequested()
                }
            }

            // Grid or empty state
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.centerIn: parent
                    visible: sheet.windows.length === 0
                    spacing: Appearance.spacing.small

                    Glyph {
                        Layout.alignment: Qt.AlignHCenter
                        name: "layout-grid"
                        size: Appearance.font.size.extraLarge * 2
                        color: Signal.palette.ruleStrong
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: sheet.query.length > 0 ? qsTr("No matching windows") : qsTr("No open windows")
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.large
                    }
                }

                GridView {
                    id: grid

                    anchors.fill: parent
                    visible: sheet.windows.length > 0
                    clip: true
                    model: sheet.windows
                    cellWidth: Math.floor(width / sheet.columns)
                    cellHeight: Math.max(170, Math.min(240, Math.floor(height / Math.max(1, Math.ceil(sheet.windows.length / sheet.columns)))))

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: grid
                    }

                    delegate: Item {
                        id: tile

                        required property var modelData
                        required property int index

                        readonly property bool selected: tile.index === sheet.selectedIndex
                        readonly property bool hasThumbnail: sheet.liveThumbnails && !!tile.modelData.wayland
                        readonly property string displayTitle: tile.modelData.title || tile.modelData.appClass || qsTr("Window")

                        width: grid.cellWidth
                        height: grid.cellHeight

                        StyledRect {
                            id: card

                            anchors.fill: parent
                            anchors.margins: Appearance.spacing.small
                            color: tile.selected ? Signal.palette.lifted : Signal.palette.surface
                            radius: Appearance.rounding.normal
                            border.width: tile.selected ? 2 : 1
                            border.color: tile.selected ? Signal.palette.signal : (tile.modelData.activated ? Signal.palette.ruleStrong : Signal.palette.rule)

                            Interactive {
                                anchors.fill: parent
                                radius: card.radius
                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("%1 on workspace %2").arg(tile.displayTitle).arg(tile.modelData.workspaceName)
                                onClicked: {
                                    sheet.selectedIndex = tile.index;
                                    sheet.activateWindow(tile.modelData);
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: Appearance.padding.normal
                                spacing: Appearance.spacing.small

                                // Top metadata strip
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    StyledRect {
                                        implicitWidth: wsBadge.implicitWidth + Appearance.padding.small * 2
                                        implicitHeight: wsBadge.implicitHeight + 4
                                        radius: Appearance.rounding.small
                                        color: tile.modelData.activated ? Signal.palette.signalWell : Signal.palette.sunken
                                        border.width: 1
                                        border.color: tile.modelData.activated ? Signal.palette.signal : Signal.palette.rule

                                        StyledText {
                                            id: wsBadge

                                            anchors.centerIn: parent
                                            text: qsTr("WS %1").arg(tile.modelData.workspaceName)
                                            mono: true
                                            font.pointSize: Appearance.font.size.small
                                            color: tile.modelData.activated ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: tile.modelData.appClass || qsTr("application")
                                        mono: true
                                        elide: Text.ElideRight
                                        font.pointSize: Appearance.font.size.smaller
                                        color: Signal.palette.inkMuted
                                    }

                                    IconButton {
                                        type: IconButton.Text
                                        icon: "x"
                                        accessibleName: qsTr("Close %1").arg(tile.displayTitle)
                                        onClicked: sheet.closeTargetWindow(tile.modelData)
                                    }
                                }

                                // Thumbnail or Signal Bezel card fallback
                                StyledClippingRect {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: Signal.palette.sunken
                                    radius: Appearance.rounding.small
                                    border.width: 1
                                    border.color: Signal.palette.rule

                                    ScreencopyView {
                                        anchors.fill: parent
                                        visible: tile.hasThumbnail
                                        captureSource: tile.hasThumbnail ? tile.modelData.wayland : null
                                        live: tile.hasThumbnail
                                        constraintSize.width: Math.max(64, Math.round(parent.width))
                                        constraintSize.height: Math.max(48, Math.round(parent.height))
                                    }

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        visible: !tile.hasThumbnail
                                        spacing: Appearance.spacing.smaller

                                        Glyph {
                                            Layout.alignment: Qt.AlignHCenter
                                            name: "app-window"
                                            size: Appearance.font.size.extraLarge * 1.5
                                            color: tile.modelData.activated ? Signal.palette.signal : Signal.palette.inkMuted
                                        }

                                        StyledText {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: tile.modelData.floating ? qsTr("Floating") : qsTr("Tiled")
                                            mono: true
                                            font.pointSize: Appearance.font.size.small
                                            color: Signal.palette.inkMuted
                                        }
                                    }
                                }

                                // Window title footer
                                StyledText {
                                    Layout.fillWidth: true
                                    text: tile.displayTitle
                                    elide: Text.ElideRight
                                    font.weight: tile.selected || tile.modelData.activated ? Appearance.font.weight.medium : Appearance.font.weight.regular
                                    font.pointSize: Appearance.font.size.normal
                                    color: Signal.palette.ink
                                }
                            }
                        }
                    }
                }
            }

            // Footer hints
            StyledText {
                Layout.fillWidth: true
                text: qsTr("Arrows move · Enter focuses · Delete closes · Esc dismisses")
                mono: true
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                elide: Text.ElideRight
            }
        }
    }
}
