"""Signal instrument deck (RFC 0001 §5a/§5b, Visual Language §13).

services/deck.js is a pure module executed under node: the curated
catalogue, the per-screen layout solver, and the per-mode override rules
(persistence, reset). Static contracts pin how the QML hosts consume it.
"""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
JS = ROOT / "services" / "deck.js"
EXPERIENCE = (ROOT / "services" / "Experience.qml").read_text()
CONFIG = (ROOT / "config" / "Config.qml").read_text()


def run_js(expr: str):
    node = shutil.which("node")
    assert node, "node is required to execute services/deck.js"
    src = JS.read_text().replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True, text=True, timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


def compose(area, hidden=(), reserved=(), saved=None, hints=None, ids=None):
    out = run_js(
        f"""
        const all = items({json.dumps(hints or {})});
        const want = {json.dumps(ids)};
        const list = want ? all.filter(i => want.includes(i.id)) : all;
        return compose({{area: {json.dumps(area)}, items: list, hidden: {json.dumps(list_(hidden))},
                        reserved: {json.dumps(list_(reserved))}, saved: {json.dumps(saved or {})}}});
        """
    )
    return out


def list_(v):
    return list(v)


def overlap(a, b):
    return a["x"] < b["x"] + b["width"] and b["x"] < a["x"] + a["width"] and a["y"] < b["y"] + b["height"] and b["y"] < a["y"] + a["height"]


def assert_sane(res, area, reserved=()):
    ps = res["placements"]
    for p in ps:
        assert p["x"] >= 0 and p["y"] >= 0, p
        assert p["x"] + p["width"] <= area["width"], p
        assert p["y"] + p["height"] <= area["height"], p
        assert p["width"] > 0 and p["height"] > 0
        assert 0 <= p["fx"] <= 1 and 0 <= p["fy"] <= 1
        for r in reserved:
            assert not overlap(p, r), (p, r)
    for i, a in enumerate(ps):
        for b in ps[i + 1:]:
            if a["source"] == "deck" and b["source"] == "deck":
                assert not overlap(a, b), (a, b)


# Logical areas: physical resolution divided by the compositor scale,
# minus the bar edge and the shell margin the desktop layer already omits.
SCREENS = {
    "1080p@1": {"width": 1888, "height": 1000},
    "1440p@1.25": {"width": 2016, "height": 1120},
    "2160p@2": {"width": 1888, "height": 1000},
    "2160p@1.5": {"width": 2528, "height": 1400},
    "1366x768@1": {"width": 1334, "height": 690},
    "ultrawide": {"width": 3392, "height": 1300},
    "portrait": {"width": 1040, "height": 1800},
}


# --- catalogue ---------------------------------------------------------

def test_catalogue_is_the_curated_instrument_set():
    out = run_js("return ids();")
    assert out == [
        "hornero-system-insight", "hornero-network-scope", "hornero-audio-deck",
        "hornero-calendar", "hornero-agenda",
    ]


def test_manifest_hints_override_catalogue_sizes_but_keep_minimums():
    out = run_js("""
        const it = items({"hornero-calendar": {width: 100, height: 100, minWidth: 200, minHeight: 300}});
        return it.find(i => i.id === "hornero-calendar");
    """)
    assert out["minWidth"] == 200 and out["minHeight"] == 300
    assert out["width"] == 200 and out["height"] == 300


# --- layout math -------------------------------------------------------

@pytest.mark.parametrize("name", list(SCREENS))
def test_default_layout_is_in_bounds_and_non_overlapping(name):
    area = SCREENS[name]
    res = compose(area)
    assert_sane(res, area)
    assert res["placements"], name


def test_large_screen_shows_the_whole_deck_on_both_flanks():
    area = SCREENS["2160p@1.5"]
    res = compose(area)
    assert res["dropped"] == []
    xs = {p["id"]: p["x"] for p in res["placements"]}
    assert len(xs) == 5
    sides = {"left" if x == 0 else "right" for x in xs.values()}
    assert sides == {"left", "right"}


def test_centre_stays_open_for_windows():
    for name, area in SCREENS.items():
        res = compose(area)
        left = max([p["x"] + p["width"] for p in res["placements"] if p["x"] == 0] or [0])
        right = min([p["x"] for p in res["placements"] if p["x"] != 0] or [area["width"]])
        if left and right < area["width"]:
            assert right - left >= min(480, int(area["width"] * 0.3)), name


def test_small_screen_degrades_by_priority_never_overflows():
    area = SCREENS["1366x768@1"]
    res = compose(area)
    assert_sane(res, area)
    shown = [p["id"] for p in res["placements"]]
    assert shown[0] == "hornero-system-insight"
    assert res["dropped"], "a 690 px tall area cannot hold six instruments"
    assert all(d["reason"] == "no-room" for d in res["dropped"])
    # Dropped widgets are the lowest-priority ones.
    order = run_js("return ids();")
    assert order.index(res["dropped"][0]["id"]) > order.index(shown[0])


def test_laptop_screen_gets_a_real_deck_not_one_card():
    res = compose(SCREENS["1366x768@1"])
    assert len(res["placements"]) >= 3
    assert_sane(res, SCREENS["1366x768@1"])


def test_tiny_area_places_nothing_and_does_not_throw():
    for area in ({"width": 0, "height": 0}, {"width": 300, "height": 200}):
        res = compose(area)
        assert res["placements"] == []
        assert len(res["dropped"]) == 5


def test_reserved_zone_is_never_covered():
    area = SCREENS["1080p@1"]
    clock = {"x": 1888 - 420, "y": 0, "width": 420, "height": 220}
    res = compose(area, reserved=[clock])
    assert_sane(res, area, reserved=[clock])
    assert any(p["id"] == "hornero-system-insight" for p in res["placements"])
    insight = next(p for p in res["placements"] if p["id"] == "hornero-system-insight")
    assert insight["y"] >= 220


def test_layout_is_deterministic():
    area = SCREENS["1440p@1.25"]
    assert compose(area) == compose(area)


def test_multi_monitor_screens_are_solved_independently():
    big, small = SCREENS["2160p@1.5"], SCREENS["1366x768@1"]
    a, b = compose(big), compose(small)
    assert len(a["placements"]) > len(b["placements"])
    # Fractions describe the same place on any resolution.
    for p in a["placements"]:
        free = big["width"] - p["width"]
        assert abs(p["x"] - round(p["fx"] * free)) <= 1


def test_hidden_widgets_are_skipped_and_reported():
    area = SCREENS["1080p@1"]
    res = compose(area, hidden=["hornero-system-insight"])
    assert all(p["id"] != "hornero-system-insight" for p in res["placements"])
    assert {"id": "hornero-system-insight", "reason": "hidden"} in res["dropped"]


def test_missing_extension_leaves_no_gap_reserved_for_it():
    area = SCREENS["1080p@1"]
    full = compose(area)
    partial = compose(area, ids=["hornero-network-scope", "hornero-audio-deck"])
    assert [p["id"] for p in partial["placements"]] == ["hornero-network-scope", "hornero-audio-deck"]
    assert_sane(partial, area)
    assert len(partial["placements"]) < len(full["placements"])


def test_user_geometry_wins_and_is_clamped():
    area = SCREENS["1080p@1"]
    saved = {"hornero-calendar": {"fx": 0.5, "fy": 0.5, "width": 300, "height": 400}}
    res = compose(area, saved=saved)
    cal = next(p for p in res["placements"] if p["id"] == "hornero-calendar")
    assert cal["source"] == "user"
    assert cal["width"] == 300 and cal["height"] == 400
    assert cal["x"] == round(0.5 * (area["width"] - 300))
    wild = {"hornero-calendar": {"fx": 9, "fy": -3, "width": 99999, "height": 5}}
    res = compose(area, saved=wild)
    cal = next(p for p in res["placements"] if p["id"] == "hornero-calendar")
    assert_sane({"placements": [cal]}, area)
    assert cal["height"] >= 340


# --- overrides: persistence and reset -----------------------------------

def test_overrides_are_per_mode_and_survive_a_round_trip():
    out = run_js("""
        let d = {};
        d = setHidden(d, "signal", "hornero-agenda", true).deck;
        d = setGeometry(d, "signal", "DP-1", "hornero-calendar", {fx: 0.25, fy: 0.5, width: 320, height: 420}).deck;
        d = setHidden(d, "studio", "hornero-calendar", true).deck;
        const stored = JSON.parse(JSON.stringify(d));
        return {
            signalHidden: hiddenFor(stored, "signal"),
            studioHidden: hiddenFor(stored, "studio"),
            everydayHidden: hiddenFor(stored, "everyday"),
            saved: savedFor(stored, "signal", "DP-1"),
            otherScreen: savedFor(stored, "signal", "HDMI-A-1"),
            custom: isCustomised(stored, "signal"),
            everydayCustom: isCustomised(stored, "everyday"),
        };
    """)
    assert out["signalHidden"] == ["hornero-agenda"]
    assert out["studioHidden"] == ["hornero-calendar"]
    assert out["everydayHidden"] == []
    assert out["saved"]["hornero-calendar"] == {"fx": 0.25, "fy": 0.5, "width": 320, "height": 420}
    assert out["otherScreen"] == {}
    assert out["custom"] is True and out["everydayCustom"] is False


def test_reset_restores_defaults_for_one_screen_or_the_whole_mode():
    out = run_js("""
        let d = {};
        d = setHidden(d, "signal", "hornero-agenda", true).deck;
        d = setGeometry(d, "signal", "DP-1", "hornero-calendar", {fx: 0.1, fy: 0.1}).deck;
        d = setGeometry(d, "signal", "DP-2", "hornero-calendar", {fx: 0.9, fy: 0.9}).deck;
        d = setHidden(d, "studio", "hornero-agenda", true).deck;
        const oneScreen = reset(d, "signal", "DP-1");
        const whole = reset(d, "signal", "");
        return {
            dp1: savedFor(oneScreen, "signal", "DP-1"),
            dp2: savedFor(oneScreen, "signal", "DP-2"),
            hiddenKept: hiddenFor(oneScreen, "signal"),
            wholeCustom: isCustomised(whole, "signal"),
            studioKept: hiddenFor(whole, "studio"),
        };
    """)
    assert out["dp1"] == {}
    assert "hornero-calendar" in out["dp2"]
    assert out["hiddenKept"] == ["hornero-agenda"]
    assert out["wholeCustom"] is False
    assert out["studioKept"] == ["hornero-agenda"]


def test_unhiding_removes_the_override_entirely():
    out = run_js("""
        let d = setHidden({}, "signal", "hornero-agenda", true).deck;
        d = setHidden(d, "signal", "hornero-agenda", false).deck;
        return {d: d, custom: isCustomised(d, "signal")};
    """)
    assert out["custom"] is False
    assert out["d"] == {"hidden": {}, "geometry": {}}


def test_sanitize_drops_garbage_and_rejects_bad_writes():
    out = run_js("""
        const dirty = {
            hidden: {signal: ["hornero-agenda", "../etc", 7, "hornero-agenda"], bogus: ["x"]},
            geometry: {signal: {"DP-1": {"hornero-calendar": {fx: 2, fy: "no", width: 10, height: 10}, "Bad Id": {fx: 0, fy: 0}}}},
        };
        return {
            clean: sanitizeDeck(dirty),
            badMode: setHidden({}, "nope", "hornero-agenda", true).ok,
            badId: setHidden({}, "signal", "../x", true).ok,
            badGeo: setGeometry({}, "signal", "DP-1", "hornero-calendar", {fx: "a"}).ok,
            notObject: sanitizeDeck("junk"),
        };
    """)
    assert out["clean"] == {"hidden": {"signal": ["hornero-agenda"]}, "geometry": {}}
    assert out["badMode"] is False and out["badId"] is False and out["badGeo"] is False
    assert out["notObject"] == {"hidden": {}, "geometry": {}}


def test_status_is_honest_about_every_widget():
    out = run_js("""
        const comp = compose({area: {width: 1888, height: 690}, items: items({}), hidden: ["hornero-agenda"]});
        return status(comp, {
            "hornero-system-insight": "ready",
            "hornero-network-scope": "ready",
            "hornero-audio-deck": "failed",
            "hornero-calendar": "untrusted",
            "hornero-agenda": "ready",
        }, ["hornero-agenda"]).map(s => [s.id, s.state]);
    """)
    states = dict(out)
    assert states["hornero-system-insight"] == "shown"
    assert states["hornero-audio-deck"] == "failed"
    assert states["hornero-calendar"] == "untrusted"
    assert states["hornero-agenda"] == "hidden"

    out2 = run_js("""
        const comp = compose({area: {width: 1888, height: 690}, items: items({}), hidden: []});
        return status(comp, {
            "hornero-system-insight": "ready",
            "hornero-network-scope": "reauth-required",
            "hornero-audio-deck": "disabled",
        }, []).map(s => [s.id, s.state]);
    """)
    states2 = dict(out2)
    assert states2["hornero-network-scope"] == "reauth-required"
    assert states2["hornero-audio-deck"] == "disabled"
    assert states2["hornero-calendar"] == "not-installed"


# --- service contracts ---------------------------------------------------

def test_experience_persists_deck_overrides_through_config():
    assert "ExperienceConfig" in CONFIG
    assert "deck: experience.deck" in CONFIG
    for fn in ("setDeckHidden", "setDeckGeometry", "resetDeck"):
        assert f"function {fn}(" in EXPERIENCE
    # Resetting a mode's customisations restores its deck too.
    assert "Deck.reset(Config.experience.deck, id" in EXPERIENCE
    default = json.loads((ROOT / "config" / "shell.default.json").read_text())
    assert default["experience"]["deck"] == {}


# --- host wiring contracts ---------------------------------------------------

HOST = (ROOT / "modules" / "plugins" / "PluginDesktopWidgets.qml").read_text()
FRAME = (ROOT / "modules" / "plugins" / "DesktopWidgetFrame.qml").read_text()
BACKGROUND = (ROOT / "modules" / "background" / "Background.qml").read_text()
PLUGINS = (ROOT / "services" / "Plugins.qml").read_text()
PANE = (ROOT / "modules" / "controlcenter" / "experience" / "ExperiencePane.qml").read_text()


def test_user_geometry_is_placed_first_and_defaults_flow_around_it():
    area = SCREENS["1080p@1"]
    # The person parked the calendar where the system-insight rail would go.
    saved = {"hornero-calendar": {"fx": 1.0, "fy": 0.0, "width": 320, "height": 416}}
    res = compose(area, saved=saved)
    assert_sane(res, area)
    cal = next(p for p in res["placements"] if p["id"] == "hornero-calendar")
    insight = next(p for p in res["placements"] if p["id"] == "hornero-system-insight")
    assert cal["source"] == "user" and (cal["x"], cal["y"]) == (1888 - 320, 0)
    assert not overlap(cal, insight)


def test_deck_only_exists_in_the_instruments_profile():
    exp = (ROOT / "services" / "experience.js").read_text()
    # Only Signal ships `instruments`; every other mode hides or keeps the user's set.
    assert exp.count('"desktopWidgets": "instruments"') == 1
    assert 'Experience.instruments && Experience.desktopWidgetsVisible' in HOST
    assert 'Experience.desktopWidgets === "user" && Experience.desktopWidgetsVisible' in HOST


def test_gaming_and_focus_instantiate_nothing():
    # `none` profiles: neither the user set nor the deck is wanted, the
    # model is empty once the (<=90 ms at motion off) fade ends, and the
    # frame keeps its Loader inactive so no widget draws or holds a lease.
    assert "source: root.userSet ? Plugins.desktopPlugins()" in HOST
    assert "root.deckWanted ? Plugins.deckPlugins() : []" in HOST
    assert "root.deckWanted || deckLayer.opacity > 0 ? root._deckLast : []" in HOST
    assert 'readonly property bool suspended: Experience.desktopWidgets === "none"' in FRAME
    assert "active: !root.suspended" in FRAME
    exp = (ROOT / "services" / "experience.js").read_text()
    for mode in ("focus", "gaming"):
        block = exp[exp.index(f'"{mode}": _profile'):]
        block = block[: block.index("}),")]
        assert '"desktopWidgets": "none"' in block, mode
    assert "readonly property bool desktopWidgetsVisible: policy.desktopWidgetsVisible" in EXPERIENCE
    assert '!(gaming && fs)' in exp


def test_deck_enters_and_exits_with_the_shared_motion_primitives():
    assert "import qs.components.motion" in FRAME and "import qs.components.motion" in HOST
    assert "Choreography.rowDelay(root.channel - 1)" in FRAME
    assert "Choreography.scanTravel" in FRAME
    assert "FadeAnim" in HOST and "FadeAnim" in FRAME
    assert "leaving: !root.deckWanted" in HOST


def test_deck_geometry_never_touches_the_everyday_widget_layout():
    assert "Experience.setDeckGeometry(root.screenName, root.pluginId, geometry)" in FRAME
    assert "Experience.resetDeck(Experience.mode, root.screenName)" in HOST


def test_host_keeps_the_desktop_clock_clear():
    assert "reserved: (clockLoader.item" in BACKGROUND
    assert "desktopWidgets.hasContent" in BACKGROUND


def test_host_keeps_the_companion_perch_clear():
    assert "CompanionStore.posX * win.width" in BACKGROUND
    assert "mascotHere" in BACKGROUND


def test_user_widgets_use_the_deck_solver_and_never_overlap():
    assert "Experience.deckCompose({" in HOST
    assert "userPlacements" in HOST and "noRoomIds" in HOST
    assert "Plugins.desktopNoRoom" in HOST
    assert "autoPlacement" in FRAME


def test_missing_extensions_degrade_honestly():
    for state in ("not-installed", "untrusted", "reauth-required", "disabled", "failed", "safe-mode"):
        assert f'"{state}"' in PLUGINS
    manager = (ROOT / "modules" / "controlcenter" / "experience" / "DeckManager.qml").read_text()
    assert "Plugins.deckAvailability()" in manager
    assert "not installed" in manager and "failed to load" in manager


def test_deck_eligible_enforces_explicit_user_consent():
    body = PLUGINS[PLUGINS.index("function deckEligible"): PLUGINS.index("function deckPlugins")]
    for token in ("!!entry.enabled", "entry.authorized !== false", "entry.reauth_required !== true", 'entry.user_decision !== "removed"'):
        assert token in body, token


def test_deck_never_writes_extension_lifecycle_state():
    body = PLUGINS[PLUGINS.index("function deckEligible"): PLUGINS.index("function setDesktopEditing")]
    assert "horneroctl" not in body and "Process" not in body


def test_glow_stays_inside_amendment_2_limits():
    # The deck never draws glow itself: PluginKit instruments lease it from
    # GlowBudget (3 items, 4 px, 40 %), and only when Experience.glow holds.
    for src in (HOST, FRAME):
        assert "MultiEffect" not in src and "palette.glow" not in src and "DropShadow" not in src
    kit = (ROOT / "plugin" / "qml" / "Hornero" / "PluginKit" / "GlowBudget.qml").read_text()
    assert "readonly property int limit: 3" in kit
    theme = (ROOT / "plugin" / "qml" / "Hornero" / "PluginKit" / "Theme.qml").read_text()
    assert "glowBlur: 4" in theme and "glowAlpha: Math.min(1, 0.4 * ExperienceBridge.glowIntensity)" in theme


def test_idle_cpu_script_is_guarded_and_documented():
    import os
    script = ROOT / "scripts" / "perf-signal-deck.sh"
    assert os.access(script, os.X_OK)
    proc = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
    assert proc.returncode == 0, proc.stderr
    env = {k: v for k, v in os.environ.items() if k != "HORNERO_DISPOSABLE_SESSION"}
    refused = subprocess.run([str(script)], capture_output=True, text=True, env=env)
    assert refused.returncode == 3 and "HORNERO_DISPOSABLE_SESSION" in refused.stderr
    body = script.read_text()
    assert 'qs ipc call experience set' in body and "restore" in body
    doc = (ROOT / "docs" / "EXPERIENCE.md").read_text()
    assert "scripts/perf-signal-deck.sh" in doc and "vm.lock" in doc
    assert "EXPERIENCE.md" in (ROOT / "docs" / "PLUGINS.md").read_text()


def test_deck_ipc_is_documented_and_validated():
    assert "function deck(mode: string)" in EXPERIENCE
    assert "function resetDeck(mode: string)" in EXPERIENCE
    ipc = (ROOT / "docs" / "IPC.md").read_text()
    for fn in ("experience deck", "experience setDeckHidden", "experience resetDeck"):
        assert f"`{fn}" in ipc


def test_deck_never_makes_a_widget_shorter_than_its_content():
    """VA-06: measured content heights raise the solver minimums; no two
    rectangles intersect and nothing is shorter than its need."""
    need = {"hornero-system-insight": 410, "hornero-audio-deck": 333, "hornero-network-scope": 100}
    for area in ({"width": 1920, "height": 1080}, {"width": 1366, "height": 768}, {"width": 2048, "height": 1152}):
        res = run_js(
            f"""
            const list = fitMeasured(items({{}}), {json.dumps(need)});
            return compose({{area: {json.dumps(area)}, items: list, hidden: [], reserved: [], saved: {{}}}});
            """
        )
        assert_sane(res, area)
        by_id = {p["id"]: p for p in res["placements"]}
        ps = res["placements"]
        for i, a in enumerate(ps):
            for b in ps[i + 1:]:
                assert not overlap(a, b), (a["id"], b["id"])
        if "hornero-system-insight" in by_id:
            assert by_id["hornero-system-insight"]["height"] >= 416  # 410 snapped to the 8 px grid
        if "hornero-audio-deck" in by_id:
            assert by_id["hornero-audio-deck"]["height"] >= 336


def test_hosts_feed_measured_content_height_back_to_the_solver():
    frame = (ROOT / "modules/plugins/DesktopWidgetFrame.qml").read_text()
    host = (ROOT / "modules/plugins/PluginDesktopWidgets.qml").read_text()
    assert "pluginLoader.item.implicitHeight + root.headerHeight" in frame
    assert "onNeedMeasured: (id, need) => root.noteNeed(id, need)" in host
    assert "Experience.deckItems(hints, root.measuredNeed)" in host

def test_deck_sees_surfaces_of_installed_but_not_enabled_packages():
    """`catalog install` leaves packages installed and disabled; the deck loads
    trusted first-party widgets without a per-widget enable, so the preview
    reader of disabled packages must record their desktop surface, otherwise
    deckEligible() is false and the deck stays empty ("disabled" in status)."""
    host = (ROOT / "modules" / "plugins" / "PluginHost.qml").read_text()
    reader = host[host.index("id: previewManifestView"):]
    assert "Plugins.markPlacement(previewSlot.modelData.id" in reader
    assert "manifest.files.includes(value)" in reader
    assert "Plugins.markFailed" not in reader


def test_a_floating_reserved_zone_shrinks_a_widget_instead_of_dropping_the_rail():
    """The Companion's perch sits mid-rail: a widget that can live with less
    height stops above it (instead of the whole right rail being lost), and
    nothing ever overlaps the zone or another widget."""
    area = {"width": 1216, "height": 704}
    mascot = {"x": 1000, "y": 400, "width": 128, "height": 128}
    res = compose(area, reserved=[mascot], ids=["hornero-agenda", "hornero-audio-deck", "hornero-calendar"])
    assert_sane(res, area, reserved=[mascot])
    placed = {p["id"]: p for p in res["placements"]}
    assert "hornero-calendar" in placed, res
    assert placed["hornero-calendar"]["y"] + placed["hornero-calendar"]["height"] <= mascot["y"]
    res = compose(area, reserved=[mascot])
    assert_sane(res, area, reserved=[mascot])


# ---- Desktop widgets manager (anchors, order, presets, appearance) -------

def test_anchor_and_order_prefs_change_the_composition_and_validate():
    out = run_js("""
        let d = setAnchor({}, "signal", "hornero-agenda", "right-top").deck;
        d = moveWidget(d, "signal", "hornero-agenda", -1).deck;
        const it = items({}, prefsFor(d, "signal")).find(i => i.id === "hornero-agenda");
        return {
            side: it.side, edge: it.edge, prio: it.priority,
            bad: setAnchor({}, "signal", "hornero-agenda", "middle").ok,
            unknown: setAnchor({}, "signal", "hornero-nope", "left-top").ok,
            factory: items({}).map(i => i.id) .join() === ids().join(),
            cleared: isCustomised(setAnchor(d, "signal", "hornero-agenda", "").deck, "signal"),
        };
    """)
    assert out["side"] == "right" and out["edge"] == "top"
    assert out["prio"] == 3
    assert out["bad"] is False and out["unknown"] is False and out["factory"] is True


def test_moving_to_the_factory_order_stores_nothing():
    out = run_js("""
        let d = moveWidget({}, "signal", "hornero-agenda", -1).deck;
        d = moveWidget(d, "signal", "hornero-agenda", 1).deck;
        return {d: d, custom: isCustomised(d, "signal")};
    """)
    assert out["custom"] is False and out["d"] == {"hidden": {}, "geometry": {}}


def test_presets_save_apply_delete_and_survive_reset():
    out = run_js("""
        let d = setHidden({}, "signal", "hornero-agenda", true).deck;
        d = setStyle(d, "signal", "hornero-calendar", "opacity", 0.7).deck;
        d = savePreset(d, "signal", "My desk").deck;
        const reset1 = reset(d, "signal", "");
        const back = applyPreset(reset1, "signal", "My desk").deck;
        return {
            names: presetNames(reset1, "signal"),
            resetCustom: isCustomised(reset1, "signal"),
            hidden: hiddenFor(back, "signal"),
            opacity: styleOf(back, "signal", "hornero-calendar").opacity,
            badName: savePreset({}, "signal", "../x").ok,
            other: presetNames(reset1, "studio"),
            deleted: presetNames(deletePreset(back, "signal", "My desk").deck, "signal"),
            unknown: applyPreset({}, "signal", "nope").ok,
        };
    """)
    assert out["names"] == ["My desk"] and out["resetCustom"] is False
    assert out["hidden"] == ["hornero-agenda"] and out["opacity"] == 0.7
    assert out["badName"] is False and out["other"] == [] and out["deleted"] == [] and out["unknown"] is False


def test_preset_count_is_bounded():
    out = run_js("""
        let d = {};
        for (let i = 0; i < 7; i++) { const r = savePreset(d, "signal", "p" + i); if (r.ok) d = r.deck; }
        return {n: presetNames(d, "signal").length, overwrite: savePreset(d, "signal", "p0").ok};
    """)
    assert out["n"] == 5 and out["overwrite"] is True


def test_builtin_presets_choose_widgets_and_cozy_looks():
    out = run_js("""
        const mon = applyBuiltin({}, "signal", "monitor").deck;
        const cozy = applyBuiltin({}, "signal", "cozy").deck;
        return {
            monHidden: hiddenFor(mon, "signal"),
            cozyShown: ids().filter(id => hiddenFor(cozy, "signal").indexOf(id) < 0),
            look: styleOf(cozy, "signal", "hornero-calendar"),
            unknown: applyBuiltin({}, "signal", "x").ok,
            sized: items({}, prefsFor(cozy, "signal")).find(i => i.id === "hornero-calendar").width,
        };
    """)
    assert out["monHidden"] == ["hornero-calendar", "hornero-agenda"]
    assert out["cozyShown"] == ["hornero-calendar", "hornero-agenda"]
    assert out["look"] == {"opacity": 0.82, "size": "large", "accent": "cue", "density": "roomy"}
    assert out["unknown"] is False and out["sized"] == 384


def test_style_is_validated_and_factory_values_are_not_stored():
    out = run_js("""
        const bad = [setStyle({}, "signal", "hornero-agenda", "opacity", 0.1).ok,
                     setStyle({}, "signal", "hornero-agenda", "size", "huge").ok,
                     setStyle({}, "signal", "hornero-agenda", "colour", "red").ok];
        const same = setStyle({}, "signal", "hornero-agenda", "density", "cozy").deck;
        const dirty = sanitizeDeck({style: {signal: {"hornero-agenda": {opacity: 9, size: "x", accent: "cue"}, "../x": {accent: "cue"}}}});
        return {bad, same, dirty};
    """)
    assert out["bad"] == [False, False, False]
    assert out["same"] == {"hidden": {}, "geometry": {}}
    assert out["dirty"]["style"] == {"signal": {"hornero-agenda": {"accent": "cue"}}}


def test_frame_applies_deck_style_and_high_contrast_stays_opaque():
    frame = (ROOT / "modules" / "plugins" / "DesktopWidgetFrame.qml").read_text()
    assert "Experience.deckStyleOf(" in frame
    assert "if (Config.appearance.highContrast)" in frame and "root.look.opacity" in frame
    assert "deckStyleOf" in EXPERIENCE and "deckItems" in EXPERIENCE


def test_manager_lives_in_the_experience_pane_and_links_to_extension_settings():
    manager = (ROOT / "modules" / "controlcenter" / "experience" / "DeckManager.qml").read_text()
    pane = (ROOT / "modules" / "controlcenter" / "experience" / "ExperiencePane.qml").read_text()
    ext = (ROOT / "modules" / "controlcenter" / "extensions" / "ExtensionsPane.qml").read_text()
    assert "DeckManager {" in pane
    assert "Plugins.setDesktopEditing(" in manager and "Experience.resetDeck(" in manager
    assert 'navigateTo("extensions", `plugin:${card.modelData}`)' in manager
    assert 'startsWith("plugin:")' in ext and "settingsPluginId = id" in ext
    # Never writes extension lifecycle state or loads a widget for the map.
    assert "Plugins.setEnabled" not in manager and "horneroctl" not in manager and "Loader" not in manager
    assert "StyledSlider {" in manager and "onPressedChanged" in manager
    assert "Managed in Experience" in ext and "Experience.deckCatalogue.includes(row.entry.id)" in ext
    assert "Experience.setDeckStyle(" in manager and "Experience.saveDeckPreset(" in manager


def test_deck_manager_ipc_is_documented():
    ipc = (ROOT / "docs" / "IPC.md").read_text()
    for name in ("setDeckAnchor", "moveDeckWidget", "setDeckStyle", "applyDeckBuiltin", "saveDeckPreset", "applyDeckPreset", "deleteDeckPreset", "deckPresets"):
        assert name in EXPERIENCE and name in ipc, name
