"""Feature Supremacy Core Services tests (FS-Wave 1).

Covers:
  1. Shared CalendarEvents (.ics RFC 5545 parser, RRULEs, TZID, VALARM,
     redaction, opt-in feeds, PluginKit/Calendar read-only facade).
  2. WorkstationInsights (strictly opt-in, privacy invariants, no titles or
     keystrokes, categorization, agentActivitySeconds, retention pruning,
     analytics views, export/purge, 0% idle cost when disabled).
  3. Synced Lyrics (.lrc parser, binary-search activeLineIndex, local sidecar
     paths, opt-in cached LRCLIB, zero timers when hidden or paused).
  4. Launcher `?` WebSearch (7 engines, bang routing, zero keystroke leaks,
     URL safety) & calcparser.js (CSS px/rem, units, cached FX & offline fallback).
  5. AreaPicker OCR & Color Picker + CapturePane OCR & tessdata language packs.
  6. AudioPane 10-band PipeWire/EasyEffects DSP EQ, presets, safety cap,
     balance/mono, Studio Pro-Audio bypass guard, and Spectrum separation.
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
SERVICES = ROOT / "services"
LAUNCHER_SERVICES = ROOT / "modules" / "launcher" / "services"
PLUGINKIT = ROOT / "plugin" / "qml" / "Hornero" / "PluginKit"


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
# 1. CalendarEvents + PluginKit/Calendar
# ---------------------------------------------------------------------------


def test_calendar_ics_parser_rrule_tz_valarm_and_redaction():
    out = _run_js(
        SERVICES / "calendarevents.js",
        """
const ics = [
  "BEGIN:VCALENDAR",
  "VERSION:2.0",
  "X-WR-CALNAME:Work",
  "X-APPLE-CALENDAR-COLOR:#3D405B",
  "BEGIN:VEVENT",
  "UID:evt-daily-1",
  "DTSTART;TZID=America/Argentina/Buenos_Aires:20261130T090000",
  "DURATION:PT30M",
  "SUMMARY:Morning",
  "  Standup\\, Team",
  "LOCATION:Room A\\; Floor 2",
  "RRULE:FREQ=DAILY;COUNT=3",
  "EXDATE;TZID=America/Argentina/Buenos_Aires:20261201T090000",
  "BEGIN:VALARM",
  "ACTION:DISPLAY",
  "DESCRIPTION:Alarm body must not overwrite event description",
  "TRIGGER:-PT15M",
  "END:VALARM",
  "END:VEVENT",
  "BEGIN:VEVENT",
  "UID:evt-allday-1",
  "DTSTART;VALUE=DATE:20261130",
  "SUMMARY:Company Holiday",
  "END:VEVENT",
  "BEGIN:VEVENT",
  "UID:evt-cancelled-1",
  "DTSTART:20261130T140000Z",
  "SUMMARY:Cancelled Sync",
  "STATUS:CANCELLED",
  "END:VEVENT",
  "END:VCALENDAR"
].join("\\r\\n");

const wStart = new Date(2026, 10, 29, 0, 0, 0).getTime();
const wEnd = new Date(2026, 11, 5, 23, 59, 59).getTime();
const parsed = parseIcs(ics, { id: "work" }, wStart, wEnd);

const nov30 = eventsForDate(parsed.events, new Date(2026, 10, 30, 12, 0, 0));
const dec01 = eventsForDate(parsed.events, new Date(2026, 11, 1, 12, 0, 0));
const dec02 = eventsForDate(parsed.events, new Date(2026, 11, 2, 12, 0, 0));
const standup = nov30.find(e => e.uid === "evt-daily-1");
const due = dueReminders(parsed.events, standup.startMs - 10 * 60000, 15 * 60000);

console.log(JSON.stringify({
  valid: parsed.valid,
  calName: parsed.calendar.name,
  calColor: parsed.calendar.color,
  count: parsed.events.length,
  nov30Titles: nov30.map(e => e.title),
  dec01Count: dec01.length,
  dec02Titles: dec02.map(e => e.title),
  standupLoc: standup.location,
  standupDesc: standup.description,
  standupDurationMin: Math.round((standup.endMs - standup.startMs) / 60000),
  redactedLocked: redactedTitle(standup, true),
  redactedUnlocked: redactedTitle(standup, false),
  dueCount: due.length,
  emptyParsed: parseIcs("", { id: "empty" }, wStart, wEnd).events.length,
  invalidParsed: parseIcs("not a calendar", { id: "bad" }, wStart, wEnd).events.length
}));
""",
    )
    assert out["valid"] is True
    assert out["calName"] == "Work"
    assert out["calColor"] == "#3D405B"
    # 2 occurrences of daily standup (Nov 30, Dec 2; Dec 1 excluded by EXDATE) + 1 all-day = 3; cancelled skipped
    assert out["count"] == 3
    assert "Company Holiday" in out["nov30Titles"]
    assert "Morning Standup, Team" in out["nov30Titles"]
    assert out["dec01Count"] == 0
    assert out["dec02Titles"] == ["Morning Standup, Team"]
    assert out["standupLoc"] == "Room A; Floor 2"
    assert out["standupDesc"] == ""
    assert out["standupDurationMin"] == 30
    assert out["redactedLocked"] == "Private event"
    assert out["redactedUnlocked"] == "Morning Standup, Team"
    assert out["dueCount"] == 1
    assert out["emptyParsed"] == 0
    assert out["invalidParsed"] == 0


def test_calendar_weekly_monthly_yearly_and_local_append_roundtrip():
    out = _run_js(
        SERVICES / "calendarevents.js",
        """
const startMs = new Date(2026, 0, 15, 10, 0, 0).getTime();
const ics1 = appendLocalEvent("", {
  title: "Dentist",
  startMs: startMs,
  endMs: startMs + 3600000,
  allDay: false,
  location: "Clinic",
  reminderMinutes: 30
});
const parsed1 = parseIcs(ics1, { id: "local", name: "Personal" }, startMs - 86400000, startMs + 86400000);

const rruleIcs = [
  "BEGIN:VCALENDAR",
  "BEGIN:VEVENT",
  "UID:wk-1",
  "DTSTART:20261130T100000",
  "RRULE:FREQ=WEEKLY;BYDAY=MO,FR;COUNT=4",
  "SUMMARY:Weekly Sync",
  "END:VEVENT",
  "BEGIN:VEVENT",
  "UID:mo-1",
  "DTSTART:20260115T090000",
  "RRULE:FREQ=MONTHLY;COUNT=3",
  "SUMMARY:Monthly Review",
  "END:VEVENT",
  "BEGIN:VEVENT",
  "UID:yr-1",
  "DTSTART;VALUE=DATE:20260501",
  "RRULE:FREQ=YEARLY;COUNT=2",
  "SUMMARY:May Day",
  "END:VEVENT",
  "END:VCALENDAR"
].join("\\n");
const parsedR = parseIcs(rruleIcs, { id: "r" }, new Date(2026, 0, 1).getTime(), new Date(2028, 0, 1).getTime());

console.log(JSON.stringify({
  localCount: parsed1.events.length,
  localTitle: parsed1.events[0].title,
  localReminderMin: Math.round(-parsed1.events[0].reminderOffsetMs / 60000),
  weeklyCount: parsedR.events.filter(e => e.uid === "wk-1").length,
  monthlyCount: parsedR.events.filter(e => e.uid === "mo-1").length,
  yearlyCount: parsedR.events.filter(e => e.uid === "yr-1").length
}));
""",
    )
    assert out == {
        "localCount": 1,
        "localTitle": "Dentist",
        "localReminderMin": 30,
        "weeklyCount": 4,
        "monthlyCount": 3,
        "yearlyCount": 2,
    }


def test_calendar_service_and_pluginkit_facade_contracts():
    svc = (SERVICES / "CalendarEvents.qml").read_text(encoding="utf-8")
    assert "pragma Singleton" in svc
    assert "property bool subscriptionsEnabled: false" in svc
    assert "/calendar/local.ics" in svc
    assert "/calendar/calendars" in svc
    assert "/calendar/subscriptions" in svc
    for st in ('"idle"', '"syncing"', '"offline"', '"error"'):
        assert st in svc, st
    assert "readonly property bool hasEvents:" in svc
    assert "function redactedTitle(" in svc

    facade = (PLUGINKIT / "Calendar.qml").read_text(encoding="utf-8")
    assert "pragma Singleton" in facade
    assert "import qs.services as Services" in facade
    for forbidden in ("Timer {", "Process {", "FileView {", "addLocalEvent", "removeSubscription"):
        assert forbidden not in facade, forbidden
    for member in ("eventsForDate", "upcomingEvents", "calendars", "syncStatus", "hasEvents", "redactedTitle"):
        assert member in facade, member
    for line in facade.splitlines():
        s = line.strip()
        if "property " in s:
            assert s.startswith("readonly property "), f"Calendar facade property must be readonly: {s}"

    qmldir = (PLUGINKIT / "qmldir").read_text(encoding="utf-8")
    assert "singleton Calendar 1.0 Calendar.qml" in qmldir


# ---------------------------------------------------------------------------
# 2. WorkstationInsights
# ---------------------------------------------------------------------------


def test_workstation_insights_privacy_analytics_retention_and_purge():
    out = _run_js(
        SERVICES / "workstationinsights.js",
        """
const base = emptyLedger();
const defaultEnabled = base.enabled;
const day1 = new Date(2026, 10, 29, 10, 0, 0).getTime(); // yesterday
const day2 = new Date(2026, 10, 30, 14, 0, 0).getTime(); // today

// Must NOT record while disabled, paused, private, idle, or locked
const rDisabled = recordSample(base, { enabled: false, appId: "kitty", deltaSeconds: 60, nowMs: day2 });
const rPaused = recordSample(base, { enabled: true, paused: true, appId: "kitty", deltaSeconds: 60, nowMs: day2 });
const rPrivate = recordSample(base, { enabled: true, privateSession: true, appId: "kitty", deltaSeconds: 60, nowMs: day2 });
const rIdle = recordSample(base, { enabled: true, idle: true, appId: "kitty", deltaSeconds: 60, nowMs: day2 });
const rLocked = recordSample(base, { enabled: true, locked: true, appId: "kitty", deltaSeconds: 60, nowMs: day2 });
const rExcluded = recordSample(base, { enabled: true, appId: "keepassxc", excludedApps: ["keepassxc"], deltaSeconds: 60, nowMs: day2 });

let l = cloneLedger(base);
l.enabled = true;
l = recordSample(l, { enabled: true, appId: "kitty", deltaSeconds: 300, nowMs: day1 }).ledger;
l = recordSample(l, { enabled: true, appId: "org.mozilla.firefox.desktop", deltaSeconds: 600, nowMs: day2 }).ledger;
l = recordSample(l, { enabled: true, appId: "code", deltaSeconds: 900, agentActive: true, nowMs: day2 }).ledger;
// Autonomous agent runs even while human is idle
l = recordSample(l, { enabled: true, idle: true, appId: "code", deltaSeconds: 120, agentActive: true, nowMs: day2 }).ledger;

// Retention pruning: add an old day beyond 30 days
l.days["2020-01-01"] = { totalSeconds: 999, agentActivitySeconds: 0, apps: { kitty: 999 }, hours: emptyHours(), categories: emptyCategories() };
l = pruneRetention(l, 30, day2);

const matrix = dayHourHeatmap(l, day2);
const purged = purgeAllData(l);

console.log(JSON.stringify({
  defaultEnabled,
  blocked: [rDisabled.recorded, rPaused.recorded, rPrivate.recorded, rIdle.recorded, rLocked.recorded, rExcluded.recorded],
  todayTotal: todayTotalSeconds(l, day2),
  todayAgent: todayAgentActivitySeconds(l, day2),
  deltaPrev: deltaVsPreviousDay(l, day2),
  avgDaily: averageDailySeconds(l, 7, day2),
  weeklyLen: weeklyTotals(l, day2).length,
  monthlyLen: monthlyHeatmap(l, day2).length,
  matrixShape: [matrix.length, matrix[0].length],
  peakHour0: peakHours(l, day2, 1)[0].hour,
  topApp0: topApps(l, 7, 5, day2)[0],
  codeHistTotal: appHistory(l, "code", 7, day2).totalSeconds,
  hourly14: hourlyBreakdown(l, day2)[14].totalSeconds,
  oldPruned: !l.days["2020-01-01"],
  exportedHasSchema: JSON.parse(exportJson(l)).schema,
  purgedDaysCount: Object.keys(purged.days).length,
  categories: [categorizeApp("code"), categorizeApp("gimp"), categorizeApp("steam"), categorizeApp("discord"), categorizeApp("firefox"), categorizeApp("btop"), categorizeApp("unknown-app")],
  wittyCategories: [categorizeApp("witty"), categorizeApp("com.witty_terminal.witty")]
}));
""",
    )
    assert out["defaultEnabled"] is False
    assert out["blocked"] == [False] * 6
    assert out["todayTotal"] == 1500  # 600 + 900 (idle 120 did NOT add human time)
    assert out["todayAgent"] == 1020  # 900 + 120
    assert out["deltaPrev"] == 1200  # 1500 - 300
    assert out["avgDaily"] == 900  # (300 + 1500) / 2
    assert out["weeklyLen"] == 7
    assert out["monthlyLen"] == 30
    assert out["matrixShape"] == [7, 24]
    assert out["peakHour0"] == 14
    assert out["topApp0"]["appId"] == "code"
    assert out["topApp0"]["category"] == "development"
    assert out["codeHistTotal"] == 900
    assert out["hourly14"] == 1500
    assert out["oldPruned"] is True
    assert out["exportedHasSchema"] == "hornero.workstation_insights.v1"
    assert out["purgedDaysCount"] == 0
    assert out["wittyCategories"] == ["development", "development"]
    assert out["categories"] == [
        "development",
        "creative",
        "gaming",
        "communication",
        "browsing",
        "system",
        "other",
    ]


def test_workstation_insights_qml_privacy_and_idle_contract():
    src = (SERVICES / "WorkstationInsights.qml").read_text(encoding="utf-8")
    assert "pragma Singleton" in src
    assert "property bool enabled: false" in src
    assert "/insights/usage.json" in src
    assert "Compositor.activeWindowAppId" in src
    assert "activeWindowTitle" not in src
    assert "collectionDisclosure" in src
    assert "function pause(" in src and "function resume(" in src
    assert "function exportJson(" in src and "function purgeAllData(" in src
    assert "IdleMonitor {" in src and "LogindManager {" in src
    assert "running: root.recordingActive" in src


# ---------------------------------------------------------------------------
# 3. Synced Lyrics
# ---------------------------------------------------------------------------


def test_lyrics_lrc_parser_sidecar_and_lrclib_helpers():
    out = _run_js(
        SERVICES / "lyrics.js",
        """
const lrc = [
  "[ti:Track One]",
  "[ar:Hornero]",
  "[offset:0]",
  "[00:25.50]Second line",
  "[00:10.00][00:40.00]Repeated chorus"
].join("\\n");
const parsed = parseLrc(lrc);
const lrclibOk = parseLrclibResponse(JSON.stringify({
  syncedLyrics: "[00:05.00]Hello\\n[00:12.00]World",
  plainLyrics: "Hello\\nWorld"
}));
const lrclibMissing = parseLrclibResponse(JSON.stringify({ code: 404, name: "TrackNotFound" }));

console.log(JSON.stringify({
  synced: parsed.synced,
  times: parsed.lines.map(l => l.timeSeconds),
  texts: parsed.lines.map(l => l.text),
  idxBefore: activeLineIndex(parsed.lines, 2.0),
  idxFirst: activeLineIndex(parsed.lines, 10.0),
  idxSecond: activeLineIndex(parsed.lines, 30.0),
  idxLast: activeLineIndex(parsed.lines, 99.0),
  sidecarFile: sidecarPathForMedia("file:///Music/My%20Song.flac"),
  sidecarHttp: sidecarPathForMedia("https://example.invalid/stream.mp3"),
  key1: cacheKey("Hornero", "Track One", "Album", 180),
  url: buildLrclibUrl("Hornero", "Track One", "", 180),
  lrclibOkSynced: lrclibOk.synced,
  lrclibOkCount: lrclibOk.lines.length,
  lrclibMissingOk: lrclibMissing.ok
}));
""",
    )
    assert out["synced"] is True
    assert out["times"] == [10.0, 25.5, 40.0]
    assert out["texts"] == ["Repeated chorus", "Second line", "Repeated chorus"]
    assert out["idxBefore"] == -1
    assert out["idxFirst"] == 0
    assert out["idxSecond"] == 1
    assert out["idxLast"] == 2
    assert out["sidecarFile"] == "/Music/My Song.lrc"
    assert out["sidecarHttp"] == ""
    assert out["key1"].startswith("hornero-track-one-")
    assert "lrclib.net/api/get" in out["url"]
    assert out["lrclibOkSynced"] is True and out["lrclibOkCount"] == 2
    assert out["lrclibMissingOk"] is False


def test_lyrics_qml_opt_in_and_zero_timer_when_hidden_or_paused():
    src = (SERVICES / "Lyrics.qml").read_text(encoding="utf-8")
    assert "pragma Singleton" in src
    assert "property bool onlineFallbackEnabled: false" in src
    assert "running: root.visible && root.isPlaying && root.synced" in src
    assert "interval: 400" in src
    assert "function previewPosition(" in src
    assert "/lyrics" in src
    assert '"unavailable"' in src


# ---------------------------------------------------------------------------
# 4. Launcher WebSearch & CalcParser
# ---------------------------------------------------------------------------


def test_websearch_engines_bangs_and_url_safety():
    out = _run_js(
        LAUNCHER_SERVICES / "websearch.js",
        """
const def = buildResults("quickshell wayland", "duckduckgo");
const ghBang = buildResults("!gh HorneroOS/shell", "duckduckgo");
const awPrefix = buildResults("aw pipewire", "duckduckgo");
const emptyRes = buildResults("", "kagi");
console.log(JSON.stringify({
  engineIds: ENGINES.map(e => e.id),
  defUrl: def[0].url,
  ghId: ghBang[0].engineId,
  ghUrl: ghBang[0].url,
  awId: awPrefix[0].engineId,
  awUrl: awPrefix[0].url,
  emptyId: emptyRes[0].engineId,
  unsafeBlocked: [isSafeHttpUrl("javascript:alert(1)"), isSafeHttpUrl("file:///etc/passwd"), isSafeHttpUrl("https://duckduckgo.com/?q=ok")]
}));
""",
    )
    assert out["engineIds"] == ["duckduckgo", "kagi", "brave", "google", "wikipedia", "archwiki", "github"]
    assert out["defUrl"] == "https://duckduckgo.com/?q=quickshell%20wayland"
    assert out["ghId"] == "github"
    assert out["ghUrl"] == "https://github.com/search?q=HorneroOS%2Fshell"
    assert out["awId"] == "archwiki"
    assert out["awUrl"] == "https://wiki.archlinux.org/index.php?search=pipewire"
    assert out["emptyId"] == "kagi"
    assert out["unsafeBlocked"] == [False, False, True]


def test_websearch_qml_has_no_network_calls_and_is_registered():
    ws = (LAUNCHER_SERVICES / "WebSearch.qml").read_text(encoding="utf-8")
    for forbidden in ("Requests.", "XMLHttpRequest", "curl", "wget"):
        assert forbidden not in ws, forbidden
    assert 'Quickshell.execDetached(["xdg-open", url])' in ws

    providers = (LAUNCHER_SERVICES / "Providers.qml").read_text(encoding="utf-8")
    assert '"id": "web"' in providers
    assert '"prefix": "?"' in providers
    assert providers.index('"id": "web"') < providers.index("root.builtinsRegistered = true")


def test_calcparser_css_units_and_fx_offline_fallback():
    out = _run_js(
        LAUNCHER_SERVICES / "calcparser.js",
        """
const pxToRem = evaluate("32 px to rem");
const remToPx = evaluate("1.5 rem to px");
const kmToMi = evaluate("10 km to mi");
const kgToLb = evaluate("10 kg to lb");
const gbToMib = evaluate("2 gb to mib");
const offlineFx = evaluate("100 usd to eur");
const bareOfflineFx = looksLikeExpression("100 usd to eur");
setFxRates({ base: "USD", rates: { USD: 1, EUR: 0.9, ARS: 1000 } });
const onlineFx = evaluate("100 usd to eur");
const crossFx = evaluate("90 eur to ars");
clearFxRates();
const afterClearFx = evaluate("100 usd to eur");

console.log(JSON.stringify({
  pxToRem, remToPx, kmToMi, kgToLb, gbToMib,
  offlineFx, bareOfflineFx, onlineFx, crossFx, afterClearFx
}));
""",
    )
    assert out["pxToRem"]["ok"] and out["pxToRem"]["text"] == "2 rem"
    assert out["remToPx"]["ok"] and out["remToPx"]["text"] == "24 px"
    assert out["kmToMi"]["ok"] and out["kmToMi"]["text"].endswith(" mi")
    assert out["kgToLb"]["ok"] and out["kgToLb"]["text"].endswith(" lb")
    assert out["gbToMib"]["ok"] and out["gbToMib"]["text"] == "2048 MiB"
    assert out["offlineFx"]["ok"] is False and out["offlineFx"]["error"] == "fx_offline"
    assert out["bareOfflineFx"] is False
    assert out["onlineFx"]["ok"] and out["onlineFx"]["text"] == "90 EUR"
    assert out["crossFx"]["ok"] and out["crossFx"]["text"] == "100000 ARS"
    assert out["afterClearFx"]["ok"] is False


# ---------------------------------------------------------------------------
# 5. AreaPicker OCR & Color Picker + CapturePane OCR & tessdata
# ---------------------------------------------------------------------------


def test_areapicker_has_ocr_and_color_picker_modes_with_hints():
    picker = (ROOT / "modules" / "areapicker" / "Picker.qml").read_text(encoding="utf-8")
    for token in (
        'qsTr("Screenshot")',
        'qsTr("OCR (Copy Text)")',
        'qsTr("Color Picker (HEX)")',
        "horneroctl capture ocr",
        "tesseract",
        "grim",
        "horneroctl capture color",
        "hyprpicker",
        "tessdata",
    ):
        assert token in picker, token


def test_capture_pane_has_ocr_and_tessdata_section():
    pane = (ROOT / "modules" / "controlcenter" / "capture" / "CapturePane.qml").read_text(encoding="utf-8")
    assert 'title: qsTr("OCR & Language Packs")' in pane
    assert '["tesseract", "--list-langs"]' in pane
    assert '"capture", "ocr"' in pane
    assert "userTessdataDir" in pane


# ---------------------------------------------------------------------------
# 6. AudioPane PipeWire / EasyEffects 10-band EQ
# ---------------------------------------------------------------------------


def test_audio_pane_equalizer_presets_safety_studio_guard_and_spectrum_separation():
    pane = (ROOT / "modules" / "controlcenter" / "audio" / "AudioPane.qml").read_text(encoding="utf-8")
    profiles_js = (SERVICES / "profiles.js").read_text(encoding="utf-8")
    assert 'title: qsTr("Audio Equalizer (PipeWire DSP)")' in pane
    for freq in ("32Hz", "64Hz", "125Hz", "250Hz", "500Hz", "1kHz", "2kHz", "4kHz", "8kHz", "16kHz"):
        assert f'"{freq}"' in pane, freq
    for preset_id in ("flat", "warm", "vocal", "bass-boost", "studio-monitor", "late-night"):
        assert f'id: "{preset_id}"' in profiles_js, preset_id
    for preset_label in ("Flat", "Warm", "Vocal", "Bass Boost", "Studio Monitor", "Late Night"):
        assert f'label: "{preset_label}"' in profiles_js, preset_label
    assert "Profiles.AUDIO_EQ_PRESETS" in pane
    assert "Profiles.parseAudioEqStatus(" in pane
    assert "Studio Pro-Audio Bypass Guard" in pane
    assert "Experience.studio" in pane
    assert "Automatic preamp headroom" in pane
    assert "eqAutoPreampDb" in pane
    assert "eqBalance" in pane and "eqMono" in pane
    assert "Spectrum Visualizer" in pane
    assert '"audio", "eq"' in pane
    assert '"audio", "eq", "status"' in pane
    assert '"sh", "-c"' not in pane
    assert '"apply"' not in pane
    assert "pipewire-filter-chain" in pane
    assert "DSP backend unavailable" in pane
    assert "Restart PipeWire" in pane
