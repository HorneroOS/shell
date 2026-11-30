"""Sub-milestone M2.5 behavioral & contract tests:
- Workstation Insights (INS-02 limits/deletions/export/purge, zero secrets, stdin transport)
- SystemUsage VRAM & power probes + Performance / AgentCenterPane wiring
- Launcher (? / = bare routing, opt-in FX loader, FadeAnim, categories/recents, Apps a11y)
- ExtensionsPane & DeckManager multi-root / reauth_required contracts
- AreaPicker / Picker private 0700 temp dir, OCR alignment, Niri reachability
- CapturePane ocr-langs list --json, Color Picker, TextButton disabled binding
- CompanionCollectionSection bounded sourceSize + pixelArt preservation
- WCAG 2.2 AA Interactive / FocusRing / >=24x24 targets across M2.5 surfaces
"""
from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SERVICES = ROOT / "services"
LAUNCHER = ROOT / "modules" / "launcher"
CC = ROOT / "modules" / "controlcenter"


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_js(module: Path, driver: str):
    node = shutil.which("node")
    assert node, "node is required to execute pure-JS service modules"
    src = module.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\n" + driver],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


# ---------------------------------------------------------------------------
# 1. WorkstationInsights (JS model + QML stdin/limits/nudge)
# ---------------------------------------------------------------------------


def test_workstationinsights_js_app_limits_deletions_export_purge_and_zero_secrets():
    out = _run_js(
        SERVICES / "workstationinsights.js",
        """
const base = emptyLedger();
const sanitized = sanitizeLedger({
  enabled: true,
  retentionDays: 14,
  excludedApps: ["Bitwarden.desktop", "bitwarden"],
  appLimits: {
    "Code.desktop": 90,
    "firefox": 0,
    "bad": -5,
    "nvim": 9999
  },
  days: {}
});

const day1 = new Date(2026, 10, 29, 10, 0, 0).getTime();
const day2 = new Date(2026, 10, 30, 11, 0, 0).getTime();

let l = sanitized;
l = recordSample(l, { enabled: true, appId: "Code.desktop", deltaSeconds: 120, nowMs: day1 }).ledger;
l = recordSample(l, { enabled: true, appId: "Code.desktop", deltaSeconds: 60, nowMs: day2, agentActive: true }).ledger;
l = recordSample(l, { enabled: true, appId: "firefox", deltaSeconds: 45, nowMs: day2 }).ledger;

const todayCodeBefore = todayAppSeconds(l, "code", day2);
const todayCodeAfterAppDelete = deleteAppHistory(l, "Code.desktop");
const todayCodeAfter = todayAppSeconds(todayCodeAfterAppDelete, "code", day2);
const todayFirefoxAfter = todayAppSeconds(todayCodeAfterAppDelete, "firefox", day2);

const afterDayDelete = deleteDay(l, "2026-11-29");
const exported = JSON.parse(exportJson(l));
const purged = purgeAllData(l);

console.log(JSON.stringify({
  baseHasAppLimits: typeof base.appLimits === "object" && base.appLimits !== null,
  sanitizedLimits: sanitized.appLimits,
  todayCodeBefore,
  todayCodeAfter,
  todayFirefoxAfter,
  day1RemovedWhenEmpty: !("2026-11-29" in todayCodeAfterAppDelete.days),
  day2KeptTotal: todayCodeAfterAppDelete.days["2026-11-30"].totalSeconds,
  day2KeptAgent: todayCodeAfterAppDelete.days["2026-11-30"].agentActivitySeconds,
  afterDayDeleteHasDay1: "2026-11-29" in afterDayDelete.days,
  afterDayDeleteHasDay2: "2026-11-30" in afterDayDelete.days,
  exportedHasLimits: exported.appLimits && exported.appLimits.code === 90,
  exportedHasDays: Boolean(exported.days && exported.days["2026-11-30"]),
  purgedDaysCount: Object.keys(purged.days).length,
  purgedPreservedLimits: purged.appLimits && purged.appLimits.code === 90,
  purgedPreservedEnabled: purged.enabled === true
}));
""",
    )
    assert out["baseHasAppLimits"] is True
    assert out["sanitizedLimits"]["code"] == 90
    assert "firefox" not in out["sanitizedLimits"]
    assert "bad" not in out["sanitizedLimits"]
    assert out["sanitizedLimits"]["nvim"] == 1440
    assert out["todayCodeBefore"] == 60
    assert out["todayCodeAfter"] == 0
    assert out["todayFirefoxAfter"] == 45
    assert out["day1RemovedWhenEmpty"] is True
    assert out["day2KeptTotal"] == 45
    assert out["day2KeptAgent"] == 60
    assert out["afterDayDeleteHasDay1"] is False
    assert out["afterDayDeleteHasDay2"] is True
    assert out["exportedHasLimits"] is True
    assert out["exportedHasDays"] is True
    assert out["purgedDaysCount"] == 0
    assert out["purgedPreservedLimits"] is True
    assert out["purgedPreservedEnabled"] is True


def test_insights_and_websearch_use_stdin_no_env_json():
    insights = _read("services/WorkstationInsights.qml")
    assert "HORNERO_INSIGHTS_BODY" not in insights
    assert "stdinEnabled: true" in insights
    assert "chmod 600" in insights

    websearch = _read("modules/launcher/services/WebSearch.qml")
    assert "HORNERO_WEBSEARCH_BODY" not in websearch
    assert "stdinEnabled: true" in websearch
    assert "chmod 600" in websearch


def test_workstationinsights_qml_ins02_limits_and_nudge():
    insights = _read("services/WorkstationInsights.qml")
    for token in (
        "appLimits",
        "appLimitReached",
        "setAppLimit",
        "removeAppLimit",
        "snoozeAppLimit",
        "overrideToday",
        "deleteAppHistory",
        "deleteDay",
        "todayAppSeconds",
        "Toaster.toast",
    ):
        assert token in insights, token
    assert "activeWindowTitle" not in insights


def test_system_usage_vram_and_power_probes_due_gated():
    sys_usage = _read("services/SystemUsage.qml")
    for token in (
        "vramUsed",
        "vramTotal",
        "vramPerc",
        "vramAvailable",
        "powerWatts",
        "powerAvailable",
        "due(",
    ):
        assert token in sys_usage, token
    assert "memory.used,memory.total" in sys_usage or "mem_info_vram" in sys_usage


def test_performance_qml_wires_insights_and_real_vram_power():
    perf = _read("modules/dashboard/Performance.qml")
    for token in (
        "WorkstationInsights",
        "SystemUsage.vramAvailable",
        "SystemUsage.vramUsed",
        "SystemUsage.vramTotal",
        "PowerProfiles",
    ):
        assert token in perf, token


def test_agent_center_pane_wires_insights_without_forbidden_tokens():
    pane = _read("modules/controlcenter/agents/AgentCenterPane.qml")
    for token in (
        "WorkstationInsights",
        "setEnabled",
        "setRetentionDays",
        "purgeAllData",
        "exportJson",
    ):
        assert token in pane, token
    assert "appLimits" in pane or "setAppLimit" in pane
    for forbidden in ("curl", "wget", "sh -c", "bash -c", "download"):
        assert forbidden not in pane, forbidden
    for invented in ("cost", "quota", "token usage", "price"):
        assert invented not in pane.lower(), invented


# ---------------------------------------------------------------------------
# 2. Launcher (? / = bare routing, FX loader, FadeAnim, Apps, Extensions, Deck)
# ---------------------------------------------------------------------------


def test_launcher_bare_question_and_equals_routing():
    providers = _read("modules/launcher/services/Providers.qml")
    assert '"id": "calc"' in providers
    assert '"=" ' in providers or '"="' in providers
    assert '"bare": true' in providers
    assert 'token === "="' in providers

    applist = _read("modules/launcher/AppList.qml")
    assert "Providers.stateFor(" in applist
    assert applist.index("Providers.stateFor(") < applist.index("text.startsWith(prefix)")

    content = _read("modules/launcher/Content.qml")
    assert "Providers.providerFor(" in content

    calc_item = _read("modules/launcher/items/CalcItem.qml")
    assert 'startsWith("=")' in calc_item
    assert "fx_offline" in calc_item


def test_launcher_calc_opt_in_fx_loader_and_settings():
    calc = _read("modules/launcher/services/Calc.qml")
    assert "fxOnlineEnabled: false" in calc
    assert "fx-rates.json" in calc
    assert "setFxRates" in calc
    assert "setFxEnabled" in calc
    assert "refreshFxRates" in calc

    settings = _read("modules/controlcenter/launcher/Settings.qml")
    assert "fx" in settings.lower()

    launcher_pane = _read("modules/controlcenter/launcher/LauncherPane.qml")
    assert "FadeAnim" in launcher_pane
    assert "duration: 1000" not in launcher_pane


def test_launcher_categories_recents_and_apps_a11y():
    content = _read("modules/launcher/Content.qml")
    assert "Development" in content and "ToggleButton" in content

    apps_win = _read("modules/apps/AppsWindow.qml")
    assert "navList.forceActiveFocus" in apps_win

    detail = _read("modules/apps/AppDetailView.qml")
    assert "Accessible.role: Accessible.Pane" in detail
    assert "Accessible.role: Accessible.Heading" in detail
    assert "Accessible.role: Accessible.AlertMessage" in detail


def test_extensions_pane_and_deck_manager_m2_5_contracts():
    ext = _read("modules/controlcenter/plugins/ExtensionsPane.qml") if (CC / "plugins/ExtensionsPane.qml").exists() else _read("modules/controlcenter/extensions/ExtensionsPane.qml")
    assert "Plugins.payloadDir" in ext
    assert "reauth_required" in ext
    assert "Bundled" in ext
    assert "removed" in ext

    deck_candidates = list(ROOT.glob("**/DeckManager.qml"))
    assert deck_candidates, "DeckManager.qml not found"
    deck = deck_candidates[0].read_text(encoding="utf-8")
    assert '"disabled"' in deck
    assert '"reauth-required"' in deck


# ---------------------------------------------------------------------------
# 3. AreaPicker, Picker, CapturePane, CompanionCollectionSection
# ---------------------------------------------------------------------------


def test_picker_private_0700_dir_ocr_alignment_and_niri_guards():
    picker = _read("modules/areapicker/Picker.qml")
    assert "/tmp/hornero-picker-" not in picker
    assert "XDG_RUNTIME_DIR" in picker
    assert "hornero-picker" in picker
    assert "chmod 700" in picker
    assert "trap cleanup EXIT" in picker
    assert 'horneroctl capture ocr --file "$img" --lang "$lang" --yes --json' in picker
    assert "TESSDATA_PREFIX" in picker
    assert "Paths.data" in picker
    assert '"horneroctl", "capture", "ocr-langs", "list", "--json"' in picker
    assert "d.tesseract_present" in picker
    assert "JSON.parse(d.languages" in picker
    assert "lastIpcObject?.at" in picker
    assert "lastIpcObject?.size" in picker
    assert "FocusScope" in picker
    assert "Keys.onTabPressed" in picker
    assert "Accessible.StatusBar" in picker
    assert "Accessible.description: root.statusHint" in picker
    assert "Accessible.name" not in picker
    assert "accessibleName" not in picker


def test_area_picker_niri_ipc_and_initial_mode():
    ap = _read("modules/areapicker/AreaPicker.qml")
    assert 'property string initialMode: "screenshot"' in ap
    assert "initialMode: root.initialMode" in ap
    assert "Compositor.openScreenshotPicker();" in ap
    for fn in ("function openOcr()", "function openColor()", "function openInteractive()"):
        assert fn in ap, fn
    # openOcr / openColor / openInteractive must not early-return on nativeScreenshotSelection
    tail = ap.split("function openOcr()", 1)[1]
    assert "nativeScreenshotSelection" not in tail


def test_capture_pane_ocr_langs_color_picker_and_disabled():
    pane = _read("modules/controlcenter/capture/CapturePane.qml")
    assert '["horneroctl", "capture", "ocr-langs", "list", "--json"]' in pane
    assert '["tesseract", "--list-langs"]' in pane
    assert "JSON.parse(d.languages" in pane
    assert "JSON.parse(d.locations" in pane
    assert "d.tesseract_present" in pane
    assert "d.user_dir" in pane
    assert '["horneroctl", "capture", "color", "--yes", "--json"]' in pane
    assert "disabled: !(root.screenshotPresent && !root.busy)" in pane
    assert "disabled: root.busy" in pane
    for forbidden in ("sh -c", "bash -c", "execDetached", "pkexec", "grim", "slurp"):
        assert forbidden not in pane, forbidden


def test_companion_collection_bounded_sourcesize_and_pixelart():
    comp = _read("modules/controlcenter/companion/CompanionCollectionSection.qml")
    assert "sourceSize.width: 96" in comp
    assert "sourceSize.height: 96" in comp
    assert "smooth: !characterCard.isPixelArt" in comp
    assert "sourceSize.width: 48" in comp
    assert "sourceSize.height: 48" in comp
    assert "smooth: !(instanceCard.definition?.canvas?.pixelArt === true)" in comp


# ---------------------------------------------------------------------------
# 4. WCAG 2.2 AA Interactive & Focus Contracts
# ---------------------------------------------------------------------------


def test_wcag_2_2_aa_interactive_and_focus_contracts():
    ws = _read("modules/dashboard/Workspaces.qml")
    for token in (
        "activeFocusOnTab: true",
        "FocusMode.reportFocus",
        "FocusMode.handleTab",
        "Keys.onReturnPressed",
        "Keys.onSpacePressed",
        "FocusRing {",
    ):
        assert token in ws, token

    content = _read("modules/launcher/Content.qml")
    clear_block = content.split("id: clearIcon", 1)[1][:1500]
    assert "Interactive {" in clear_block
    assert "28" in clear_block or "24" in clear_block

    launcher_pane = _read("modules/controlcenter/launcher/LauncherPane.qml")
    lp_clear = launcher_pane.split("id: clearIcon", 1)[1][:1500]
    assert "Interactive {" in lp_clear
    assert "28" in lp_clear or "24" in lp_clear

    calc_item = _read("modules/launcher/items/CalcItem.qml")
    qalc_block = calc_item.split("id: qalc", 1)[1]
    assert "Interactive {" in qalc_block

    cfb = _read("modules/launcher/ColorFilterBar.qml")
    assert "StateLayer {" not in cfb
    assert "Interactive {" in cfb


def test_m2_5_atspi_probe_and_harness_present_and_isolated():
    harness = _read("tests/atspi/m2-5-panes-harness.qml")
    for pane in ("CapturePane", "LauncherPane", "AgentCenterPane", "ExtensionsPane", "Performance"):
        assert pane in harness, pane

    probe_path = ROOT / "tests/atspi/run-m2-5-probe.sh"
    probe = probe_path.read_text(encoding="utf-8")
    assert probe_path.stat().st_mode & 0o111, "run-m2-5-probe.sh must be executable"
    assert "--no-duplicate" in probe
    assert "MUTATION_ATTEMPT" in probe
    assert "XDG_STATE_HOME" in probe
    assert "radio button: Live" in probe
    assert "radio button: Recent bars" in probe


def test_workstationinsights_edge_cases_and_non_racing_purge():
    out = _run_js(
        SERVICES / "workstationinsights.js",
        """
console.log(JSON.stringify({
  desktopWithTitle: normalizeAppId("  Code.DESKTOP secret window title  "),
  desktopPathWithTitle: normalizeAppId("/usr/bin/Firefox.desktop secret"),
  invalidRolloverDate: parseDateKey("2026-13-45"),
  invalidFebDate: parseDateKey("2026-02-29"),
  validLeapDate: parseDateKey("2024-02-29") !== null,
  deleteInvalidDayKeys: Object.keys(deleteDay({ enabled: true, days: { "2026-11-30": { totalSeconds: 10 } } }, "2026-13-45").days),
}));
""",
    )
    assert out["desktopWithTitle"] == "code"
    assert out["desktopPathWithTitle"] == "firefox"
    assert out["invalidRolloverDate"] is None
    assert out["invalidFebDate"] is None
    assert out["validLeapDate"] is True
    assert out["deleteInvalidDayKeys"] == ["2026-11-30"]

    insights = _read("services/WorkstationInsights.qml")
    assert '"file-export"' not in insights
    assert '"file-text"' in insights
    purge_fn = insights.split("function purgeAllData(): void {", 1)[1].split("\n    }", 1)[0]
    assert "if (root.enabled)" in purge_fn
    assert purge_fn.index("if (root.enabled)") < purge_fn.index("purgeProc.running = true")
    assert "pendingAfterWrite" in insights


def test_r2_a11y_limit_label_and_picker_dir_guard():
    perf = _read("modules/dashboard/Performance.qml")
    assert "Remove 60 minute limit" not in perf
    assert "Remove %1 minute limit for %2" in perf
    assert "arg(topAppRow.limitMin)" in perf

    cfb = _read("modules/launcher/ColorFilterBar.qml")
    # Accessible.role/name live on Interactive children only, not duplicated on wrapper StyledRects.
    assert cfb.count("Accessible.role: Accessible.Button") == 2
    assert cfb.count("Accessible.name:") == 2

    calc_item = _read("modules/launcher/items/CalcItem.qml")
    qalc_block = calc_item.split("id: qalc", 1)[1]
    assert qalc_block.count("Accessible.role: Accessible.Button") == 1
    assert qalc_block.count("Accessible.name:") == 1

    picker = _read("modules/areapicker/Picker.qml")
    prep_exit = picker.split("id: prepareDirProc", 1)[1].split("\n    }", 1)[0]
    assert "if (root._privateDirReady)" in prep_exit
    assert prep_exit.index("if (root._privateDirReady)") < prep_exit.index("root._performSave(")
