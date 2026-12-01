"""M5 escalated shell bugs: PluginBarWidgets null Overflow, spaces in
extension payload paths (#769 fail-closed tradeoff), and ExtensionsPane
catalogue screenshots via Plugins.payloadDir."""
import json, shutil, subprocess
from pathlib import Path
import pytest

ROOT = Path(__file__).resolve().parent.parent
JS = ROOT / "services" / "extensionstore.js"
WIDGETS = (ROOT / "modules/plugins/PluginBarWidgets.qml").read_text(encoding="utf-8")
PANE = (ROOT / "modules/controlcenter/extensions/ExtensionsPane.qml").read_text(encoding="utf-8")
PLUGINS = (ROOT / "services/Plugins.qml").read_text(encoding="utf-8")
CONFTEST = (ROOT / "tests/e2e/conftest.py").read_text(encoding="utf-8")


def run_js(expr, data=None):
    node = shutil.which("node")
    if not node:
        pytest.skip("node required")
    src = JS.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run([node, "-e", src + "\nconst D=" + json.dumps(data or {}) + ";console.log(JSON.stringify((()=>{" + expr + "})()));"],
                          capture_output=True, text=True, check=True)
    return json.loads(proc.stdout)


def test_replan_guards_null_overflow():
    assert 'if (!Overflow || typeof Overflow.plan !== "function")' in WIDGETS
    assert 'Overflow && typeof Overflow.budgetFor === "function"' in WIDGETS
    assert "KNOWN_BAR_OVERFLOW" not in CONFTEST


def test_pane_catalogue_uses_payloaddir_resolver_with_roots():
    assert "id => Plugins.payloadDir(id)" in PANE
    assert "Plugins.allowedSystemPluginRoots()" in PANE
    assert "userRoot: Plugins.pluginsDir" in PANE
    assert "function allowedSystemPluginRoots" in PLUGINS
    assert "Plugins.fileUrl" in PANE


def test_spaces_in_home_accepted_and_percent_encoded():
    entry = {"id": "foo", "name": "Foo", "marketplace": {"screenshots": [{"path": "assets/my shot.png", "alt": "Shot"}]}}
    spaced = "/home/my user/.local/share/hornero/plugins"
    got = run_js("return screenshotSources(D.e, D.dir, {installed: true});", {"e": entry, "dir": spaced})
    assert got == [{"source": "file:///home/my%20user/.local/share/hornero/plugins/foo/assets/my%20shot.png", "alt": "Shot"}]
    files = {"id": "foo", "screenshot_files": [{"file": "/tmp/my cache/ok file.png", "alt": "F"}]}
    assert run_js("return screenshotSources(D.e, '/p', false);", {"e": files}) == [
        {"source": "file:///tmp/my%20cache/ok%20file.png", "alt": "F"}]


def test_spaces_fix_does_not_reopen_bypass():
    entry = {"id": "foo", "name": "Foo", "marketplace": {"screenshots": [{"path": "assets/shot.png"}]}}
    spaced = "/home/my user/plugins"
    for bad in ("%2e%2e/%2e%2e/outside.png", "assets/..%2foutside.png", "assets/evil.svg#.png",
                "assets/evil.svg?.png", "assets/shot.png#frag", "assets/shot.png?q=1",
                "assets/a\tb.png", "assets/a\nb.png", "../outside.png", "assets/../outside.png"):
        e = {"id": "foo", "name": "Foo", "marketplace": {"screenshots": [{"path": bad}]}}
        assert run_js("return screenshotSources(D.e, D.dir, {installed: true});", {"e": e, "dir": spaced}) == [], bad
    for bad_dir in ("/home/my%20user/plugins", "/home/my\tuser/plugins", "/home/my user/../plugins"):
        assert run_js("return screenshotSources(D.e, D.dir, {installed: true});", {"e": entry, "dir": bad_dir}) == [], bad_dir
    # custom system root with space via resolver + options (HORNERO_SYSTEM_PLUGINS_DIR non-default)
    got = run_js("return screenshotSources(D.e, id => '/opt/my plugins/store/' + id, {installed: true}, {systemRoots: ['/opt/my plugins'], userRoot: '/home/my user/plugins'});", {"e": entry})
    assert got == [{"source": "file:///opt/my%20plugins/store/foo/assets/shot.png", "alt": "Foo"}]
