"""QtTest (qmltestrunner) E2E suite for Living Desktop surfaces & PluginKit."""
from __future__ import annotations

import subprocess

import pluginkit_harness
from tests.e2e.conftest import QMLTESTRUNNER, ROOT, requires_qmltestrunner


@requires_qmltestrunner
def test_qmltest_living_surfaces_e2e(tmp_path):
    """Run tests/qa/tst_living_surfaces_e2e.qml via Qt6 qmltestrunner."""
    pluginkit_harness.build(tmp_path)
    test_qml = ROOT / "tests" / "qa" / "tst_living_surfaces_e2e.qml"
    proc = subprocess.run(
        [QMLTESTRUNNER, "-import", str(tmp_path), "-input", str(test_qml)],
        capture_output=True,
        text=True,
        timeout=120,
        env={"PATH": pluginkit_harness.os.environ["PATH"], "QT_QPA_PLATFORM": "offscreen", "LIBGL_ALWAYS_SOFTWARE": "1"},
    )
    out = proc.stdout + proc.stderr
    assert "LivingSurfacesE2E" in out, out
    assert ", 0 failed" in out, out
    assert proc.returncode == 0, out
