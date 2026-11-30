"""LayoutPicker accessibility, focus traversal, contrast and motion contracts."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTENT = ROOT / "modules" / "layoutpicker" / "Content.qml"
GRID = ROOT / "modules" / "layoutpicker" / "PresetGrid.qml"
WRAPPER = ROOT / "modules" / "layoutpicker" / "Wrapper.qml"


def test_layout_picker_does_not_trap_tab_in_preset_grid():
    grid = GRID.read_text()
    content = CONTENT.read_text()

    assert "Keys.onTabPressed: event => FocusMode.handleTab(root, event, false)" in grid
    assert "Keys.onBacktabPressed: event => FocusMode.handleTab(root, event, true)" in grid
    assert "Keys.onTabPressed: root.focusIndex" not in grid
    assert "Keys.onBacktabPressed: root.focusIndex" not in grid
    assert "Keys.onTabPressed: event => FocusMode.handleTab(root, event, false)" in content
    assert "Keys.onBacktabPressed: event => FocusMode.handleTab(root, event, true)" in content


def test_layout_picker_wrapper_uses_motion_anim_and_retained_fade():
    wrapper = WRAPPER.read_text()
    assert 'kind: "settle"' in wrapper
    assert 'kind: "exit"' in wrapper
    assert "Choreography.fadeIn" in wrapper
    assert "Choreography.fade" in wrapper
    assert "active: root.shouldBeActive || retained" in wrapper
    assert "curves.settle" not in wrapper


def test_layout_picker_active_card_contrast_and_user_preset_fallback():
    grid = GRID.read_text()
    content = CONTENT.read_text()

    assert "color: card.isActive ? Signal.palette.onSignalWell : Signal.palette.ink" in grid
    assert "root.presetGlyphs[card.modelData.name]" in grid
    assert "Signal.layer(Signal.palette.inkMuted" not in content
