pragma Singleton

import Quickshell
import QtQuick

// Input-modality tracker and Tab scope for the S4 focus contract
// (docs/FOCUS.md). Focus rings show iff activeFocus && keyboard, so
// pointer users never see stale rings and keyboard focus stays visible.
Singleton {
    id: root

    property bool keyboard: false

    // Content root of the drawer that currently holds the keyboard
    // (set by Drawers while its focus grab is active). The bar and
    // every drawer share one window and Qt's tab chain spans the
    // whole window — a FocusScope does not confine it (#84) — so Tab
    // is trapped here instead.
    property Item currentRoot: null

    // Called by focusables at onActiveFocusChanged: focus arriving
    // while pressed is pointer-driven, otherwise keyboard-driven.
    function reportFocus(pressed: bool): void {
        root.keyboard = !pressed;
    }

    // Called on any pointer press in shell chrome.
    function reportPointer(): void {
        root.keyboard = false;
    }

    function contains(scope: Item, item: Item): bool {
        for (let it = item; it; it = it.parent)
            if (it === scope)
                return true;
        return false;
    }

    function _isVerticalScrollContainer(item: Item): bool {
        return ("contentY" in item)
            && ("contentHeight" in item)
            && ("flickableDirection" in item)
            && item.contentHeight > item.height
            && (item.flickableDirection === Flickable.VerticalFlick
                || item.flickableDirection === Flickable.AutoFlickIfNeeded
                || item.flickableDirection === Flickable.HorizontalAndVerticalFlick);
    }

    // Whether an item is actually on screen inside scope: loaded but
    // clipped-away content (e.g. neighbouring dashboard panes inside a
    // clipping Flickable) reports visible === true and must be skipped,
    // while controls inside a vertically scrollable Flickable stay
    // reachable and are scrolled into view on focus.
    function shown(scope: Item, item: Item): bool {
        if (!item.visible || !item.enabled || item.width <= 0 || item.height <= 0)
            return false;
        for (let a = item.parent; a && a !== scope.parent; a = a.parent) {
            if (!a.clip)
                continue;
            const r = item.mapToItem(a, 0, 0);
            if (r.x + item.width <= 0 || r.x >= a.width)
                return false;
            if (_isVerticalScrollContainer(a)) {
                const rc = item.mapToItem(a.contentItem, 0, 0);
                if (rc.y + item.height <= 0 || rc.y >= a.contentHeight)
                    return false;
                continue;
            }
            if (r.y + item.height <= 0 || r.y >= a.height)
                return false;
        }
        return true;
    }

    function ensureVisible(scope: Item, item: Item): void {
        if (!item)
            return;
        for (let a = item.parent; a && a !== scope.parent; a = a.parent) {
            if (!_isVerticalScrollContainer(a))
                continue;
            const rc = item.mapToItem(a.contentItem, 0, 0);
            const maxY = Math.max(0, a.contentHeight - a.height);
            const pad = 12;
            if (rc.y < a.contentY)
                a.contentY = Math.max(0, rc.y - pad);
            else if (rc.y + item.height > a.contentY + a.height)
                a.contentY = Math.min(maxY, rc.y + item.height - a.height + pad);
        }
    }

    // Moves focus to the next/previous tab stop inside currentRoot.
    // Returns false when no trap applies (no root, or the item lives
    // outside it) so Qt's default traversal runs.
    function step(from: Item, forward: bool): bool {
        const scope = root.currentRoot;
        if (!scope || !from || !contains(scope, from))
            return false;
        let it = from;
        for (let guard = 0; guard < 256; guard++) {
            it = it.nextItemInFocusChain(forward);
            if (!it || it === from)
                break;
            if (contains(scope, it) && shown(scope, it)) {
                ensureVisible(scope, it);
                it.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
                root.keyboard = true;
                return true;
            }
        }
        // Single stop: stay put rather than leak out of the drawer.
        return true;
    }

    // Enters currentRoot at its first (forward) or last stop. Used by
    // the drawers root key handler when Qt focus sits outside the
    // drawer; false when there is no root, so Tab falls through.
    function enter(forward: bool): bool {
        const scope = root.currentRoot;
        if (!scope)
            return false;
        let it = scope;
        for (let guard = 0; guard < 512; guard++) {
            it = it.nextItemInFocusChain(forward);
            if (!it || it === scope)
                break;
            if (it.activeFocusOnTab && contains(scope, it) && shown(scope, it)) {
                ensureVisible(scope, it);
                it.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
                root.keyboard = true;
                return true;
            }
        }
        return true;
    }

    // Shared Keys.onTabPressed/onBacktabPressed body. Items handle Tab
    // before it propagates to parents, so every focusable delegates
    // here (a parent-level trap is bypassed, #84 prototype T2).
    // Shift+Tab can arrive as Key_Tab + Shift, so both mean backwards.
    function handleTab(item: Item, event: KeyEvent, backtab: bool): void {
        const forward = !backtab && !(event.modifiers & Qt.ShiftModifier);
        event.accepted = root.step(item, forward);
    }
}
