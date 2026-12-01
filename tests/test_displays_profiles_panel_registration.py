"""DisplayProfilesPanel type registration (black-pane regression).

#774 added modules/controlcenter/displays/DisplayProfilesPanel.qml and
used it from DisplaysPane.qml, which only carries `import "."`.
Under Quickshell a bare `import "."` does not enumerate sibling files
(verified with a minimal scene: the qualified directory import loads
the panel, the self-import reports "DisplayProfilesPanel is not a
type"), so DisplaysPane failed to create, every living_panels E2E
scene timed out, and the Control Center Displays pane rendered
without its profiles section.

The explicit qmldir in the displays directory registers the type for
the directory import. Pin that registration and the use site so the
pane cannot silently lose the panel again.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DISPLAYS = ROOT / "modules" / "controlcenter" / "displays"


def test_qmldir_registers_display_profiles_panel():
    qmldir = (DISPLAYS / "qmldir").read_text(encoding="utf-8")
    assert "DisplayProfilesPanel 1.0 DisplayProfilesPanel.qml" in qmldir


def test_qmldir_registers_displays_pane():
    qmldir = (DISPLAYS / "qmldir").read_text(encoding="utf-8")
    assert "DisplaysPane 1.0 DisplaysPane.qml" in qmldir


def test_displays_pane_uses_registered_panel_type():
    src = (DISPLAYS / "DisplaysPane.qml").read_text(encoding="utf-8")
    assert "DisplayProfilesPanel {" in src
    assert (DISPLAYS / "DisplayProfilesPanel.qml").is_file()
