"""Local Calendar CRUD (`CalendarEvents.qml` + `calendarevents.js` + `Calendar.qml`) tests.

Verifies adding, editing/updating, and deleting local ICS events while
protecting external/synced read-only events from edit/delete mutations.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs

NODE = shutil.which("node")
requires_node = pytest.mark.skipif(not NODE, reason="node is not installed")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_js(script: str) -> dict:
    src = _read("services/calendarevents.js")
    body = re.sub(r"^\s*\.pragma\s+library\s*\n", "", src, count=1)
    driver = f"{body}\n{script}\n"
    proc = subprocess.run([NODE, "-e", driver], capture_output=True, text=True, check=True)
    return json.loads(proc.stdout)


def test_calendar_edit_delete_static_contracts():
    svc = _read("services/CalendarEvents.qml")
    for sym in (
        "function isLocalEvent(",
        "function updateLocalEvent(",
        "function editLocalEvent(",
        "function deleteLocalEvent(",
        "function removeLocalEvent(",
    ):
        assert sym in svc, f"{sym} missing from CalendarEvents.qml"

    cal = _read("modules/dashboard/dash/Calendar.qml")
    for sym in (
        "property string editingUid:",
        "property string confirmDeleteUid:",
        "function startEditEvent(",
        "function requestDeleteEvent(",
        "function confirmDeleteEvent(",
        "CalendarEvents.isLocalEvent(evCard.modelData)",
        'icon: "edit"',
        'icon: "trash"',
    ):
        assert sym in cal, f"{sym} missing from Calendar.qml"


@requires_node
def test_calendarevents_js_update_and_delete_preserve_siblings_and_readonly():
    out = _run_js(
        """
const day1Start = new Date(2026, 11, 10, 0, 0, 0, 0).getTime();
const day1End = day1Start + 86400000;
const day2Start = new Date(2026, 11, 11, 14, 0, 0, 0).getTime();
const day2End = day2Start + 3600000;

let ics = appendLocalEvent("", {
    uid: "local-mardel-1",
    title: "Viaje a Mardel!",
    startMs: day1Start,
    endMs: day1End,
    allDay: true,
    location: "Mardel",
    reminderMinutes: 15
});
ics = appendLocalEvent(ics, {
    uid: "local-dentist-2",
    title: "Dentist",
    startMs: day2Start,
    endMs: day2End,
    allDay: false,
    location: "Caballito",
    reminderMinutes: 15
});

const parsedInitial = parseIcs(ics, { id: "local", name: "Local" }, day1Start - 86400000, day2End + 86400000);
const extParsed = parseIcs(ics, { id: "dir:work", name: "Work" }, day1Start - 86400000, day2End + 86400000);

const updatedIcs = updateLocalEvent(ics, "local-mardel-1", {
    title: "Viaje a Mar del Plata!",
    startMs: day1Start,
    endMs: day1End,
    allDay: true,
    location: "Costa Atlántica",
    reminderMinutes: 15
});
const parsedUpdated = parseIcs(updatedIcs, { id: "local", name: "Local" }, day1Start - 86400000, day2End + 86400000);

const missingUpdate = updateLocalEvent(updatedIcs, "nonexistent-uid", {
    title: "Nope",
    startMs: day1Start,
    endMs: day1End,
    allDay: true
});

const deletedIcs = deleteLocalEvent(updatedIcs, "local-mardel-1");
const parsedDeleted = parseIcs(deletedIcs, { id: "local", name: "Local" }, day1Start - 86400000, day2End + 86400000);
const missingDelete = deleteLocalEvent(deletedIcs, "local-mardel-1");

console.log(JSON.stringify({
    initialCount: parsedInitial.events.length,
    localEditable: isLocalEvent(parsedInitial.events[0]),
    externalEditable: isLocalEvent(extParsed.events[0]),
    updatedCount: parsedUpdated.events.length,
    updatedTitle: parsedUpdated.events[0].title,
    updatedLocation: parsedUpdated.events[0].location,
    updatedUid: parsedUpdated.events[0].uid,
    siblingAfterUpdate: parsedUpdated.events[1].title,
    missingUpdateNull: missingUpdate === null,
    deletedCount: parsedDeleted.events.length,
    remainingTitle: parsedDeleted.events[0].title,
    missingDeleteNull: missingDelete === null
}));
"""
    )
    assert out["initialCount"] == 2, out
    assert out["localEditable"] is True, out
    assert out["externalEditable"] is False, out
    assert out["updatedCount"] == 2, out
    assert out["updatedTitle"] == "Viaje a Mar del Plata!", out
    assert out["updatedLocation"] == "Costa Atlántica", out
    assert out["updatedUid"] == "local-mardel-1", out
    assert out["siblingAfterUpdate"] == "Dentist", out
    assert out["missingUpdateNull"] is True, out
    assert out["deletedCount"] == 1, out
    assert out["remainingTitle"] == "Dentist", out
    assert out["missingDeleteNull"] is True, out


@requires_qs
def test_dashboard_calendar_local_edit_and_delete_flow(tmp_path):
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.dashboard.dash as Dash

ShellRoot {
    id: shell

    property var report: ({})

    QtObject {
        id: calState
        property date currentDate: new Date(2026, 11, 10, 12, 0, 0)
    }

    Window {
        width: 480
        height: 640
        visible: true

        Dash.Calendar {
            id: cal
            anchors.fill: parent
            state: calState
            showAgenda: true
            selectedDate: calState.currentDate
        }
    }

    Timer {
        interval: 260
        running: true
        onTriggered: {
            try {
                function findTextField(item, placeholder) {
                    if (!item)
                        return null;
                    if (item.placeholderText !== undefined && item.text !== undefined && String(item.accessibleName || item.Accessible?.name || "").indexOf(placeholder) !== -1)
                        return item;
                    const kids = item.children || [];
                    for (let i = 0; i < kids.length; i++) {
                        const hit = findTextField(kids[i], placeholder);
                        if (hit)
                            return hit;
                    }
                    return null;
                }

                // 1. Add a local all-day event via CalendarEvents
                const startMs = new Date(2026, 11, 10, 0, 0, 0, 0).getTime();
                const added = CalendarEvents.addLocalEvent({
                    uid: "local-ui-mardel",
                    title: "Viaje a Mardel!",
                    startMs: startMs,
                    endMs: startMs + 86400000,
                    allDay: true,
                    location: "Mardel",
                    reminderMinutes: 15
                });
                const countAfterAdd = cal.selectedDayEvents.length;
                const ev0 = cal.selectedDayEvents[0];

                // 2. Open edit form for the local event and update title + location
                cal.startEditEvent(ev0);
                const editingUidBeforeSave = cal.editingUid;
                const titleField = findTextField(cal, "Event title");
                const locField = findTextField(cal, "Event location");
                if (titleField)
                    titleField.text = "Viaje a Mar del Plata";
                if (locField)
                    locField.text = "Playa Grande";
                cal.submitQuickAdd();

                const countAfterEdit = cal.selectedDayEvents.length;
                const editedEv = cal.selectedDayEvents[0];

                // 3. External/non-local events are never editable or deletable
                const externalRejectEdit = CalendarEvents.editLocalEvent("external-sync-uid", {
                    title: "Hacked",
                    startMs: startMs,
                    endMs: startMs + 86400000,
                    allDay: true
                });
                const externalRejectDelete = CalendarEvents.removeLocalEvent("external-sync-uid");
                const externalFlag = CalendarEvents.isLocalEvent({
                    uid: "external-sync-uid",
                    calendarId: "dir:work"
                });

                // 4. Confirm inline delete of the local event
                cal.requestDeleteEvent(editedEv);
                const confirmUid = cal.confirmDeleteUid;
                cal.confirmDeleteEvent(editedEv.uid);
                const countAfterDelete = cal.selectedDayEvents.length;

                shell.report = {
                    added: added,
                    countAfterAdd: countAfterAdd,
                    editingUidBeforeSave: editingUidBeforeSave,
                    countAfterEdit: countAfterEdit,
                    editedTitle: editedEv ? editedEv.title : "",
                    editedLocation: editedEv ? editedEv.location : "",
                    editedUid: editedEv ? editedEv.uid : "",
                    externalRejectEdit: externalRejectEdit,
                    externalRejectDelete: externalRejectDelete,
                    externalFlag: externalFlag,
                    confirmUid: confirmUid,
                    countAfterDelete: countAfterDelete
                };
                console.log("CAL_CRUD_PROBE " + JSON.stringify(shell.report));
            } finally {
                Qt.quit();
            }
        }
    }
}
"""
    (root / "shell.qml").write_text(shell_qml, encoding="utf-8")

    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as xdg_raw:
        xdg = Path(xdg_raw)
        for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
            (xdg / sub).mkdir(parents=True)
        (xdg / "rt").chmod(0o700)
        (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

        qml_paths = []
        build_qml = ROOT / "build" / "qml"
        if build_qml.is_dir():
            qml_paths.append(str(build_qml))
        qml_paths.append(str(root / "plugin" / "qml"))
        if os.environ.get("HORNERO_PLUGIN_QML"):
            qml_paths.append(os.environ["HORNERO_PLUGIN_QML"])

        env = {
            "PATH": os.environ["PATH"],
            "XDG_CONFIG_HOME": str(xdg / "config"),
            "XDG_STATE_HOME": str(xdg / "state"),
            "XDG_DATA_HOME": str(xdg / "data"),
            "XDG_CACHE_HOME": str(xdg / "cache"),
            "XDG_RUNTIME_DIR": str(xdg / "rt"),
            "HOME": str(xdg / "home"),
            "QML2_IMPORT_PATH": os.pathsep.join(qml_paths),
            "QT_QPA_PLATFORM": "offscreen",
            "LIBGL_ALWAYS_SOFTWARE": "1",
        }
        proc = subprocess.run(
            ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
            capture_output=True,
            text=True,
            timeout=30,
            env=env,
            cwd=tmp_path,
        )
    shutil.rmtree(root, ignore_errors=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in log.splitlines() if "CAL_CRUD_PROBE " in ln]
    assert lines, f"probe never reported CAL_CRUD_PROBE:\n{log[-3000:]}"
    rep = json.loads(lines[-1].split("CAL_CRUD_PROBE ", 1)[1])

    assert rep["added"] is True, rep
    assert rep["countAfterAdd"] == 1, rep
    assert rep["editingUidBeforeSave"] == "local-ui-mardel", rep
    assert rep["countAfterEdit"] == 1, rep
    assert rep["editedTitle"] == "Viaje a Mar del Plata", rep
    assert rep["editedLocation"] == "Playa Grande", rep
    assert rep["editedUid"] == "local-ui-mardel", rep
    assert rep["externalRejectEdit"] is False, rep
    assert rep["externalRejectDelete"] is False, rep
    assert rep["externalFlag"] is False, rep
    assert rep["confirmUid"] == "local-ui-mardel", rep
    assert rep["countAfterDelete"] == 0, rep
