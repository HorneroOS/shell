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

    // Never bind `focus` to `!root.disabled`: enabling a sibling button
    // (e.g. a clear button when text becomes non-empty) would steal
    // activeFocus from an adjacent TextInput/TextField. Click-to-focus is
    // taken explicitly on pointer press below so Space/Enter after a mouse
    // click does not fire on a stale control, while FocusMode keeps the
    // focus ring keyboard-only.
    focus: false
    activeFocusOnTab: !root.disabled
    onActiveFocusChanged: {
        if (activeFocus)
            FocusMode.reportFocus(root.pressed);
    }
    onPressedChanged: {
        if (pressed) {
            FocusMode.reportPointer();
            if (!root.disabled)
                root.forceActiveFocus(Qt.MouseFocusReason);
        }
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
