"""Extension store in Control Center (competitive gap #4).

services/extensionstore.js is executed under node (argv per verb, consent,
guidance per horneroctl error code, permission lines, honest cost,
screenshot sources). The service and pane are checked as static source
contracts in the repo style: one verb at a time, every verb behind a
two-step guard, no Apply button, no network image fetch, user controls
persisted in the shell config.
"""
import json
import re
import shutil
import subprocess
import zlib
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
JS = ROOT / "services" / "extensionstore.js"
STORE = (ROOT / "services" / "ExtensionStore.qml").read_text(encoding="utf-8")
PANE = (ROOT / "modules/controlcenter/extensions/ExtensionsPane.qml").read_text(encoding="utf-8")
CONFIG = (ROOT / "config" / "PluginsConfig.qml").read_text(encoding="utf-8")
SERIALIZER = (ROOT / "config" / "Config.qml").read_text(encoding="utf-8")
FACTORY = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
HOST = (ROOT / "modules/plugins/PluginHost.qml").read_text(encoding="utf-8")
SERVICE = (ROOT / "services/Plugins.qml").read_text(encoding="utf-8")
DOCS = (ROOT / "docs" / "PLUGINS.md").read_text(encoding="utf-8")
REV = "0123456789abcdef0123456789abcdef01234567"


def run_js(expr: str, data=None):
    node = shutil.which("node")
    if not node:
        pytest.skip("node is required to execute services/extensionstore.js")
    src = JS.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\nconst D=" + json.dumps(data or {}) + ";console.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True, text=True, check=True)
    return json.loads(proc.stdout)


# --- argv: the documented horneroctl verbs, nothing else ---------------

def test_catalogue_verbs_pin_the_displayed_revision():
    assert run_js(f'return commandFor("install", "hornero-pomodoro", "{REV}");') == [
        "horneroctl", "--json", "plugin", "catalog", "install", "hornero-pomodoro", "--revision", REV, "--yes"]
    assert run_js(f'return commandFor("update", "hornero-pomodoro", "{REV}");')[-3:] == ["--revision", REV, "--yes"]


def test_rollback_and_lifecycle_verbs_take_no_revision():
    assert run_js(f'return commandFor("rollback", "hornero-pomodoro", "{REV}");') == [
        "horneroctl", "--json", "plugin", "catalog", "rollback", "hornero-pomodoro", "--yes"]
    for verb in ("remove", "enable", "disable", "trust"):
        assert run_js(f'return commandFor("{verb}", "hornero-x", "{REV}");') == [
            "horneroctl", "--json", "plugin", verb, "hornero-x", "--yes"]


@pytest.mark.parametrize("verb,pid", [
    ("install-local", "hornero-x"), ("install", "Bad Id"), ("remove", "../x"),
    ("remove", "x-"), ("remove", ""), ("install", "a" * 49)])
def test_unknown_verbs_and_bad_ids_build_nothing(verb, pid):
    assert run_js(f"return commandFor({json.dumps(verb)}, {json.dumps(pid)}, '');") == []


def test_a_short_revision_is_never_passed():
    assert "--revision" not in run_js('return commandFor("install", "hornero-x", "abc");')


# --- envelopes and error codes -----------------------------------------

def test_envelope_parsing_uses_the_stable_error_code():
    env = run_js('return parseEnvelope(D.t, 1);', {"t": json.dumps({
        "command": "plugin catalog install", "ok": False,
        "message": "catalogue changed since it was displayed", "data": {"error": "catalogue-changed"}})})
    assert env == {"ok": False, "message": "catalogue changed since it was displayed",
                   "code": "catalogue-changed", "data": {"error": "catalogue-changed"}}
    assert "Refresh" in run_js('return guidance("catalogue-changed", false);')
    assert "Actualizalo" in run_js('return guidance("catalogue-changed", true);')


def test_garbage_or_nonzero_exit_is_a_failure():
    assert run_js('return parseEnvelope("not json", 0);')["code"] == "no-output"
    ok_but_failed = run_js('return parseEnvelope(D.t, 1);', {"t": json.dumps({"ok": True, "message": "x", "data": {}})})
    assert ok_but_failed["ok"] is False


def test_every_documented_code_has_guidance_in_both_languages():
    codes = ["catalogue-changed", "catalogue-unavailable", "hash-mismatch", "validation-failed",
             "already-installed", "not-installed", "locally-modified", "not-catalogue-source",
             "nothing-to-roll-back", "trust-required", "not-in-catalogue", "unsafe-path",
             "receipt-invalid", "payload-missing", "io-failed"]
    got = run_js("return D.c.map(c => [guidance(c, false), guidance(c, true)]);", {"c": codes})
    for code, (en, es) in zip(codes, got):
        assert en and es and en != es, code


# --- what a row says ----------------------------------------------------

def test_update_state_and_text():
    row = {"id": "x", "version": "2.0.0", "state": "installed", "installed_version": "1.0.0", "update_available": True}
    assert run_js("return rowState(D.r, null);", {"r": row}) == "update"
    assert run_js("return updateText(D.r, false);", {"r": row}) == "Update available: 1.0.0 → 2.0.0"
    assert run_js("return rowState(D.r, null);", {"r": {"state": "available"}}) == "available"
    assert run_js("return rowState(D.r, {});", {"r": {"state": "available"}}) == "installed"


def test_signer_text_is_specific():
    assert "HorneroOS/plugins" in run_js('return signerText({signer: "HorneroOS/plugins (official catalogue)"}, false);')
    assert "0807060504030201" in run_js('return signerText({signer: "author key 0807060504030201", trust: "signed"}, false);')
    assert "Nobody" in run_js('return signerText({trust: "untrusted"}, false);')
    assert "inválida" in run_js('return signerText({trust: "bad-signature"}, true);')


def test_permission_lines_prefer_curated_catalogue_text():
    entry = {"permissions": [{"kind": "program", "value": "gh", "en": "Runs gh.", "es": "Ejecuta gh."}],
             "capabilities": {"processCommands": ["gh"]}}
    assert run_js("return permissionLines(D.e, true);", {"e": entry}) == [{"kind": "program", "value": "gh", "text": "Ejecuta gh."}]
    derived = run_js("return permissionLines(D.e, false);", {"e": {"capabilities": {
        "processCommands": ["git"], "networkHosts": ["api.github.com"], "providers": ["system"],
        "settings": {"b": {}, "a": {}}}}})
    assert [l["kind"] for l in derived] == ["program", "network", "data", "settings"]
    assert derived[-1]["value"] == "a, b"
    assert run_js("return hasProgramsOrNetwork(D.e);", {"e": entry}) is True


def test_consent_text_states_what_each_verb_does():
    e = {"name": "Pomodoro"}
    install = run_js("return consentText('install', D.e, false);", {"e": e})
    assert "does not run them" in install and "no sandbox" in install
    assert "settings are kept" in run_js("return consentText('remove', D.e, false);", {"e": e})
    assert "sin sandbox" in run_js("return consentText('enable', D.e, true);", {"e": e})


# --- cost: measured or explicitly not measured --------------------------

def test_cost_uses_measured_provider_samples_and_splits_shared_leases():
    tele = {"system": {"leases": 2, "intervalMs": 2000, "samples": 10, "meanMs": 0.4},
            "time": {"leases": 3, "intervalMs": 0, "samples": 0, "meanMs": 0}}
    c = run_js("return costSummary(D.e, D.t);", {"e": {"loadMs": 42, "capabilities": {"providers": ["system", "time"]}}, "t": tele})
    assert c["loadMs"] == 42
    assert c["providers"][0]["corePercent"] == pytest.approx(0.4 / 2000 * 100 / 2)
    assert c["providers"][1]["measured"] is False
    assert c["memory"] is None
    text = run_js("return costText(D.e, D.t, false);", {"e": {"loadMs": 42, "capabilities": {"providers": ["system"]}}, "t": tele})
    assert "Load: 42 ms" in text and "shared by 2" in text
    assert "not measured per extension" in text


def test_cost_never_invents_numbers():
    c = run_js("return costSummary({}, {});")
    assert c == {"loadMs": None, "providers": [], "corePercent": None, "memory": None}
    assert "not measured" in run_js("return costText({}, {}, false);")


# --- screenshots: local verified files only ----------------------------

def test_screenshots_are_local_cached_files_never_urls():
    row = {"id": "x", "name": "X", "screenshot_files": [
        {"file": "/home/u/.cache/hornero/plugins/catalog-screenshots/ab.png", "alt": "X"},
        {"file": "https://evil.example/x.png"}, {"file": "/a/../b.png"}]}
    got = run_js("return screenshotSources(D.r, '/p', false);", {"r": row})
    assert got == [{"source": "file:///home/u/.cache/hornero/plugins/catalog-screenshots/ab.png", "alt": "X"}]
    packaged = {"id": "x", "marketplace": {"screenshots": [{"path": "previews/a.png"}, {"path": "../a.png"}]}}
    assert run_js("return screenshotSources(D.r, '/p', true);", {"r": packaged}) == [
        {"source": "file:///p/x/previews/a.png", "alt": "x"}]
    assert run_js("return screenshotSources(D.r, '/p', false);", {"r": packaged}) == []


def test_progress_line_names_real_steps_without_a_percentage():
    line = run_js("return progressText('install', 'Pomodoro', 3.7, false);")
    assert line.startswith("Installing Pomodoro…") and "verifying SHA-256" in line and line.endswith("3 s")
    assert "%" not in line


# --- service and pane contracts ----------------------------------------

def test_store_runs_one_verb_at_a_time_and_rereads_state():
    run = STORE.split("function run(", 1)[1].split("function progressText", 1)[0]
    assert "if (root.busy)\n            return false;" in run
    assert "root.catalogueRevision.length === 0" in run  # no unpinned install/update
    finished = STORE.split("id: jobProc", 1)[1]
    assert "Plugins.reload();" in finished and "root.refreshCatalogue();" in finished
    assert "StdioCollector" in STORE  # whole stdout, not line-split JSON


def test_every_mutating_verb_keeps_a_two_step_guard():
    for first, confirm in (("Install…", "Confirm install"), ("Update…", "Confirm update"),
                           ("Roll back…", "Confirm rollback"), ("Remove…", "Confirm remove"),
                           ("Enable…", "Confirm enable"), ("Trust…", "Confirm trust")):
        assert f'qsTr("{first}")' in PANE and f'qsTr("{confirm}")' in PANE, first
    # Runs only from the confirming click.
    for call in re.findall(r"root\.run(?:CatalogAction|Lifecycle)\(\"(\w+)\"", PANE):
        assert call in {"install", "update", "rollback", "remove", "enable", "disable", "trust"}
    assert 'qsTr("Apply' not in PANE


def test_consent_and_results_are_inline_on_the_card():
    assert PANE.count("Store.consentText(verb,") == 2
    assert PANE.count("root.outcomeText(") >= 4
    assert "StoreProgress {" in PANE and "Accessible.role: Accessible.StatusBar" in PANE
    assert "Store.signerText(row.entry, root.es)" in PANE and "Store.signerText(catRow.modelData, root.es)" in PANE
    assert "Store.costText(row.entry, Plugins.providerTelemetry, root.es)" in PANE
    assert "Store.changelog(catRow.modelData" in PANE and "Store.permissionLines(catRow.modelData" in PANE


def test_pane_never_fetches_images_or_runs_processes():
    assert "Process {" not in PANE
    assert "http" not in PANE.split("Store.screenshotSources", 1)[1].split("}", 1)[0]
    assert "AnimatedImage" not in PANE


def test_telemetry_is_only_sampled_while_the_pane_watches():
    assert "property int telemetryWatchers: 0" in SERVICE
    timer = HOST.split("running: Plugins.telemetryWatchers > 0", 1)[1][:300]
    assert "Plugins.providerTelemetry = root.providerTelemetry()" in timer
    assert "Plugins.telemetryWatchers += 1" in PANE
    assert "Plugins.telemetryWatchers = Math.max(0, Plugins.telemetryWatchers - 1)" in PANE


def test_store_preferences_are_persisted_validated_and_exposed():
    for key, default in (("storeRefreshOnOpen", True), ("storeShowCost", True), ("storeAutoUpdate", True), ("storeLanguage", "auto")):
        assert FACTORY["plugins"][key] == default
        assert f"{key}: plugins.{key}" in SERIALIZER
        assert f'setStoreOption("{key}"' in PANE
    assert 'readonly property var allowedStoreLanguages: ["auto", "en", "es"]' in CONFIG
    setter = CONFIG.split("function setStoreOption", 1)[1]
    assert "typeof value !== \"boolean\"" in setter and "allowedStoreLanguages.includes(value)" in setter
    assert "if (Config.plugins.storeRefreshOnOpen" in PANE
    # "auto" follows the shell UI language (docs/I18N.md), not a separate locale probe.
    assert 'Language.active.toLowerCase().startsWith("es")' in STORE
    assert "readonly property bool es: ExtensionStore.spanish" in PANE


def test_update_all_and_auto_update_contracts():
    # Pure JS filtering: only official installed entries with updates, excluding
    # user-removed, reauth-required, bad-signature, and third-party plugins.
    cat = [
        {"id": "hornero-tailscale", "name": "Tailscale", "state": "installed", "trust": "official", "update_available": True},
        {"id": "hornero-uptodate", "name": "Up", "state": "installed", "trust": "official", "update_available": False},
        {"id": "hornero-removed", "name": "Rem", "state": "installed", "trust": "official", "update_available": True, "local": {"user_decision": "removed"}},
        {"id": "hornero-reauth", "name": "Reauth", "state": "installed", "trust": "official", "update_available": True, "reauth_required": True},
        {"id": "third-party", "name": "Third", "state": "installed", "trust": "trusted", "update_available": True},
        {"id": "hornero-avail", "name": "Avail", "state": "available", "trust": "official", "update_available": False},
    ]
    inst = [
        {"id": "hornero-tailscale", "trust": "official"},
        {"id": "hornero-removed", "trust": "official", "user_decision": "removed"},
        {"id": "hornero-reauth", "trust": "official", "reauth_required": True},
        {"id": "third-party", "trust": "trusted"},
    ]
    got = run_js("return updatableEntries(D.c, D.i).map(e => e.id);", {"c": cat, "i": inst})
    assert got == ["hornero-tailscale"]

    # Consent text and batch progress text (no invented percentage).
    consent_en = run_js("return consentText('update-all', {count: 3}, false);")
    consent_es = run_js("return consentText('update-all', {count: 3}, true);")
    assert "3" in consent_en and "SHA-256" in consent_en and "roll back" in consent_en
    assert "3" in consent_es and "SHA-256" in consent_es and "revertir" in consent_es
    batch_line = run_js("return progressText('update', 'Tailscale', 4, false, 2, 3);")
    assert batch_line.startswith("(2/3) Updating Tailscale…") and "%" not in batch_line

    # Service queues sequentially, auto-updates only when storeAutoUpdate && !safeMode.
    assert "function runUpdateAll(" in STORE
    assert "autoUpdateStartTimer" in STORE and "autoUpdatePeriodicTimer" in STORE
    assert "Config.plugins.storeAutoUpdate && !Plugins.safeMode" in STORE
    assert 'qsTr("Update all…")' in PANE and 'qsTr("Confirm update all")' in PANE
    assert 'qsTr("Auto-update")' in PANE


def test_docs_describe_the_store():
    flat = " ".join(DOCS.split())
    for needle in ("Managing extensions from Control Center", "Confirm remove", "data.error",
                   "storeRefreshOnOpen", "storeAutoUpdate", "not measured per extension"):
        assert needle in flat, needle


def test_qml_list_likes_are_accepted():
    # Repeater modelData turns arrays into QVariantList, for which
    # Array.isArray is false; the pane showed no permissions, screenshots
    # or changelog until the store accepted list-likes (offscreen run).
    got = run_js("""
        const like = (a) => { const o = {length: a.length}; a.forEach((v, i) => o[i] = v); return o; };
        const e = {id: "x", name: "X",
            permissions: like([{kind: "program", value: "date", en: "Runs date.", es: "Ejecuta date."}]),
            screenshot_files: like([{file: "/c/a.png", alt: "A"}]),
            marketplace: {changelog: like([{version: "1.0.0", notes: "First."}])},
            capabilities: {providers: like(["time"])}};
        return [permissionLines(e, false).length, screenshotSources(e, "/p", false).length,
                changelog(e, 5).length, costSummary(e, {}).providers.length];""")
    assert got == [1, 1, 1, 1]


def test_composition_parsing_and_multi_root_store_helpers():
    payload = json.dumps({
        "ok": True,
        "message": "ok",
        "data": {
            "edition": "desktop",
            "edition_source": "default",
            "graphical": "true",
            "base_profile": "base-graphical",
            "edition_profiles": "[]",
            "optional_capabilities": json.dumps(["developer", "optional"]),
            "profiles": json.dumps([{"id": "base-graphical", "title": "Base", "entry_count": 25}]),
            "plugins": json.dumps([{
                "id": "hornero-calendar",
                "profile": "base-graphical",
                "mode_affinity": ["signal"],
                "hardware_predicate": "",
                "welcome_bundle": "instrument-deck",
                "installed": True,
                "enabled": False,
                "user_decision": "unset",
                "scope": "system",
                "reauth_required": False,
            }]),
            "source": "/usr/share/hornero/plugins/extensions-composition.yaml",
        },
    })
    comp = run_js("return parseComposition(D.p, 0);", {"p": payload})
    assert comp["ok"] is True
    assert comp["edition"] == "desktop"
    assert comp["graphical"] is True
    assert comp["baseProfile"] == "base-graphical"
    assert comp["optionalCapabilities"] == ["developer", "optional"]
    assert comp["profiles"][0]["id"] == "base-graphical"
    assert comp["plugins"][0]["welcome_bundle"] == "instrument-deck"
    assert comp["plugins"][0]["mode_affinity"] == ["signal"]

    # System-bundled plugin marked user_decision=removed must show as available, not installed.
    removed = {"id": "hornero-calendar", "state": "installed", "local": {"user_decision": "removed", "scope": "system"}}
    assert run_js("return rowState(D.r, {id: 'hornero-calendar', installed: true, user_decision: 'removed'});", {"r": removed}) == "available"
    assert run_js("return entryStatus(D.r, {id: 'hornero-calendar', user_decision: 'removed'});", {"r": removed}) == "removed"
    assert run_js("return entryStatus({id: 'x', trust: 'official'}, {reauth_required: true});") == "reauth-required"
    assert run_js("return entryStatus({id: 'x', trust: 'bad-signature'}, {});") == "bad-signature"

    loc = run_js("return localMetadata(D.r);", {"r": {
        "id": "hornero-calendar",
        "local": {
            "installed_version": "1.2.0",
            "enabled": False,
            "update_available": True,
            "source": "bundled",
            "user_decision": "enabled",
            "scope": "system",
            "reauth_required": True,
        },
    }})
    assert loc == {
        "installedVersion": "1.2.0",
        "enabled": False,
        "updateAvailable": True,
        "source": "bundled",
        "userDecision": "enabled",
        "scope": "system",
        "reauthRequired": True,
    }

    # Multi-root screenshots: resolver fn, direct payload path, installed.path, and confinement.
    packaged = {"id": "hornero-calendar", "marketplace": {"screenshots": [{"path": "previews/a.png"}]}}
    assert run_js("return screenshotSources(D.r, id => '/usr/share/hornero/plugins/store/' + id, {id: 'hornero-calendar'});", {"r": packaged}) == [
        {"source": "file:///usr/share/hornero/plugins/store/hornero-calendar/previews/a.png", "alt": "hornero-calendar"}
    ]
    assert run_js("return screenshotSources(D.r, '/usr/share/hornero/plugins/store/hornero-calendar', true);", {"r": packaged}) == [
        {"source": "file:///usr/share/hornero/plugins/store/hornero-calendar/previews/a.png", "alt": "hornero-calendar"}
    ]
    assert run_js("return screenshotSources(D.r, '/user/plugins', {id: 'hornero-calendar', path: '/usr/share/hornero/plugins/store/hornero-calendar'});", {"r": packaged}) == [
        {"source": "file:///usr/share/hornero/plugins/store/hornero-calendar/previews/a.png", "alt": "hornero-calendar"}
    ]
    assert run_js("return screenshotSources(D.r, '/user/plugins', {id: 'hornero-calendar', path: '/evil/../etc/hornero-calendar'});", {"r": packaged}) == [
        {"source": "file:///user/plugins/hornero-calendar/previews/a.png", "alt": "hornero-calendar"}
    ]
    assert run_js("return screenshotSources(D.r, '/user/plugins', {id: 'hornero-calendar', user_decision: 'removed'});", {"r": packaged}) == []

    # ExtensionStore.qml wires compositionProc + offline catalog fields.
    assert '"horneroctl", "--json", "plugin", "composition"' in STORE
    assert "property string catalogueSource:" in STORE
    assert "property bool catalogueOffline:" in STORE
    assert "property var compositionProfiles:" in STORE
    assert "property var compositionPlugins:" in STORE


def test_screenshot_sources_strict_confinement_and_path_validation():
    plugins_dir = "/home/user/.local/share/quickshell/plugins"
    entry = {"id": "foo", "name": "Foo", "marketplace": {"screenshots": [{"path": "assets/shot.png", "alt": "Shot"}]}}

    # Outside arbitrary path and non-canonical /./ segment must fall back to pluginsDir/id.
    for bad_path in (
        "/tmp/evil/foo",
        "/usr/share/hornero/plugins/store/./foo",
        "/usr/share/hornero/plugins/store/../store/foo",
        "/usr/share/hornero/plugins/store//foo",
        "/usr/share/hornero/plugins/store/foo/",
        "/usr/share/hornero/plugins/store\\foo",
        "/usr/share/hornero/plugins/store/foo\n",
        "/usr/share/hornero/plugins/store/foo\x00",
    ):
        got = run_js(
            "return screenshotSources(D.e, D.dir, D.inst);",
            {"e": entry, "dir": plugins_dir, "inst": {"installed": True, "path": bad_path}},
        )
        assert got == [{"source": f"file://{plugins_dir}/foo/assets/shot.png", "alt": "Shot"}], bad_path

    # Canonical allowed system roots (default and custom) are accepted.
    for ok_sys in (
        "/usr/share/hornero/plugins/store/foo",
        "/usr/local/share/hornero/plugins/store/foo",
    ):
        got = run_js(
            "return screenshotSources(D.e, D.dir, D.inst);",
            {"e": entry, "dir": plugins_dir, "inst": {"installed": True, "path": ok_sys}},
        )
        assert got == [{"source": f"file://{ok_sys}/assets/shot.png", "alt": "Shot"}], ok_sys

    custom_got = run_js(
        "return screenshotSources(D.e, D.dir, D.inst, ['/opt/hornero/plugins']);",
        {"e": entry, "dir": plugins_dir, "inst": {"installed": True, "path": "/opt/hornero/plugins/store/foo"}},
    )
    assert custom_got == [{"source": "file:///opt/hornero/plugins/store/foo/assets/shot.png", "alt": "Shot"}]

    # A plugin named "plugins" must never confuse pluginsDir basename with a payload path.
    plugins_named = {"id": "plugins", "name": "Plugins", "marketplace": {"screenshots": [{"path": "assets/shot.png", "alt": "Shot"}]}}
    assert run_js(
        "return screenshotSources(D.e, D.dir, {installed: true});",
        {"e": plugins_named, "dir": plugins_dir},
    ) == [{"source": f"file://{plugins_dir}/plugins/assets/shot.png", "alt": "Shot"}]
    assert run_js(
        "return screenshotSources(D.e, '/usr/share/hornero/plugins/store/plugins', true);",
        {"e": plugins_named},
    ) == [{"source": "file:///usr/share/hornero/plugins/store/plugins/assets/shot.png", "alt": "Shot"}]

    # Unsafe marketplace.screenshots[].path values must be rejected; safe raster images (case-insensitive) kept.
    bad_rel_paths = [
        "assets\\evil.png",
        "assets//evil.png",
        "assets/evil.png\n",
        "assets/evil.png\x00",
        "assets/./shot.png",
        "./shot.png",
        "../shot.png",
        "/abs.png",
        "assets/shot.png/",
        "assets/evil.svg",
        "assets/evil.qml",
        "assets/evil.gif",
        ".png",
        "",
    ]
    good_rel_paths = ["assets/a.png", "assets/b.JPG", "assets/c.jpeg", "assets/d.webp"]
    shots_entry = {
        "id": "foo",
        "name": "Foo",
        "marketplace": {"screenshots": [{"path": p, "alt": p} for p in bad_rel_paths + good_rel_paths]},
    }
    rel_got = run_js(
        "return screenshotSources(D.e, D.dir, {installed: true});",
        {"e": shots_entry, "dir": plugins_dir},
    )
    assert rel_got == [
        {"source": f"file://{plugins_dir}/foo/{p}", "alt": p} for p in good_rel_paths
    ]

    # Unsafe screenshot_files[].file values must be rejected; canonical raster files kept.
    bad_files = [
        "/tmp/cache//evil.png",
        "/tmp/cache\\evil.png",
        "/tmp/cache/evil.png\n",
        "/tmp/cache/evil.png\x00",
        "/tmp/cache/./evil.png",
        "/tmp/cache/../evil.png",
        "/tmp/cache/evil.svg",
        "/tmp/cache/evil.qml",
        "relative/evil.png",
        "/tmp/cache/evil.png/",
        "/tmp/cache/.png",
        "",
    ]
    good_files = [
        "/tmp/cache/ok.png",
        "/tmp/cache/ok.PNG",
        "/tmp/cache/ok.jpg",
        "/tmp/cache/ok.jpeg",
        "/tmp/cache/ok.webp",
    ]
    files_entry = {
        "id": "foo",
        "name": "Foo",
        "screenshot_files": [{"file": f, "alt": f} for f in bad_files + good_files],
    }
    files_got = run_js("return screenshotSources(D.e, D.dir, false);", {"e": files_entry, "dir": plugins_dir})
    assert files_got == [{"source": f"file://{f}", "alt": f} for f in good_files]

    # URL percent-decoding traversal (%2e%2e / %2f) and fragment/query extension
    # bypasses (#.png / ?.png) plus whitespace in relative paths must be rejected
    # across both marketplace.screenshots[].path and screenshot_files[].file, and
    # across pluginsDir / installed.path / plugin id.
    url_bad_rel_paths = [
        "%2e%2e/%2e%2e/outside.png",
        "assets/..%2f..%2foutside.png",
        "assets/evil.svg#.png",
        "assets/evil.svg?.png",
        "assets/shot.png#frag",
        "assets/shot.png?q=1",
    ]
    assert run_js(
        "return screenshotSources(D.e, D.dir, {installed: true});",
        {
            "e": {"id": "foo", "name": "Foo", "marketplace": {"screenshots": [{"path": p} for p in url_bad_rel_paths]}},
            "dir": plugins_dir,
        },
    ) == []

    url_bad_files = [
        f"{plugins_dir}/foo/%2e%2e/%2e%2e/outside.png",
        f"{plugins_dir}/foo/assets/..%2f..%2foutside.png",
        f"{plugins_dir}/foo/assets/evil.svg#.png",
        f"{plugins_dir}/foo/assets/evil.svg?.png",
        "/tmp/cache/evil.png#frag",
        "/tmp/cache/evil.png?v=1",
    ]
    assert run_js(
        "return screenshotSources(D.e, D.dir, false);",
        {"e": {"id": "foo", "name": "Foo", "screenshot_files": [{"file": f} for f in url_bad_files]}, "dir": plugins_dir},
    ) == []

    # URL metacharacters in pluginsDir, installed.path, or plugin id must also be rejected.
    assert run_js(
        "return screenshotSources(D.e, D.dir, {installed: true});",
        {"e": entry, "dir": "/tmp/%2e%2e/plugins"},
    ) == []
    assert run_js(
        "return screenshotSources(D.e, D.dir, {installed: true});",
        {"e": entry, "dir": "/tmp/my plugins"},
    ) == [{"source": "file:///tmp/my%20plugins/foo/assets/shot.png", "alt": "Shot"}]
    assert run_js(
        "return screenshotSources(D.e, D.dir, {installed: true, path: '/usr/share/hornero/plugins/store/foo#bar'});",
        {"e": entry, "dir": plugins_dir},
    ) == [{"source": f"file://{plugins_dir}/foo/assets/shot.png", "alt": "Shot"}]
    for bad_id in ("%2e%2e", "foo#bar", "foo?bar", "foo bar"):
        assert run_js(
            "return screenshotSources(D.e, D.dir, {installed: true});",
            {"e": {"id": bad_id, "marketplace": {"screenshots": [{"path": "assets/shot.png"}]}}, "dir": plugins_dir},
        ) == []


def test_screenshot_sources_resolver_and_map_confinement():
    entry = {"id": "foo", "name": "Foo", "marketplace": {"screenshots": [{"path": "assets/shot.png", "alt": "Shot"}]}}
    user_root = "/home/user/.local/share/hornero/plugins"

    # Unconfined function/map outputs must be rejected (returning [], no unsafe fallback).
    assert run_js("return screenshotSources(D.e, () => '/etc', {installed: true});", {"e": entry}) == []
    assert run_js("return screenshotSources(D.e, id => '/tmp/evil/' + id, {installed: true});", {"e": entry}) == []
    assert run_js("return screenshotSources(D.e, id => '/usr/share/hornero/plugins/store/bar', {installed: true});", {"e": entry}) == []
    assert run_js("return screenshotSources(D.e, {'foo': '/tmp/evil/foo'}, {installed: true});", {"e": entry}) == []
    assert run_js("return screenshotSources(D.e, {'foo': '/usr/share/hornero/plugins/store/bar'}, {installed: true});", {"e": entry}) == []
    assert run_js("return screenshotSources(D.e, {'foo': '/usr/share/hornero/plugins/store/foo#frag'}, {installed: true});", {"e": entry}) == []
    assert run_js(
        "return screenshotSources({id: 'toString', marketplace: {screenshots: [{path: 'assets/shot.png'}]}}, {}, {installed: true});"
    ) == []

    # Canonical system store paths succeed for both resolver fn and map.
    assert run_js(
        "return screenshotSources(D.e, id => '/usr/share/hornero/plugins/store/' + id, {installed: true});",
        {"e": entry},
    ) == [{"source": "file:///usr/share/hornero/plugins/store/foo/assets/shot.png", "alt": "Shot"}]
    assert run_js(
        "return screenshotSources(D.e, {'foo': '/usr/share/hornero/plugins/store/foo'}, {installed: true});",
        {"e": entry},
    ) == [{"source": "file:///usr/share/hornero/plugins/store/foo/assets/shot.png", "alt": "Shot"}]

    # Explicit userRoot (5th arg or 4th options object) allows confined user payload paths and still blocks outside paths.
    assert run_js(
        "return screenshotSources(D.e, id => D.ur + '/' + id, {installed: true}, undefined, D.ur);",
        {"e": entry, "ur": user_root},
    ) == [{"source": f"file://{user_root}/foo/assets/shot.png", "alt": "Shot"}]
    assert run_js(
        "return screenshotSources(D.e, {'foo': D.ur + '/foo'}, {installed: true}, {userRoot: D.ur});",
        {"e": entry, "ur": user_root},
    ) == [{"source": f"file://{user_root}/foo/assets/shot.png", "alt": "Shot"}]
    assert run_js(
        "return screenshotSources(D.e, {'foo': '/tmp/evil/foo'}, {installed: true}, {userRoot: D.ur});",
        {"e": entry, "ur": user_root},
    ) == []
    assert run_js(
        "return screenshotSources(D.e, {'foo': '/opt/custom/plugins/store/foo'}, {installed: true}, {systemRoots: ['/opt/custom/plugins'], userRoot: D.ur});",
        {"e": entry, "ur": user_root},
    ) == [{"source": "file:///opt/custom/plugins/store/foo/assets/shot.png", "alt": "Shot"}]
    # Fail-closed when systemRoots is explicitly [] and no userRoot is provided.
    assert run_js(
        "return screenshotSources(D.e, {'foo': '/usr/share/hornero/plugins/store/foo'}, {installed: true}, []);",
        {"e": entry},
    ) == []


def test_screenshot_sources_qt_image_blocks_url_bypass_offscreen(tmp_path):
    """Execute real extensionstore.js inside offscreen Qt6 qmltestrunner with an
    Image element and real outside.png / evil.svg files on disk to verify URL
    percent-decoding and fragment/query bypasses yield zero loadable sources."""
    from tests.pluginkit_harness import qmltestrunner

    runner = qmltestrunner()
    if runner is None:
        pytest.skip("NOT RUN (offscreen): Qt6 qmltestrunner not available")

    def _chunk(tag: bytes, data: bytes) -> bytes:
        return len(data).to_bytes(4, "big") + tag + data + zlib.crc32(tag + data).to_bytes(4, "big")

    png = (
        b"\x89PNG\r\n\x1a\n"
        + _chunk(b"IHDR", (1).to_bytes(4, "big") + (1).to_bytes(4, "big") + bytes([8, 6, 0, 0, 0]))
        + _chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00\xff"))
        + _chunk(b"IEND", b"")
    )
    svg = b'<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16"/></svg>'

    outside_png = tmp_path / "outside.png"
    outside_png.write_bytes(png)
    plugins_root = tmp_path / "plugins"
    assets_dir = plugins_root / "foo" / "assets"
    assets_dir.mkdir(parents=True)
    (assets_dir / "shot.png").write_bytes(png)
    (assets_dir / "evil.svg").write_bytes(svg)

    shutil.copy(JS, tmp_path / "extensionstore.js")
    test_qml = tmp_path / "tst_screenshot_urls.qml"
    test_qml.write_text(
        "import QtQuick\n"
        "import QtTest\n"
        'import "extensionstore.js" as Store\n'
        "Item {\n"
        "    Image { id: img; asynchronous: false }\n"
        "    TestCase {\n"
        "        name: 'ExtensionStoreScreenshotUrlSecurity'\n"
        "        function test_blocks_percent_fragment_query_and_loads_valid() {\n"
        f"            const pluginsDir = {json.dumps(str(plugins_root))};\n"
        "            const maliciousRel = {\n"
        "                id: 'foo',\n"
        "                marketplace: {\n"
        "                    screenshots: [\n"
        "                        { path: '%2e%2e/%2e%2e/outside.png', alt: 'pct' },\n"
        "                        { path: 'assets/..%2f..%2foutside.png', alt: 'pctslash' },\n"
        "                        { path: 'assets/evil.svg#.png', alt: 'hash' },\n"
        "                        { path: 'assets/evil.svg?.png', alt: 'query' }\n"
        "                    ]\n"
        "                }\n"
        "            };\n"
        "            compare(Store.screenshotSources(maliciousRel, pluginsDir, { installed: true }).length, 0);\n"
        "            const maliciousFiles = {\n"
        "                id: 'foo',\n"
        "                screenshot_files: [\n"
        "                    { file: pluginsDir + '/foo/%2e%2e/%2e%2e/outside.png' },\n"
        "                    { file: pluginsDir + '/foo/assets/evil.svg#.png' },\n"
        "                    { file: pluginsDir + '/foo/assets/evil.svg?.png' }\n"
        "                ]\n"
        "            };\n"
        "            compare(Store.screenshotSources(maliciousFiles, pluginsDir, false).length, 0);\n"
        "            const validEntry = { id: 'foo', marketplace: { screenshots: [{ path: 'assets/shot.png', alt: 'ok' }] } };\n"
        "            const sources = Store.screenshotSources(validEntry, pluginsDir, { installed: true });\n"
        "            compare(sources.length, 1);\n"
        "            img.source = sources[0].source;\n"
        "            compare(img.status, Image.Ready);\n"
        "        }\n"
        "    }\n"
        "}\n",
        encoding="utf-8",
    )
    res = subprocess.run(
        [str(runner), "-input", str(test_qml), "-o", "-,txt"],
        capture_output=True, text=True, timeout=60,
        env={"QT_QPA_PLATFORM": "offscreen", "PATH": "/usr/bin"},
    )
    out = res.stdout + res.stderr
    assert "ExtensionStoreScreenshotUrlSecurity" in out, out
    assert ", 0 failed" in out, out
    assert res.returncode == 0, out

