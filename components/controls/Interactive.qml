import ".."
import qs.services
import QtQuick

// Activatable StateLayer: the single S4 keyboard-contract
// implementation (docs/FOCUS.md). Tab stop + Enter/Space activation
// + outer focus ring + focus-reason report. Controls swap their
// StateLayer for this one line; presentational StateLayers stay as
// they are and remain unfocusable.
StateLayer {
    id: root

    // Click-to-focus: without this, Space/Enter after a mouse click
    // would fire on a stale focused control. The modality report
    // below keeps the ring keyboard-only.
    focus: !root.disabled
    activeFocusOnTab: !root.disabled
    onActiveFocusChanged: {
        if (activeFocus)
            FocusMode.reportFocus(root.pressed);
    }
    onPressedChanged: {
        if (pressed)
            FocusMode.reportPointer();
    }

    Keys.onTabPressed: event => FocusMode.handleTab(root, event, false)
    Keys.onBacktabPressed: event => FocusMode.handleTab(root, event, true)

    Keys.onReturnPressed: event => {
        if (!root.disabled) {
            root.clicked(null);
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: event => {
        if (!root.disabled) {
            root.clicked(null);
            event.accepted = true;
        }
    }
    Keys.onSpacePressed: event => {
        if (!root.disabled) {
            root.clicked(null);
            event.accepted = true;
        }
    }

    FocusRing {
        radius: root.radius + 2
    }
}
