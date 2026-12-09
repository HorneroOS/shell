"""Idle-cost guard (shell#651): nothing in an idle path may run unbounded.

Signal mode idled at several times Everyday's CPU because every telemetry
tick (2 Hz) also spawned `sensors`, a GPU read and `lsblk`. These static
contracts keep that class of regression out; the measured side is
`scripts/perf-signal-deck.sh --max-cpu` (docs/PERF_BASELINE.md "Idle
budget"), which needs a real compositor.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCAN_DIRS = ("modules", "components", "services", "plugin/qml", "config", "utils")
SCAN_FILES = ("shell.qml", "lock.qml", "reloadcover/shell.qml")

# Repeating Timers shorter than this must be gated by a `running:` binding.
SUB_SECOND_MS = 1000


def _qml_files():
    for rel in SCAN_FILES:
        p = ROOT / rel
        if p.is_file():
            yield p
    for top in SCAN_DIRS:
        yield from sorted((ROOT / top).rglob("*.qml"))


def _blocks(src: str, kind: str):
    """Yield the body of every `kind { ... }` or `kind on prop { ... }` block (balanced braces)."""
    for m in re.finditer(rf"\b{kind}(?:\s+on\s+[\w.]+)?\s*\{{", src):
        depth, i = 1, m.end()
        while depth and i < len(src):
            depth += (src[i] == "{") - (src[i] == "}")
            i += 1
        yield src[m.end() : i - 1]


def _direct(body: str, prop: str):
    flat = body
    while True:  # drop nested blocks so only the block's own properties remain
        nxt = re.sub(r"\{[^{}]*\}", "", flat)
        if nxt == flat:
            break
        flat = nxt
    m = re.search(rf"\b{prop}:\s*([^\n;]+)", flat)
    return m.group(1).strip() if m else None


def test_no_always_running_subsecond_timer():
    # Temporary unowned exclusion while M2 fixes hidden sub-second timer:
    unowned_visibility_exclusions = {
        "modules/controlcenter/network/WirelessDetails.qml",  # M2-owned: 500ms timer lacks visible gate
    }
    offenders = []
    for path in _qml_files():
        rel = str(path.relative_to(ROOT))
        for body in _blocks(path.read_text(encoding="utf-8"), "Timer"):
            if _direct(body, "repeat") != "true":
                continue
            interval = _direct(body, "interval") or ""
            running = _direct(body, "running")
            literal = re.fullmatch(r"\d+", interval)
            sub_second = (not literal) or int(interval) < SUB_SECOND_MS
            if sub_second and running == "true":
                offenders.append(f"{rel}: interval {interval}")
            if (
                sub_second
                and running is not None
                and rel not in unowned_visibility_exclusions
                and rel.startswith("modules/")
                and not rel.startswith("modules/companion/")
                and not re.search(r"(visible|visibilities)", running, re.IGNORECASE)
            ):
                offenders.append(f"{rel}: sub-second timer lacks visibility gate ({running})")
    assert not offenders, "repeating sub-second Timer without proper running gate:\n" + "\n".join(offenders)


def test_infinite_animations_are_gated():
    # Temporary unowned exclusions for in-flight M1.4 / M2 fixes (M1.3-owned
    # CircularIndicator.qml, HorneroSprite.qml, and reloadcover/shell.qml have
    # zero exemptions):
    unowned_reduced_exclusions = {
        "modules/bar/components/StatusIcons.qml",  # M1.4-owned: BT pulse missing !reducedMotion && visible
        "modules/utilities/cards/Record.qml",      # M2-owned: REC pulse missing !reducedMotion && visible
        "modules/bar/popouts/BatteryGauge.qml",    # M1.4-owned: sheen.visible hides !reducedMotion indirectly
        "modules/background/Wallpaper.qml",        # M2-owned: AnimatedImage playing: true (gated by loader)
    }
    offenders = []
    for path in _qml_files():
        rel = str(path.relative_to(ROOT))
        src = path.read_text(encoding="utf-8")
        for kind in ("NumberAnimation", "SequentialAnimation", "ParallelAnimation", "ColorAnimation", "RotationAnimation", "FrameAnimation", "AnimatedImage"):
            for body in _blocks(src, kind):
                is_infinite = (
                    kind == "FrameAnimation"
                    or (kind == "AnimatedImage")
                    or "Animation.Infinite" in body
                    or re.search(r"\bloops:\s*-1\b", body) is not None
                )
                if not is_infinite:
                    continue
                gate_prop = "playing" if kind == "AnimatedImage" else "running"
                running = _direct(body, gate_prop)
                if running in (None, "true"):
                    if rel not in unowned_reduced_exclusions:
                        offenders.append(f"{rel}: {kind} ({gate_prop}={running})")
                    continue
                if rel not in unowned_reduced_exclusions and not re.search(r"(reducedMotion|anim\.reduced|Choreography\.animated|Theme\.animated|ambientActive)", running):
                    offenders.append(f"{rel}: {kind} missing reduced-motion gate ({gate_prop}: {running})")
    assert not offenders, "Infinite animation without a reduced-motion running gate:\n" + "\n".join(offenders)


def test_clearink_halo_live_is_visibility_gated():
    halo = (ROOT / "components/clearink/ClearInkHalo.qml").read_text(encoding="utf-8")
    sources = list(_blocks(halo, "ShaderEffectSource"))
    assert len(sources) == 1
    live_expr = _direct(sources[0], "live")
    assert live_expr is not None and live_expr != "true"
    assert "root.visible" in live_expr


def test_ambient_loops_gate_on_ambient_intensity():
    # M1.3-owned HorneroSprite.qml is strictly enforced here; M1.4/M1.5/M2
    # ambient loops will be enforced once their milestones land.
    sprite = (ROOT / "components/atmosphere/HorneroSprite.qml").read_text(encoding="utf-8")
    timers = list(_blocks(sprite, "Timer"))
    perch_timer = next(t for t in timers if _direct(t, "repeat") == "true")
    perch_running = _direct(perch_timer, "running") or ""
    assert "ambientActive" in perch_running or "ambientIntensity" in perch_running

    liquid = (ROOT / "components/widgets/LiquidGauge.qml").read_text(encoding="utf-8")
    assert "Choreography.ambientIntensity > 0" in liquid or "Choreography.ambientActive" in liquid


def test_system_usage_probes_run_on_their_own_budget():
    src = (ROOT / "services/SystemUsage.qml").read_text(encoding="utf-8")
    timers = list(_blocks(src, "Timer"))
    assert len(timers) == 1
    handler = timers[0]
    # The cheap reads follow the cadence; telemetry probes (native C++ sysfs/statvfs
    # or opt-in NVIDIA fallback) sit behind a `due()` check, never directly in the tick handler.
    for probe in ("root.probeGpu()", "root.probeSensors()", "root.probePower()", "root.probeDisks()"):
        assert probe in handler, probe
        before = handler[: handler.index(probe)]
        gate = before.rfind("if (root.due(")
        assert gate >= 0 and "}" not in before[gate:], f"{probe} must be started under `if (root.due(...))`"
    assert "SystemTelemetry" in src
    assert "lsblk" not in src
    assert '["sensors"]' not in src
    assert "Config.dashboard.sensorUpdateInterval" in src
    assert "Config.dashboard.diskUpdateInterval" in src


def test_probe_budgets_are_user_settings_with_sane_defaults():
    cfg = (ROOT / "config/DashboardConfig.qml").read_text(encoding="utf-8")
    assert "property int sensorUpdateInterval: 2000" in cfg
    assert "property int diskUpdateInterval: 30000" in cfg
    pane = (ROOT / "modules/controlcenter/dashboard/DashboardPane.qml").read_text(encoding="utf-8")
    assert "Config.dashboard.sensorUpdateInterval = root.sensorInterval" in pane
    assert "Config.dashboard.diskUpdateInterval = root.diskInterval" in pane
    # The pane used to write a key that does not exist (`updateInterval`).
    assert "Config.dashboard.updateInterval" not in pane


def test_perf_script_has_a_budget_gate():
    script = (ROOT / "scripts/perf-signal-deck.sh").read_text(encoding="utf-8")
    assert "--max-cpu" in script and "budget FAILED" in script
