pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

// Signal segmented switcher (modeled on 05 · POWER and Signal Bezel):
// a `sunken` well with 1 px `rule` hairlines between unselected cells
// and a sliding active indicator (`signalWell` fill, `signal` border,
// `onSignalWell` content). `model` entries may be strings or objects
// `{ id, label, glyph, accessibleName, enabled }`.
Item {
    id: root

    property var model: []
    property int currentIndex: 0
    property string accessibleName: ""
    property bool busy: false
    property string tooltipText: ""

    signal activated(int index)

    property int _focusedIndex: 0
    property bool _ready: false

    function _entryCount(): int {
        return root.model && root.model.length !== undefined ? root.model.length : 0;
    }

    function _entryAt(index: int): var {
        if (!root.model || index < 0 || index >= _entryCount())
            return null;
        return root.model[index];
    }

    function _entryLabel(entry: var): string {
        if (typeof entry === "string")
            return entry;
        if (entry && typeof entry === "object")
            return String(entry.label ?? entry.id ?? "");
        return "";
    }

    function _entryGlyph(entry: var): string {
        if (entry && typeof entry === "object")
            return String(entry.glyph ?? "");
        return "";
    }

    function _entryAccessibleName(entry: var): string {
        if (entry && typeof entry === "object" && entry.accessibleName !== undefined)
            return String(entry.accessibleName);
        return _entryLabel(entry);
    }

    function _entryEnabled(entry: var): bool {
        if (entry && typeof entry === "object" && entry.enabled !== undefined)
            return !!entry.enabled;
        return true;
    }

    function _stepEnabled(fromIndex: int, delta: int): int {
        const count = _entryCount();
        if (count <= 0)
            return -1;
        for (let step = 1; step <= count; step++) {
            const candidate = ((fromIndex + delta * step) % count + count) % count;
            if (_entryEnabled(_entryAt(candidate)))
                return candidate;
        }
        return -1;
    }

    function _syncFocusIndex(): void {
        const count = _entryCount();
        if (count <= 0) {
            _focusedIndex = -1;
            return;
        }
        if (currentIndex >= 0 && currentIndex < count && _entryEnabled(_entryAt(currentIndex))) {
            _focusedIndex = currentIndex;
            return;
        }
        for (let i = 0; i < count; i++) {
            if (_entryEnabled(_entryAt(i))) {
                _focusedIndex = i;
                return;
            }
        }
        _focusedIndex = 0;
    }

    function _activate(index: int): void {
        if (!root.enabled || root.busy)
            return;
        const count = _entryCount();
        if (index < 0 || index >= count)
            return;
        if (!_entryEnabled(_entryAt(index)))
            return;
        root._focusedIndex = index;
        root.activated(index);
    }

    Component.onCompleted: {
        _syncFocusIndex();
        Qt.callLater(() => {
            if (root)
                root._ready = true;
        });
    }

    onModelChanged: _syncFocusIndex()
    onCurrentIndexChanged: {
        const count = _entryCount();
        if (currentIndex >= 0 && currentIndex < count)
            _focusedIndex = currentIndex;
    }
    onActiveFocusChanged: {
        if (activeFocus && (_focusedIndex < 0 || _focusedIndex >= _entryCount() || !_entryEnabled(_entryAt(_focusedIndex))))
            _syncFocusIndex();
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: root.accessibleName
    Accessible.description: root.tooltipText

    activeFocusOnTab: enabled
    opacity: root.busy ? 0.65 : 1

    Keys.onLeftPressed: event => {
        if (!root.enabled || root.busy || _entryCount() === 0)
            return;
        const base = root._focusedIndex >= 0 ? root._focusedIndex : root.currentIndex;
        const next = root._stepEnabled(base, -1);
        if (next >= 0) {
            root._focusedIndex = next;
            root._activate(next);
        }
        event.accepted = true;
    }

    Keys.onRightPressed: event => {
        if (!root.enabled || root.busy || _entryCount() === 0)
            return;
        const base = root._focusedIndex >= 0 ? root._focusedIndex : root.currentIndex;
        const next = root._stepEnabled(base, 1);
        if (next >= 0) {
            root._focusedIndex = next;
            root._activate(next);
        }
        event.accepted = true;
    }

    Keys.onReturnPressed: event => {
        if (root.enabled && !root.busy && _entryCount() > 0) {
            const idx = (root._focusedIndex >= 0 && root._focusedIndex < _entryCount()) ? root._focusedIndex : root.currentIndex;
            root._activate(idx);
            event.accepted = true;
        }
    }

    Keys.onEnterPressed: event => {
        if (root.enabled && !root.busy && _entryCount() > 0) {
            const idx = (root._focusedIndex >= 0 && root._focusedIndex < _entryCount()) ? root._focusedIndex : root.currentIndex;
            root._activate(idx);
            event.accepted = true;
        }
    }

    Keys.onSpacePressed: event => {
        if (root.enabled && !root.busy && _entryCount() > 0) {
            const idx = (root._focusedIndex >= 0 && root._focusedIndex < _entryCount()) ? root._focusedIndex : root.currentIndex;
            root._activate(idx);
            event.accepted = true;
        }
    }

    UiTooltip {
        target: root
        text: root.tooltipText
    }

    implicitWidth: Math.max(64, row.implicitWidth + 2)
    implicitHeight: Math.max(28, row.implicitHeight + 2)

    readonly property Item _selectedCell: (root.currentIndex >= 0 && root.currentIndex < repeater.count) ? repeater.itemAt(root.currentIndex) : null

    Rectangle {
        id: well

        anchors.fill: parent
        radius: Theme.personalityMeta?.chipRadius ?? Theme.rounding.small
        color: Theme.palette.sunken
        border.width: Theme.personalityMeta?.borderWidth ?? 1
        border.color: Theme.personalityMeta?.borderColor ?? Theme.palette.rule

        Rectangle {
            id: indicator

            visible: root._selectedCell !== null
            x: root._selectedCell ? (row.x + root._selectedCell.x) : 0
            y: root._selectedCell ? (row.y + root._selectedCell.y) : 0
            width: root._selectedCell ? root._selectedCell.width : 0
            height: root._selectedCell ? root._selectedCell.height : 0
            radius: Math.max(1, (Theme.personalityMeta?.chipRadius ?? Theme.rounding.small) - 1)
            color: !root.enabled ? Theme.palette.raised : Theme.palette.signalWell
            border.width: 1
            border.color: !root.enabled ? Theme.palette.rule : Theme.palette.signal

            Behavior on x {
                enabled: root._ready && !Theme.reducedMotion
                NumberAnimation {
                    duration: Theme.duration("medium")
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.anim.curves.standard
                }
            }

            Behavior on width {
                enabled: root._ready && !Theme.reducedMotion
                NumberAnimation {
                    duration: Theme.duration("medium")
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.anim.curves.standard
                }
            }

            Behavior on color {
                ColorAnimation {
                    duration: Theme.duration("quick")
                }
            }
        }

        // Fallback focus ring when the model is empty.
        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: (Theme.personalityMeta?.chipRadius ?? Theme.rounding.small) + 2
            color: "transparent"
            border.width: 2
            border.color: Theme.palette.focus
            visible: root.activeFocus && Theme.keyboardFocus && root.enabled && repeater.count === 0
        }
    }

    RowLayout {
        id: row

        anchors.fill: parent
        anchors.margins: 1
        spacing: 0

        Repeater {
            id: repeater

            model: root.model

            Item {
                id: cell

                required property int index
                required property var modelData

                readonly property bool selected: index === root.currentIndex
                readonly property bool itemEnabled: root._entryEnabled(modelData)
                readonly property bool cellEnabled: root.enabled && !root.busy && itemEnabled
                readonly property string label: root._entryLabel(modelData)
                readonly property string glyph: root._entryGlyph(modelData)
                readonly property string a11yName: root._entryAccessibleName(modelData)
                readonly property color fgColor: (!root.enabled || !cell.itemEnabled)
                    ? Theme.palette.inkFaint
                    : cell.selected
                        ? Theme.palette.onSignalWell
                        : (hover.hovered ? Theme.palette.ink : Theme.palette.inkMuted)
                readonly property real naturalInnerWidth: (iconItem.visible ? iconItem.implicitWidth : 0)
                    + (labelItem.visible ? labelItem.implicitWidth : 0)
                    + ((iconItem.visible && labelItem.visible) ? Theme.spacing.small : 0)
                readonly property real naturalWidth: naturalInnerWidth + Theme.padding.normal * 2

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: naturalWidth
                Layout.minimumWidth: 0
                implicitWidth: naturalWidth
                implicitHeight: Math.max(26, Math.max(iconItem.implicitHeight, labelItem.implicitHeight) + Theme.padding.smaller * 2)

                Accessible.role: Accessible.RadioButton
                Accessible.name: cell.a11yName
                Accessible.checked: cell.selected

                Rectangle {
                    anchors.fill: parent
                    radius: Math.max(1, (Theme.personalityMeta?.chipRadius ?? Theme.rounding.small) - 1)
                    color: !cell.selected && cell.cellEnabled
                        ? (tap.pressed ? Theme.palette.lifted : hover.hovered ? Theme.palette.raised : "transparent")
                        : "transparent"

                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.duration("quick")
                        }
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: Math.max(8, parent.height - Theme.padding.smaller * 2)
                    color: Theme.palette.rule
                    visible: cell.index > 0 && !cell.selected && (cell.index - 1) !== root.currentIndex
                }

                HoverHandler {
                    id: hover
                    enabled: cell.cellEnabled
                }

                TapHandler {
                    id: tap
                    enabled: cell.cellEnabled
                    onTapped: root._activate(cell.index)
                }

                Row {
                    id: cellRow

                    anchors.centerIn: parent
                    width: Math.min(cell.naturalInnerWidth, Math.max(0, cell.width - Theme.padding.small * 2))
                    spacing: (iconItem.visible && labelItem.visible) ? Theme.spacing.small : 0

                    UiIcon {
                        id: iconItem

                        visible: cell.glyph.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        name: cell.glyph
                        size: Theme.font.size.normal
                        color: cell.fgColor
                    }

                    Text {
                        id: labelItem

                        visible: cell.label.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, cellRow.width - (iconItem.visible ? iconItem.implicitWidth + cellRow.spacing : 0))
                        text: cell.label
                        color: cell.fgColor
                        font.family: Theme.font.family.mono
                        font.pointSize: Theme.font.size.small
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: Theme.font.size.small * 0.08
                        font.features: ({
                                "tnum": 1
                            })
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -2
                    radius: (Theme.personalityMeta?.chipRadius ?? Theme.rounding.small) + 2
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.palette.focus
                    visible: root.activeFocus && Theme.keyboardFocus && root.enabled && cell.index === root._focusedIndex
                }
            }
        }
    }
}
