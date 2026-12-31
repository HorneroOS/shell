"""Motion adoption (Signal visual language §11, Caelestia recovery item 3).

Settle curves on size and position, staggered reveals on the dashboard
home and launcher rows, the leading/trailing timing token, and the
optional Lively spring style capped at 6 % overshoot. Smooth stays the
factory style and reduced motion still wins. The offscreen checks open the
real dashboard and sample the staggered frames and the on-air tab bar;
they are skipped, never faked, without quickshell.
"""
import json
import re

import pytest

from chromatic_ui_harness import QS, ROOT
from test_rack_rhythm import render

APPEARANCE = (ROOT / "config" / "Appearance.qml").read_text()
CHOREO = (ROOT / "components" / "motion" / "Choreography.qml").read_text()


def curve(name: str) -> list[float]:
    m = re.search(rf"property list<real> {name}: \[([^\]]+)\]", APPEARANCE)
    return [float(v) for v in m.group(1).split(",")[:4]]


def overshoot(c: list[float]) -> float:
    """Peak of the cubic bezier's progress above 1, as a fraction."""
    _, y1, _, y2 = c
    peak = max(3 * (1 - t) ** 2 * t * y1 + 3 * (1 - t) * t * t * y2 + t ** 3
               for t in (i / 20000 for i in range(20001)))
    return peak - 1


def declared(name: str) -> dict[str, float]:
    m = re.search(rf'property real {name}: style === "snappy" \? 0 : style === "lively" \? ([\d.]+) : ([\d.]+)', APPEARANCE)
    return {"lively": float(m.group(1)), "smooth": float(m.group(2))}


def test_smooth_stays_within_four_percent_and_lively_within_six():
    assert overshoot(curve("settleSmooth")) <= 0.04
    assert overshoot(curve("settleFastSmooth")) <= 0.04
    assert 0.04 < overshoot(curve("settleLively")) <= 0.06
    assert 0.04 < overshoot(curve("settleFastLively")) <= 0.06


def _brace_blocks(src: str, header_pat: str):
    """Yield (match, body) for every balanced-brace block matching header_pat."""
    for m in re.finditer(header_pat, src):
        depth, i = 1, m.end()
        while depth and i < len(src):
            depth += (src[i] == "{") - (src[i] == "}")
            i += 1
        yield m, src[m.end():i - 1]


def test_declared_overshoot_matches_the_curves():
    for token, (smooth, lively) in {"settleOvershoot": ("settleSmooth", "settleLively"),
                                    "settleFastOvershoot": ("settleFastSmooth", "settleFastLively")}.items():
        d = declared(token)
        assert d["smooth"] == pytest.approx(overshoot(curve(smooth)), abs=0.002)
        assert d["lively"] == pytest.approx(overshoot(curve(lively)), abs=0.002)
    surf = (ROOT / "components" / "placement" / "AnchoredSurface.qml").read_text()
    assert "travel > 200 || travel * c.settleOvershoot > 8" in surf
    assert "travel > 200 || travel * c.settleFastOvershoot > 8" in surf
    end_fn = surf.split("function _end(): void {", 1)[1].split("\n    }", 1)[0]
    assert "frameAnim.stop();" in end_fn


def test_smooth_is_the_default_and_bouncy_reads_as_lively():
    cfg = json.loads((ROOT / "config" / "shell.default.json").read_text())["appearance"]["anim"]
    assert cfg["curveStyle"] == "smooth" and cfg["trailRatio"] == 1.6
    assert 'property string curveStyle: "smooth"' in (ROOT / "config" / "AppearanceConfig.qml").read_text()
    assert 's === "bouncy" ? "lively"' in APPEARANCE
    look = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "LookSection.qml").read_text()
    anim = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "AnimationsSection.qml").read_text()
    assert 'id: "lively"' in anim and 'id: "bouncy"' not in anim
    assert 'id: "bouncy"' not in look and 'curve: "bouncy"' not in look


def test_settle_never_on_opacity_or_colour():
    # Temporary unowned exclusions outside M1.3 write scope (reported to orchestrator):
    unowned_exclusions = {
        "components/widgets/ExtraIndicator.qml",       # M2-owned: Behavior on opacity uses durations.settleFast
        "modules/controlcenter/network/VpnDetails.qml",  # unowned: enter/exit Anim on "opacity" uses durations/curves.settleFast
        "modules/utilities/toasts/Toasts.qml",         # unowned: Anim on "opacity" uses durations.settle
    }
    qml_files = [ROOT / "shell.qml", ROOT / "lock.qml"]
    for top in ("modules", "components", "plugin/qml"):
        qml_files.extend(sorted((ROOT / top).rglob("*.qml")))

    settle_pat = re.compile(r'(kind:\s*"settle(?:Fast)?["\']|curves\.settle(?:Fast)?|durations\.settle(?:Fast)?)')
    bad = []
    for p in qml_files:
        if not p.is_file():
            continue
        rel = str(p.relative_to(ROOT))
        if rel in unowned_exclusions:
            continue
        src = p.read_text(encoding="utf-8", errors="ignore")
        for m, body in _brace_blocks(src, r"\bBehavior on (opacity|color|[A-Za-z0-9_.]*[Cc]olo[u]?r)\s*\{"):
            if settle_pat.search(body):
                bad.append(f"{rel}: Behavior on {m.group(1)}")
        for kind in ("Anim", "MotionAnim", "NumberAnimation", "ColorAnimation", "PropertyAnimation"):
            for _, body in _brace_blocks(src, rf"\b{kind}\s*\{{"):
                if re.search(r'\bpropert(?:y|ies):\s*"[^"]*\b(opacity|[A-Za-z0-9_.]*[Cc]olo[u]?r)\b[^"]*"', body):
                    if settle_pat.search(body):
                        bad.append(f"{rel}: {kind} on opacity/color")
    assert not bad, bad


def test_shared_menu_and_mode_chrome_use_signal_fades():
    menu = (ROOT / "components" / "controls" / "Menu.qml").read_text(encoding="utf-8")
    assert "durations.settle" not in menu.split("Behavior on opacity", 1)[1].split("Behavior on implicitHeight", 1)[0]
    assert "FadeAnim {" in menu
    height_behavior = menu.split("Behavior on implicitHeight", 1)[1]
    assert "MotionAnim {" in height_behavior and 'kind: "settle"' in height_behavior
    assert "durations.settle" not in menu
    chrome = (ROOT / "components" / "ModeChrome.qml").read_text(encoding="utf-8")
    assert "Easing.OutCubic" not in chrome
    assert chrome.count("FadeAnim {") >= 2


def test_trail_token_is_morph_only_and_clamped():
    assert "return morph ? Math.round(ms * trailRatio) : ms;" in CHOREO
    assert "Math.max(1, Math.min(2.5, Appearance.anim.trailRatio))" in CHOREO
    anim = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "AnimationsSection.qml").read_text()
    assert 'qsTr("Trailing edge stretch")' in anim and "from: 1.0" in anim and "to: 2.5" in anim
    assert 'qsTr("Reset motion feel")' in anim and 'curveStyle = "smooth"' in anim and "trailRatio = 1.6" in anim
    tabs = (ROOT / "modules" / "dashboard" / "Tabs.qml").read_text()
    assert "Choreography.trail(Choreography.settleFast)" in tabs


def test_converted_behaviours_use_settle():
    content = (ROOT / "modules" / "dashboard" / "Content.qml").read_text()
    for prop in ("contentX", "implicitWidth", "implicitHeight"):
        assert re.search(rf"Behavior on {prop} \{{\s*MotionAnim \{{\s*kind: \"settle\"", content), prop
    launcher = (ROOT / "modules" / "launcher" / "ContentList.qml").read_text()
    for prop in ("implicitWidth", "implicitHeight"):
        assert re.search(rf"Behavior on {prop} \{{\s*enabled: root.visibilities.launcher\s*MotionAnim \{{\s*kind: \"settle\"", launcher), prop


def test_staggered_reveals_use_the_spec_steps():
    assert "readonly property int staggerStepFine: stagger ? _ms(16) : 0" in CHOREO
    assert "readonly property int staggerMaxFine: 6" in CHOREO
    assert "readonly property int staggerStep: stagger ? _ms(24) : 0" in CHOREO
    dash = (ROOT / "modules" / "dashboard" / "Dash.qml").read_text()
    # The frames of the loaded composition scan in (all three layouts).
    assert "stagger.play(layout.item)" in dash and "onLoaded: Qt.callLater(root.reveal)" in dash
    apps = (ROOT / "modules" / "launcher" / "AppList.qml").read_text()
    assert "step: Choreography.staggerStepFine" in apps and "maxRows: Choreography.staggerMaxFine" in apps
    assert "rowStagger.playRows(rows)" in apps


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_dashboard_open_staggers_and_tab_bar_stretches(tmp_path):
    r = render(tmp_path, 1.0, 1920, 1080, mode="motion")
    assert r["level"] == "standard" and r["style"] == "smooth"
    samples = {s["t"]: s for s in r["samples"]}
    # Mid-reveal the first frame is ahead of the last (reading order) ...
    mid = next(s for s in r["samples"] if 0 < s["opacity"][0] < 1 or (s["opacity"][0] == 1 and s["opacity"][-1] < 1))
    assert mid["opacity"][0] > mid["opacity"][-1], r["samples"]
    # ... and every frame has landed, unshifted, by 600 ms.
    assert samples[600]["opacity"] == [1] * len(samples[600]["opacity"])
    assert samples[600]["shift"] == [0] * len(samples[600]["shift"])
    widths = [s["width"] for s in r["indicator"]]
    rest = r["indicator"][-1]["width"]
    assert max(widths[:-1]) > rest * 1.15, r["indicator"]  # stretched in flight
    assert r["indicator"][-1]["x"] > r["indicator"][0]["x"], r["indicator"]  # landed on tab 3


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_reduced_motion_skips_stagger_and_stretch(tmp_path):
    r = render(tmp_path, 1.0, 1920, 1080, mode="motion", reduced=True)
    assert r["level"] == "off"
    assert all(o == 1 for s in r["samples"] for o in s["opacity"]), r["samples"]
    rest = r["indicator"][-1]["width"]
    assert all(abs(s["width"] - rest) <= 1 for s in r["indicator"]), r["indicator"]
