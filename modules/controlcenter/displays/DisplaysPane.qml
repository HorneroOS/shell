pragma ComponentBehavior: Bound

import "."
import ".."
import "../components"
import "displays_helpers.js" as DisplaysHelpers
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.motion
import Quickshell
import qs.modules.instruments as Instruments
import qs.components.containers
import qs.config
import qs.services
import qs.utils
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Displays: real monitor inventory, interactive accessible
// visual monitor map with selection/drag/keyboard-nudge/snap positioning,
// per-output mode/scale/orientation/VRR/HDR adjustments (Hyprland & Niri),
// primary output & profile persistence via horneroctl, and Safe Apply with
// a 15-second countdown, atomic pending-rollback sentinel + detached watchdog.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    property var monitors: []
    property var hyprMonitors: []
    property string selectedOutputName: ""
    property string primaryOutputName: ""
    property string _selectedModeResKey: ""
    property var _niriVrrModeMap: ({})
    property var _hyprVrrModeMap: ({})
    property string statusText: qsTr("Reading displays…")
    property string actionText: ""
    property real brightness: 50
    property string brightnessText: qsTr("Reading brightness…")
    property bool brightnessAvailable: false
    property string layoutCurrent: ""
    property string compositorText: ""
    property var animProfiles: []
    property string animCurrent: ""

    // Safe Apply 15-second confirmation, atomic sentinel & detached watchdog state
    property bool safetyActive: false
    property int countdownSeconds: 15
    property var _safetySnapshot: []
    property string _safetyLabel: ""
    property string _safetyBackend: ""
    property string _safetyRollbackId: ""
    property var recoveryPending: null
    property var _pendingMutationQueue: null

    readonly property string pendingRollbackDir: `${Paths.state}/displays`
    readonly property string pendingRollbackPath: `${pendingRollbackDir}/pending-rollback.json`

    function _niriOutputSummary(name: string, no: var, screenObj: var, meta: var, idx: int): var {
        const modes = Array.isArray(no?.modes) ? no.modes : [];
        const availableModes = modes.map(DisplaysHelpers.formatNiriMode).filter(s => s.length > 0);
        const curIdx = Number(no?.current_mode);
        const curMode = (Number.isInteger(curIdx) && curIdx >= 0 && curIdx < modes.length) ? modes[curIdx] : null;
        const exactMode = curMode ? DisplaysHelpers.formatNiriMode(curMode) : "";
        const disabled = no ? (!no.logical || no.current_mode === null || no.current_mode === undefined) : false;
        const rawW = curMode?.width ?? no?.logical?.width ?? screenObj?.width ?? 1920;
        const rawH = curMode?.height ?? no?.logical?.height ?? screenObj?.height ?? 1080;
        let hz = meta ? meta.hz : NaN;
        if (isNaN(hz) && curMode?.refresh_rate) {
            const r = Number(curMode.refresh_rate);
            hz = r > 1000 ? r / 1000 : r;
        }
        const scale = meta && !isNaN(meta.scale) ? meta.scale : (Number(no?.logical?.scale) > 0 ? Number(no.logical.scale) : 1);
        const transform = no?.logical?.transform !== undefined
            ? DisplaysHelpers.niriTransformToInt(no.logical.transform)
            : 0;
        const vrrSupported = !!(no?.vrr_supported);
        const vrrEnabled = !!(no?.vrr_enabled);
        const trackedVrr = root._niriVrrModeMap[name];
        const vrrMode = trackedVrr !== undefined ? trackedVrr : (no?.vrr_on_demand ? "on-demand" : (vrrEnabled ? "on" : "off"));
        const hdrSupported = !!(no?.hdr_supported);
        const hdr = !!(no?.hdr_enabled);
        const modelStr = screenObj?.model || [no?.make ?? "", no?.model ?? ""].filter(s => s.length > 0).join(" ");
        const x = screenObj ? screenObj.x : Number(no?.logical?.x ?? 0);
        const y = screenObj ? screenObj.y : Number(no?.logical?.y ?? 0);
        const logical = DisplaysHelpers.logicalDimensions(rawW, rawH, scale, transform);
        return {
            "name": name,
            "model": modelStr,
            "width": Number(rawW),
            "height": Number(rawH),
            "logicalWidth": logical.width,
            "logicalHeight": logical.height,
            "x": Number(x),
            "y": Number(y),
            "hz": hz,
            "exactMode": exactMode,
            "scale": scale,
            "transform": transform,
            "disabled": disabled,
            "focused": no ? !!no.focused : (idx === 0),
            "primary": root.primaryOutputName !== "" ? (name === root.primaryOutputName) : (!disabled && x === 0 && y === 0),
            "availableModes": availableModes,
            "vrrSupported": vrrSupported,
            "vrrEnabled": vrrEnabled,
            "vrrMode": vrrMode,
            "hdrSupported": hdrSupported,
            "hdr": hdr,
            "tenBit": hdr,
            "bitdepth": hdr ? 10 : 8,
            "colorManagementPreset": hdr ? "hdr" : "",
            "sdrBrightness": 1.0,
            "sdrSaturation": 1.0,
            "mirrorOf": ""
        };
    }

    function _hyprOutputSummary(hm: var, screenObj: var, meta: var, idx: int): var {
        const name = screenObj?.name ?? hm.name;
        const resolvedMeta = meta ?? ({ hz: Number(hm?.refreshRate ?? 60), scale: Number(hm?.scale ?? 1) });
        const curFmt = hm ? String(hm.currentFormat ?? "") : "";
        const cm = hm ? String(hm.colorManagementPreset ?? "") : "";
        const sdrB = hm && hm.sdrBrightness !== undefined && Number(hm.sdrBrightness) > 0 ? Number(hm.sdrBrightness) : 1.0;
        const sdrS = hm && hm.sdrSaturation !== undefined && Number(hm.sdrSaturation) > 0 ? Number(hm.sdrSaturation) : 1.0;
        const hdrSupported = hm ? (hm.colorManagementPreset !== undefined || hm.sdrBrightness !== undefined || curFmt.indexOf("2101010") !== -1) : false;
        const hdr = cm === "hdr" || cm === "hdredid";
        const tenBit = curFmt.indexOf("2101010") !== -1 || hdr;
        const vrrSupported = hm ? (hm.vrr !== undefined) : false;
        const trackedHyprVrr = root._hyprVrrModeMap[name];
        const vrrNum = trackedHyprVrr !== undefined
            ? Number(trackedHyprVrr)
            : (hm && hm.vrr !== undefined ? (typeof hm.vrr === "number" ? Number(hm.vrr) : (hm.vrr ? 1 : 0)) : 0);
        const x = screenObj ? screenObj.x : Number(hm?.x ?? 0);
        const y = screenObj ? screenObj.y : Number(hm?.y ?? 0);
        const disabled = hm ? !!hm.disabled : false;
        const hasHmDims = !!(hm && Number(hm.width) > 0 && Number(hm.height) > 0);
        const rawW = hasHmDims ? Number(hm.width) : (screenObj ? screenObj.width : 1920);
        const rawH = hasHmDims ? Number(hm.height) : (screenObj ? screenObj.height : 1080);
        const scale = !isNaN(resolvedMeta.scale) && Number(resolvedMeta.scale) > 0 ? Number(resolvedMeta.scale) : 1;
        const transform = hm ? Number(hm.transform ?? 0) : 0;
        // Quickshell's Screen geometry is already logical; only divide physical hm dimensions by scale.
        const logical = hasHmDims
            ? DisplaysHelpers.logicalDimensions(rawW, rawH, scale, transform)
            : { "width": Math.max(1, Math.round(rawW)), "height": Math.max(1, Math.round(rawH)) };
        return {
            "name": name,
            "model": (screenObj?.model ?? "") || (hm?.description ?? ""),
            "width": Number(rawW),
            "height": Number(rawH),
            "logicalWidth": logical.width,
            "logicalHeight": logical.height,
            "x": x,
            "y": y,
            "hz": resolvedMeta.hz,
            "exactMode": "",
            "scale": scale,
            "transform": transform,
            "disabled": disabled,
            "focused": hm ? !!hm.focused : (idx === 0),
            "primary": root.primaryOutputName !== "" ? (name === root.primaryOutputName) : (!disabled && x === 0 && y === 0),
            "availableModes": hm?.availableModes ?? [],
            "vrrSupported": vrrSupported,
            "vrrEnabled": vrrNum > 0,
            "vrrMode": vrrNum,
            "hdrSupported": hdrSupported,
            "hdr": hdr,
            "tenBit": tenBit,
            "bitdepth": tenBit ? 10 : 8,
            "colorManagementPreset": cm,
            "sdrBrightness": sdrB,
            "sdrSaturation": sdrS,
            "mirrorOf": hm ? String(hm.mirrorOf ?? "") : ""
        };
    }

    // Real output inventory: Quickshell's screens (compositor-agnostic geometry)
    // joined with the active compositor backend's metadata for refresh rate,
    // scale, transform, VRR, and HDR (Hyprland or Niri). A field the session
    // does not report stays empty/unavailable and never guesses.
    readonly property var outputs: Quickshell.screens.map((s, idx) => {
        const meta = Compositor.outputMetadataFor(s);
        if (Compositor.isNiri) {
            const no = Niri.outputs?.[s.name] ?? null;
            return root._niriOutputSummary(s.name, no, s, meta, idx);
        }
        const hm = root.hyprMonitors.find(m => m.name === s.name) ?? null;
        return root._hyprOutputSummary(hm, s, meta, idx);
    })

    // Visual map includes disabled Hyprland and Niri outputs when known so
    // users can inspect, snapshot, and re-enable them.
    readonly property var visualOutputs: {
        const list = root.outputs.slice();
        if (Compositor.isHyprland && root.hyprMonitors.length > 0) {
            for (const hm of root.hyprMonitors) {
                if (!list.some(o => o.name === hm.name))
                    list.push(root._hyprOutputSummary(hm, null, null, list.length));
            }
        } else if (Compositor.isNiri && Niri.outputs && typeof Niri.outputs === "object") {
            const keys = Object.keys(Niri.outputs).sort();
            for (const k of keys) {
                if (!list.some(o => o.name === k))
                    list.push(root._niriOutputSummary(k, Niri.outputs[k], null, null, list.length));
            }
        }
        return list;
    }

    readonly property var selectedOutput: {
        if (root.visualOutputs.length === 0)
            return null;
        return root.visualOutputs.find(o => o.name === root.selectedOutputName) ?? root.visualOutputs[0];
    }

    readonly property int activeOutputCount: root.visualOutputs.filter(o => !o.disabled).length

    readonly property string topologyKey: {
        const names = root.visualOutputs.map(o => o.name).filter(n => n && n.length > 0).slice().sort();
        return names.join("+");
    }

    readonly property var selectedModeGroups: DisplaysHelpers.groupAvailableModes(
        root.selectedOutput?.availableModes ?? [],
        root.selectedOutput?.width ?? 0,
        root.selectedOutput?.height ?? 0,
        root.selectedOutput?.hz ?? NaN
    )

    readonly property string activeModeResKey: {
        const groups = root.selectedModeGroups.resolutions ?? [];
        if (groups.length === 0)
            return "";
        if (root._selectedModeResKey !== "" && groups.some(g => g.key === root._selectedModeResKey))
            return root._selectedModeResKey;
        return root.selectedModeGroups.activeResolutionKey || groups[0].key;
    }

    readonly property var activeModeRates: {
        const groups = root.selectedModeGroups.resolutions ?? [];
        const match = groups.find(g => g.key === root.activeModeResKey);
        return match ? match.rates : [];
    }

    onOutputsChanged: {
        if (root.selectedOutputName === "" && root.outputs.length > 0)
            root.selectedOutputName = root.outputs[0].name;
    }

    onSelectedOutputNameChanged: root._selectedModeResKey = ""

    function refreshExtra(): void {
        if (!brightProc.running) {
            brightProc.out = "";
            brightProc.command = ["horneroctl", "--json", "hardware", "brightness", "status"];
            brightProc.running = true;
        }
        if (!Compositor.isHyprland) {
            root.layoutCurrent = "";
            root.animProfiles = [];
            root.animCurrent = "";
            return;
        }
        if (!layoutProc.running) {
            layoutProc.out = "";
            layoutProc.command = ["horneroctl", "--json", "hypr", "layout", "current"];
            layoutProc.running = true;
        }
        if (!animProc.running) {
            animProc.out = "";
            animProc.command = ["horneroctl", "--json", "hypr", "animations", "list"];
            animProc.running = true;
        }
        if (!animCurProc.running) {
            animCurProc.out = "";
            animCurProc.command = ["horneroctl", "--json", "hypr", "animations", "current"];
            animCurProc.running = true;
        }
    }

    function setBrightness(value: real): void {
        brightProc.out = "";
        brightProc.command = ["horneroctl", "--json", "hardware", "brightness", "set", (value / 100).toFixed(2), "--yes"];
        brightProc.running = true;
    }

    function applyLayout(layout: string): void {
        root.compositorText = qsTr("Applying layout…");
        compProc.out = "";
        compProc.command = ["horneroctl", "--json", "hypr", "layout", "set", layout, "--yes"];
        compProc.running = true;
    }

    function applyAnimProfile(profile: string): void {
        root.compositorText = qsTr("Applying animation profile…");
        compProc.out = "";
        compProc.command = ["horneroctl", "--json", "hypr", "animations", "set", profile, "--yes"];
        compProc.running = true;
    }

    function restoreCompositor(kind: string): void {
        root.compositorText = qsTr("Restoring…");
        compProc.out = "";
        compProc.command = kind === "layout" ? ["horneroctl", "--json", "hypr", "layout", "restore", "--yes"] : ["horneroctl", "--json", "hypr", "animations", "restore", "--yes"];
        compProc.running = true;
    }

    function refresh(): void {
        profilesPanel.refresh();
        if (Compositor.isNiri) {
            Niri.refreshOutputs();
            root.monitors = Quickshell.screens.map(s => ({ "label": s.name }));
            root.statusText = qsTr("%1 display(s) connected").arg(root.monitors.length);
            return;
        }
        if (!Compositor.isHyprland) {
            root.monitors = Quickshell.screens.map(s => ({ "label": s.name }));
            root.statusText = qsTr("%1 display(s) connected").arg(root.monitors.length);
            return;
        }
        listProc.out = "";
        listProc.command = ["horneroctl", "hypr", "monitors", "list", "--json"];
        listProc.running = true;
        if (!hyprMetaProc.running) {
            hyprMetaProc.out = "";
            hyprMetaProc.running = true;
        }
    }

    // ---- Safe Apply, atomic pending-rollback sentinel & 15s watchdog --------

    function captureSnapshot(): var {
        if (Compositor.isHyprland && root.hyprMonitors.length > 0) {
            const copy = JSON.parse(JSON.stringify(root.hyprMonitors));
            for (let i = 0; i < copy.length; i++) {
                const m = copy[i];
                if (root._hyprVrrModeMap[m.name] !== undefined)
                    m.vrrMode = root._hyprVrrModeMap[m.name];
                else if (m.vrr !== undefined)
                    m.vrrMode = typeof m.vrr === "number" ? m.vrr : (m.vrr ? 1 : 0);
                m.tenBit = String(m.currentFormat ?? "").indexOf("2101010") !== -1;
            }
            return copy;
        }
        return root.visualOutputs.map(o => ({
            "name": o.name,
            "width": o.width,
            "height": o.height,
            "refreshRate": isNaN(o.hz) ? 60 : o.hz,
            "exactMode": o.exactMode ?? "",
            "x": o.x,
            "y": o.y,
            "scale": isNaN(o.scale) ? 1 : o.scale,
            "transform": o.transform ?? 0,
            "disabled": !!o.disabled,
            "vrrSupported": !!o.vrrSupported,
            "vrrEnabled": !!o.vrrEnabled,
            "vrrMode": o.vrrMode ?? (o.vrrEnabled ? "on" : "off")
        }));
    }

    function clearPendingRollback(): void {
        Quickshell.execDetached(["rm", "-f", root.pendingRollbackPath]);
    }

    function armAndRunMutation(snap: var, label: string, backend: string, onReady: var): void {
        if (pendingWriteProc.running) {
            root._pendingMutationQueue = {
                "snap": snap,
                "label": label,
                "backend": backend,
                "onReady": onReady
            };
            return;
        }
        const rollbackId = `${Date.now()}-${Math.floor(Math.random() * 1000000)}`;
        const restoreArgv = root.rollbackArgs(snap, backend);
        const restoreCmd = DisplaysHelpers.argvToShellCommand(restoreArgv);
        const payloadObj = {
            "id": rollbackId,
            "deadlineMs": Date.now() + 15000,
            "backend": backend,
            "label": label,
            "snap": snap,
            "restoreCmd": restoreCmd
        };
        root._safetyRollbackId = rollbackId;
        pendingWriteProc.payload = JSON.stringify(payloadObj) + "\n";
        pendingWriteProc.rollbackId = rollbackId;
        pendingWriteProc.restoreCmd = restoreCmd;
        pendingWriteProc.nextAction = onReady;
        pendingWriteProc.command = [
            "sh", "-c",
            'mkdir -p "$1" && tmp="$(mktemp "$1/.pending-rollback.XXXXXX")" && cat > "$tmp" && mv -f "$tmp" "$2"',
            "--",
            root.pendingRollbackDir,
            root.pendingRollbackPath
        ];
        pendingWriteProc.stdinEnabled = true;
        pendingWriteProc.running = true;
    }

    function startSafetyConfirmation(snap: var, label: string, backend: string): void {
        root._safetySnapshot = snap;
        root._safetyLabel = label;
        root._safetyBackend = backend;
        root.recoveryPending = null;
        root.countdownSeconds = 15;
        root.safetyActive = true;
        safetyTimer.restart();
    }

    function confirmSafetyChanges(): void {
        safetyTimer.stop();
        const snap = root._safetySnapshot;
        const label = root._safetyLabel;
        const backend = root._safetyBackend || (Compositor.isNiri ? "niri" : "hyprland");
        root.safetyActive = false;
        root._safetySnapshot = [];
        root._safetyLabel = "";
        root._safetyBackend = "";
        root._safetyRollbackId = "";
        root.clearPendingRollback();
        if (snap && snap.length > 0)
            Undo.offerCommand("displays", label || qsTr("Display configuration"), root.rollbackArgs(snap, backend), qsTr("Undo puts every screen back where it was."));
        profilesPanel.persistConfirmed();
        root.actionText = qsTr("Display configuration kept.");
    }

    function niriRestoreBatch(snap: var): var {
        return DisplaysHelpers.buildNiriRestoreArgv(snap);
    }

    function rollbackArgs(snap: var, backend: string): var {
        if (backend === "niri")
            return root.niriRestoreBatch(snap);
        return root.restoreArgs(snap);
    }

    function rollbackNow(): void {
        safetyTimer.stop();
        const snap = root._safetySnapshot;
        const backend = root._safetyBackend || (Compositor.isNiri ? "niri" : "hyprland");
        root.safetyActive = false;
        root._safetySnapshot = [];
        root._safetyLabel = "";
        root._safetyBackend = "";
        root._safetyRollbackId = "";
        root.clearPendingRollback();
        if (!snap || snap.length === 0)
            return;
        root.actionText = qsTr("Reverting display configuration to previous snapshot…");
        rollbackProc.command = root.rollbackArgs(snap, backend);
        rollbackProc.running = true;
    }

    function rollbackDetached(): void {
        safetyTimer.stop();
        const snap = root._safetySnapshot;
        const backend = root._safetyBackend || (Compositor.isNiri ? "niri" : "hyprland");
        root.safetyActive = false;
        root._safetySnapshot = [];
        root._safetyLabel = "";
        root._safetyBackend = "";
        root._safetyRollbackId = "";
        root.clearPendingRollback();
        if (!snap || snap.length === 0)
            return;
        Quickshell.execDetached(root.rollbackArgs(snap, backend));
    }

    function restoreFromRecovery(): void {
        const rec = root.recoveryPending;
        root.recoveryPending = null;
        root.clearPendingRollback();
        if (!rec)
            return;
        root.actionText = qsTr("Restoring previous display snapshot…");
        if (Array.isArray(rec.snap) && rec.snap.length > 0)
            rollbackProc.command = root.rollbackArgs(rec.snap, String(rec.backend || (Compositor.isNiri ? "niri" : "hyprland")));
        else if (rec.restoreCmd && String(rec.restoreCmd).length > 0)
            rollbackProc.command = ["sh", "-c", String(rec.restoreCmd)];
        else
            return;
        rollbackProc.running = true;
    }

    function dismissRecovery(): void {
        root.recoveryPending = null;
        root.clearPendingRollback();
    }

    Timer {
        id: safetyTimer

        interval: 1000
        repeat: true
        running: root.safetyActive
        onTriggered: {
            if (root.countdownSeconds <= 1)
                root.rollbackNow();
            else
                root.countdownSeconds--;
        }
    }

    Component.onDestruction: {
        safetyTimer.stop();
        if (root.safetyActive)
            root.rollbackDetached();
    }

    // ---- Per-output configuration actions (Hyprland & Niri) -----------------

    function applyOutputConfig(outputName: string, patch: var, summary: string): void {
        const current = root.visualOutputs.find(o => o.name === outputName);
        if (!current)
            return;
        if (patch.disabled === true && root.activeOutputCount <= 1 && !current.disabled) {
            root.actionText = qsTr("Cannot disable the last active display.");
            return;
        }
        const snap = root._safetySnapshot.length > 0 && root.safetyActive ? root._safetySnapshot : root.captureSnapshot();
        const nextDisabled = patch.disabled !== undefined ? !!patch.disabled : !!current.disabled;
        const nextW = patch.width ?? current.width;
        const nextH = patch.height ?? current.height;
        const nextHz = patch.hz !== undefined ? patch.hz : (isNaN(current.hz) ? 60 : current.hz);
        const nextX = Math.round(patch.x !== undefined ? patch.x : current.x);
        const nextY = Math.round(patch.y !== undefined ? patch.y : current.y);
        const nextScale = patch.scale !== undefined ? patch.scale : (isNaN(current.scale) ? 1 : current.scale);
        const nextTransform = patch.transform !== undefined ? patch.transform : (current.transform ?? 0);
        const nextTenBit = patch.tenBit !== undefined ? !!patch.tenBit : !!current.tenBit;
        const nextCm = patch.colorManagementPreset !== undefined ? String(patch.colorManagementPreset) : String(current.colorManagementPreset ?? "");
        const nextSdrB = patch.sdrBrightness !== undefined ? Number(patch.sdrBrightness) : Number(current.sdrBrightness ?? 1.0);
        const nextSdrS = patch.sdrSaturation !== undefined ? Number(patch.sdrSaturation) : Number(current.sdrSaturation ?? 1.0);

        if (Compositor.isHyprland) {
            let nextVrr = patch.vrrMode !== undefined ? Number(patch.vrrMode) : Number(current.vrrMode ?? 0);
            if (patch.vrrMode !== undefined) {
                const copyMap = Object.assign({}, root._hyprVrrModeMap);
                copyMap[outputName] = nextVrr;
                root._hyprVrrModeMap = copyMap;
            }
            const nextObj = {
                "name": outputName,
                "disabled": nextDisabled,
                "width": nextW,
                "height": nextH,
                "refreshRate": nextHz,
                "x": nextX,
                "y": nextY,
                "scale": nextScale,
                "transform": nextTransform,
                "mirrorOf": current.mirrorOf ?? "",
                "tenBit": nextTenBit,
                "colorManagementPreset": nextCm,
                "sdrBrightness": nextSdrB,
                "sdrSaturation": nextSdrS,
                "vrrMode": current.vrrSupported || patch.vrrMode !== undefined ? nextVrr : undefined
            };
            const kw = DisplaysHelpers.buildHyprMonitorKeyword(nextObj, root.hyprMonitors, nextObj.vrrMode);
            root.actionText = qsTr("Applying %1…").arg(summary);
            root.armAndRunMutation(snap, summary, "hyprland", () => {
                applyOutProc.label = summary;
                applyOutProc.backend = "hyprland";
                applyOutProc.snap = snap;
                applyOutProc.command = ["hyprctl", "--batch", kw];
                applyOutProc.running = true;
            });
            return;
        }

        if (Compositor.isNiri) {
            const cmds = [];
            if (nextDisabled) {
                cmds.push(["niri", "msg", "output", outputName, "off"]);
            } else {
                if (current.disabled)
                    cmds.push(["niri", "msg", "output", outputName, "on"]);
                if (patch.x !== undefined || patch.y !== undefined)
                    cmds.push(["niri", "msg", "output", outputName, "position", "set", String(nextX), String(nextY)]);
                if (patch.scale !== undefined)
                    cmds.push(["niri", "msg", "output", outputName, "scale", String(nextScale)]);
                if (patch.width !== undefined || patch.height !== undefined || patch.hz !== undefined || patch.exactMode !== undefined) {
                    const modeArg = patch.exactMode ? String(patch.exactMode) : `${nextW}x${nextH}@${Number(nextHz).toFixed(3)}`;
                    cmds.push(["niri", "msg", "output", outputName, "mode", modeArg]);
                }
                if (patch.transform !== undefined)
                    cmds.push(["niri", "msg", "output", outputName, "transform", DisplaysHelpers.intToNiriTransform(nextTransform)]);
                if (patch.vrrMode !== undefined) {
                    const vMode = String(patch.vrrMode);
                    const copyMap = Object.assign({}, root._niriVrrModeMap);
                    copyMap[outputName] = vMode;
                    root._niriVrrModeMap = copyMap;
                    cmds.push(["niri", "msg", "output", outputName, "vrr", vMode]);
                }
            }
            if (cmds.length === 0)
                return;
            const joined = cmds.map(argv => argv.map(DisplaysHelpers.shellQuote).join(" ")).join(" && ");
            root.actionText = qsTr("Applying %1…").arg(summary);
            root.armAndRunMutation(snap, summary, "niri", () => {
                applyOutProc.label = summary;
                applyOutProc.backend = "niri";
                applyOutProc.snap = snap;
                applyOutProc.command = ["sh", "-c", joined];
                applyOutProc.running = true;
            });
            return;
        }

        root.actionText = qsTr("Per-output configuration requires Hyprland or Niri.");
    }

    function setPrimaryOutput(outputName: string): void {
        const shifted = DisplaysHelpers.buildPrimaryShiftOutputs(root.visualOutputs, outputName);
        if (shifted.length === 0)
            return;
        const snap = root._safetySnapshot.length > 0 && root.safetyActive ? root._safetySnapshot : root.captureSnapshot();
        const summary = qsTr("Set %1 as primary display").arg(outputName);
        const qName = DisplaysHelpers.shellQuote(outputName);
        const xrandrTail = `; if command -v xrandr >/dev/null 2>&1; then xrandr --output ${qName} --primary >/dev/null 2>&1 || true; fi`;

        if (Compositor.isHyprland) {
            const batch = shifted.map(entry => {
                const o = Object.assign({}, entry.output, { "x": entry.x, "y": entry.y, "refreshRate": entry.output.hz });
                return DisplaysHelpers.buildHyprMonitorKeyword(o, root.hyprMonitors, o.vrrSupported ? o.vrrMode : undefined);
            }).join(" ; ");
            const shellCmd = `hyprctl --batch ${DisplaysHelpers.shellQuote(batch)}${xrandrTail}`;
            root.primaryOutputName = outputName;
            root.actionText = qsTr("Applying %1…").arg(summary);
            root.armAndRunMutation(snap, summary, "hyprland", () => {
                applyOutProc.label = summary;
                applyOutProc.backend = "hyprland";
                applyOutProc.snap = snap;
                applyOutProc.command = ["sh", "-c", shellCmd];
                applyOutProc.running = true;
            });
            return;
        }

        if (Compositor.isNiri) {
            const cmds = shifted.map(entry => `niri msg output ${DisplaysHelpers.shellQuote(entry.output.name)} position set ${entry.x} ${entry.y}`);
            const shellCmd = `${cmds.join(" && ")}${xrandrTail}`;
            root.primaryOutputName = outputName;
            root.actionText = qsTr("Applying %1…").arg(summary);
            root.armAndRunMutation(snap, summary, "niri", () => {
                applyOutProc.label = summary;
                applyOutProc.backend = "niri";
                applyOutProc.snap = snap;
                applyOutProc.command = ["sh", "-c", shellCmd];
                applyOutProc.running = true;
            });
            return;
        }

        root.actionText = qsTr("Primary output requires Hyprland or Niri.");
    }

    function applyDisplayProfile(profileId: string, profileLabel: string): void {
        if (!profileId || applyProfileProc.running)
            return;
        const snap = root._safetySnapshot.length > 0 && root.safetyActive ? root._safetySnapshot : root.captureSnapshot();
        const backend = Compositor.isNiri ? "niri" : "hyprland";
        const summary = qsTr("Profile: %1").arg(profileLabel || profileId);
        root.actionText = qsTr("Applying %1…").arg(summary);
        root.armAndRunMutation(snap, summary, backend, () => {
            applyProfileProc.out = "";
            applyProfileProc.label = summary;
            applyProfileProc.backend = backend;
            applyProfileProc.snap = snap;
            applyProfileProc.command = ["horneroctl", "displays", "profile", "apply", profileId, "--yes", "--json"];
            applyProfileProc.running = true;
        });
    }

    function nudgeSelected(dx: int, dy: int): void {
        if (!root.selectedOutput)
            return;
        const o = root.selectedOutput;
        root.applyOutputConfig(o.name, { x: o.x + dx, y: o.y + dy }, qsTr("%1 position %2,%3").arg(o.name).arg(o.x + dx).arg(o.y + dy));
    }

    function snapSelectedTo(direction: string): void {
        const o = root.selectedOutput;
        if (!o)
            return;
        const other = root.visualOutputs.find(item => item.name !== o.name && !item.disabled);
        if (!other) {
            root.applyOutputConfig(o.name, { x: 0, y: 0 }, qsTr("Center %1 at 0,0").arg(o.name));
            return;
        }
        let nx = o.x;
        let ny = o.y;
        const oW = o.logicalWidth ?? o.width;
        const oH = o.logicalHeight ?? o.height;
        const otherW = other.logicalWidth ?? other.width;
        const otherH = other.logicalHeight ?? other.height;
        if (direction === "left") {
            nx = other.x - oW;
            ny = other.y;
        } else if (direction === "right") {
            nx = other.x + otherW;
            ny = other.y;
        } else if (direction === "above") {
            nx = other.x;
            ny = other.y - oH;
        } else if (direction === "below") {
            nx = other.x;
            ny = other.y + otherH;
        }
        root.applyOutputConfig(o.name, { x: nx, y: ny }, qsTr("Snap %1 %2").arg(o.name).arg(direction));
    }

    // An arrangement can blank a screen, so it snapshots first, persists the
    // sentinel, spawns the detached watchdog, and starts the 15-second
    // confirmation countdown & Undo offer.
    property string arrangeMode: ""
    property string arrangeQueued: ""
    property var arrangeSnap: []
    property bool arrangeStarted: false

    function applyMode(mode: string): void {
        if (Compositor.isNiri) {
            if (mode === "mirror") {
                root.actionText = qsTr("Mirroring unsupported on Niri");
                return;
            }
            const plan = DisplaysHelpers.buildNiriArrangeCommands(root.visualOutputs, mode);
            if (!plan.ok) {
                if (plan.reason === "no_external" || plan.reason === "single_output")
                    root.actionText = qsTr("Connect an external display first.");
                else if (plan.reason === "need_two")
                    root.actionText = qsTr("Connect at least two displays to arrange them.");
                else
                    root.actionText = qsTr("No displays available to arrange.");
                return;
            }
            const snap = root._safetySnapshot.length > 0 && root.safetyActive ? root._safetySnapshot : root.captureSnapshot();
            const summary = qsTr("Displays: %1").arg(mode);
            root.actionText = qsTr("Applying %1…").arg(mode);
            root.armAndRunMutation(snap, summary, "niri", () => {
                applyOutProc.label = summary;
                applyOutProc.backend = "niri";
                applyOutProc.snap = snap;
                applyOutProc.command = ["sh", "-c", plan.commands.join(" && ")];
                applyOutProc.running = true;
            });
            return;
        }
        if (!Compositor.isHyprland) {
            root.actionText = qsTr("Display arrangement requires Hyprland or Niri.");
            return;
        }
        if (snapProc.running || setProc.running) {
            root.arrangeQueued = mode;
            return;
        }
        root.arrangeMode = mode;
        root.arrangeStarted = false;
        root.arrangeSnap = [];
        root.actionText = qsTr("Applying %1…").arg(mode);
        snapProc.out = "";
        snapProc.running = true;
        snapGuard.restart();
    }

    // Bug 3 + Bug 4 fix: even if snapGuard fires before snapProc finishes,
    // fall back to captureSnapshot() and persist pending-rollback.json before
    // executing `monitors set`.
    function proceedArrange(): void {
        snapGuard.stop();
        if (root.arrangeStarted || setProc.running)
            return;
        root.arrangeStarted = true;
        if (!root.arrangeSnap || root.arrangeSnap.length === 0)
            root.arrangeSnap = root.captureSnapshot();
        const snap = root.arrangeSnap;
        const summary = qsTr("Displays: %1").arg(root.arrangeMode);
        root.armAndRunMutation(snap, summary, "hyprland", () => {
            setProc.out = "";
            setProc.command = ["horneroctl", "hypr", "monitors", "set", root.arrangeMode, "--yes", "--json"];
            setProc.running = true;
        });
    }

    Timer {
        id: snapGuard

        interval: 1500
        onTriggered: root.proceedArrange()
    }

    // One `keyword monitor` rule per output, from `hyprctl monitors all -j`.
    // `mirrorOf` there is an output id; the rule wants the output name.
    function monitorKeyword(m: var, all: var): string {
        if (m.disabled)
            return `keyword monitor ${m.name},disable`;
        const refresh = Number(m.refreshRate ?? 60).toFixed(2);
        let mirror = "";
        if (m.mirrorOf !== undefined && m.mirrorOf !== null && String(m.mirrorOf) !== "none" && String(m.mirrorOf) !== "") {
            const src = all.find(o => String(o.id) === String(m.mirrorOf) || o.name === String(m.mirrorOf));
            if (src)
                mirror = `,mirror,${src.name}`;
        }
        const transform = Number(m.transform ?? 0) !== 0 ? `,transform,${Number(m.transform)}` : "";
        let extras = "";
        if (m.tenBit === true || Number(m.bitdepth) === 10 || String(m.currentFormat ?? "").indexOf("2101010") !== -1)
            extras += ",bitdepth,10";
        if (m.colorManagementPreset !== undefined && String(m.colorManagementPreset) !== "")
            extras += `,cm,${String(m.colorManagementPreset)}`;
        if (m.sdrBrightness !== undefined && isFinite(Number(m.sdrBrightness)))
            extras += `,sdrbrightness,${Number(m.sdrBrightness).toFixed(2)}`;
        if (m.sdrSaturation !== undefined && isFinite(Number(m.sdrSaturation)))
            extras += `,sdrsaturation,${Number(m.sdrSaturation).toFixed(2)}`;
        if (m.vrrMode !== undefined && m.vrrMode !== null) {
            extras += `,vrr,${Number(m.vrrMode)}`;
        } else if (m.vrr !== undefined) {
            const vrrNum = typeof m.vrr === "number" ? Math.max(0, Math.min(2, Math.round(m.vrr))) : (m.vrr ? 1 : 0);
            extras += `,vrr,${vrrNum}`;
        }
        return `keyword monitor ${m.name},${m.width}x${m.height}@${refresh},${Math.round(Number(m.x ?? 0))}x${Math.round(Number(m.y ?? 0))},${m.scale}${transform}${mirror}${extras}`;
    }

    function restoreArgs(snap: var): var {
        return ["hyprctl", "--batch", snap.map(m => root.monitorKeyword(m, snap)).join(" ; ")];
    }

    function transformLabel(t: int): string {
        switch (t) {
        case 1:
        case 5:
            return "90°";
        case 2:
        case 6:
            return "180°";
        case 3:
        case 7:
            return "270°";
        default:
            return "0°";
        }
    }

    Connections {
        target: Undo

        function onCommandFinished(key: string, ok: bool): void {
            if (key === "displays")
                root.refresh();
        }
    }

    Component.onCompleted: {
        root.refresh();
        root.refreshExtra();
    }

    FileView {
        id: recoveryCheckFile

        // Optional runtime rollback marker: missing is normal when no display
        // change is awaiting confirmation.
        printErrors: false
        path: root.pendingRollbackPath
        watchChanges: true
        onLoaded: {
            if (root.safetyActive)
                return;
            try {
                const parsed = JSON.parse(text().trim());
                if (parsed && parsed.id && parsed.id !== root._safetyRollbackId)
                    root.recoveryPending = parsed;
            } catch (e) {
                root.recoveryPending = null;
            }
        }
        onLoadFailed: {
            root.recoveryPending = null;
        }
        onFileChanged: reload()
    }

    Timer {
        id: brightnessTimer

        interval: 400
        onTriggered: root.setBrightness(root.brightness)
    }

    Timer {
        id: sdrTimer

        property string targetOutput: ""
        property var pendingPatch: ({})
        property string summary: ""

        interval: 250
        onTriggered: {
            if (targetOutput !== "")
                root.applyOutputConfig(targetOutput, pendingPatch, summary);
        }
    }

    Process {
        id: pendingWriteProc

        property string payload: ""
        property string rollbackId: ""
        property string restoreCmd: ""
        property var nextAction: null

        running: false
        stdinEnabled: true
        onStarted: {
            pendingWriteProc.write(pendingWriteProc.payload);
            pendingWriteProc.payload = "";
            pendingWriteProc.stdinEnabled = false;
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && pendingWriteProc.rollbackId !== "" && pendingWriteProc.restoreCmd !== "") {
                Quickshell.execDetached([
                    "sh", "-c",
                    'sleep 15; if [ -f "$1" ] && grep -qF "$2" "$1"; then rm -f "$1"; eval "$3"; fi',
                    "--",
                    root.pendingRollbackPath,
                    `"${pendingWriteProc.rollbackId}"`,
                    pendingWriteProc.restoreCmd
                ]);
            }
            const fn = pendingWriteProc.nextAction;
            pendingWriteProc.nextAction = null;
            if (typeof fn === "function")
                fn();
            if (root._pendingMutationQueue) {
                const q = root._pendingMutationQueue;
                root._pendingMutationQueue = null;
                root.armAndRunMutation(q.snap, q.label, q.backend, q.onReady);
            }
        }
    }

    Process {
        id: hyprMetaProc

        property string out: ""

        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: SplitParser {
            onRead: data => {
                hyprMetaProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const parsed = JSON.parse(hyprMetaProc.out.trim());
                if (Array.isArray(parsed))
                    root.hyprMonitors = parsed;
            } catch (e) {
                root.hyprMonitors = [];
            }
        }
    }

    Process {
        id: applyOutProc

        property string label: ""
        property string backend: ""
        property var snap: []

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                root.actionText = qsTr("Applied %1 — confirm within 15 s.").arg(applyOutProc.label);
                root.startSafetyConfirmation(applyOutProc.snap, applyOutProc.label, applyOutProc.backend);
            } else {
                root.clearPendingRollback();
                Undo.report("displays", qsTr("Display setting was not changed"), qsTr("The compositor rejected the display command."));
                root.actionText = qsTr("Failed to apply %1.").arg(applyOutProc.label);
            }
            root.refresh();
        }
    }

    Process {
        id: applyProfileProc

        property string out: ""
        property string label: ""
        property string backend: ""
        property var snap: []

        stdout: SplitParser {
            onRead: data => {
                applyProfileProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            let ok = exitCode === 0;
            let msg = "";
            try {
                const payload = JSON.parse(applyProfileProc.out.trim());
                msg = payload.message ? String(payload.message) : "";
                if (payload.ok === false)
                    ok = false;
            } catch (e) {
                if (!ok)
                    msg = qsTr("Failed to run display profile command.");
            }
            if (ok) {
                root.actionText = msg || qsTr("Applied %1 — confirm within 15 s.").arg(applyProfileProc.label);
                root.startSafetyConfirmation(applyProfileProc.snap, applyProfileProc.label, applyProfileProc.backend);
            } else {
                root.clearPendingRollback();
                Undo.report("displays", qsTr("Display profile was not changed"), msg || qsTr("Could not apply display profile."));
                root.actionText = msg || qsTr("Failed to apply %1.").arg(applyProfileProc.label);
            }
            root.refresh();
        }
    }

    Process {
        id: rollbackProc

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0)
                root.actionText = qsTr("Reverted to previous display configuration.");
            else
                Undo.report("displays", qsTr("Rollback failed"), qsTr("Could not restore the saved display configuration."));
            root.refresh();
        }
    }

    Process {
        id: brightProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                brightProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(brightProc.out.trim());
                root.brightnessText = payload.message ? payload.message.toString() : "";
                const d = payload.data ?? {};
                const raw = d.brightness ?? d.percent ?? d.value ?? "";
                const parsed = parseFloat(raw);
                root.brightnessAvailable = payload.ok === true && !isNaN(parsed);
                if (!isNaN(parsed))
                    root.brightness = parsed <= 1 ? parsed * 100 : parsed;
            } catch (e) {
                root.brightnessAvailable = false;
                root.brightnessText = qsTr("Brightness backend unavailable on this system.");
            }
        }
    }

    Process {
        id: layoutProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                layoutProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(layoutProc.out.trim());
                const d = payload.data ?? {};
                root.layoutCurrent = payload.ok ? (d.layout ?? "") : "";
                if (!payload.ok)
                    root.compositorText = payload.message ? payload.message.toString() : "";
            } catch (e) {
                root.layoutCurrent = "";
            }
        }
    }

    Process {
        id: animProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                animProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(animProc.out.trim());
                const d = payload.data ?? {};
                root.animProfiles = String(d.profiles ?? "").split(",").map(s => s.trim()).filter(s => s !== "");
            } catch (e) {
                root.animProfiles = [];
            }
        }
    }

    Process {
        id: animCurProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                animCurProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(animCurProc.out.trim());
                const d = payload.data ?? {};
                root.animCurrent = payload.ok ? (d.profile ?? "") : "";
            } catch (e) {
                root.animCurrent = "";
            }
        }
    }

    Process {
        id: compProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                compProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(compProc.out.trim());
                root.compositorText = payload.message ? payload.message.toString() : "";
            } catch (e) {
                root.compositorText = qsTr("The compositor command did not answer.");
            }
            root.refreshExtra();
        }
    }

    Process {
        id: listProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                listProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(listProc.out.trim());
                const lines = (payload.message ?? "").toString().split("\n").filter(l => l.trim() !== "");
                root.monitors = lines.map(l => ({
                            "label": l.trim()
                        }));
                root.statusText = payload.ok ? qsTr("%1 display(s) connected").arg(root.monitors.length) : payload.message.toString();
            } catch (e) {
                root.monitors = [];
                root.statusText = qsTr("horneroctl monitors unavailable on this system.");
            }
        }
    }

    Process {
        id: snapProc

        property string out: ""

        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: SplitParser {
            onRead: data => {
                snapProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            let snap = [];
            try {
                snap = JSON.parse(snapProc.out.trim());
            } catch (e) {
                snap = [];
            }
            if (root.arrangeStarted)
                return;
            root.arrangeSnap = Array.isArray(snap) ? snap : [];
            root.proceedArrange();
        }
    }

    Process {
        id: setProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                setProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            let ok = exitCode === 0;
            try {
                const payload = JSON.parse(setProc.out.trim());
                root.actionText = payload.message ? payload.message.toString() : "";
                if (payload.ok === false)
                    ok = false;
            } catch (e) {
                ok = false;
                root.actionText = qsTr("The arrangement command did not answer.");
            }
            const snap = root.arrangeSnap;
            if (!ok) {
                root.clearPendingRollback();
                Undo.report("displays", qsTr("Display arrangement was not changed"), root.actionText);
            } else if (snap.length > 0) {
                root.startSafetyConfirmation(snap, qsTr("Displays: %1").arg(root.arrangeMode), "hyprland");
                Undo.offerCommand("displays", qsTr("Displays: %1").arg(root.arrangeMode), root.restoreArgs(snap), qsTr("Undo puts every screen back where it was."));
            }
            root.refresh();
            const next = root.arrangeQueued;
            root.arrangeQueued = "";
            if (next !== "")
                root.applyMode(next);
        }
    }

    ClippingRectangle {
        id: clipRect

        anchors.fill: parent
        anchors.margins: Appearance.padding.normal
        anchors.leftMargin: 0
        anchors.rightMargin: Appearance.padding.normal
        radius: border.innerRadius
        color: "transparent"

        StyledFlickable {
            id: flick

            anchors.fill: parent
            anchors.margins: Appearance.padding.large + Appearance.padding.normal
            anchors.leftMargin: Appearance.padding.large
            anchors.rightMargin: Appearance.padding.large
            flickableDirection: Flickable.VerticalFlick
            contentHeight: content.implicitHeight

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: flick
            }

            ColumnLayout {
                id: content

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: Appearance.spacing.large

                PaneHeader {
                    paneId: "displays"
                }

                // ── Safe Apply 15-second confirmation & auto-rollback banner ──
                StyledRect {
                    id: safetyBanner

                    visible: root.safetyActive
                    Layout.fillWidth: true
                    implicitHeight: safetyCol.implicitHeight + Appearance.padding.normal * 2
                    radius: Appearance.rounding.small
                    color: Signal.palette.signalWell
                    border.width: 2
                    border.color: Signal.palette.signal

                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: qsTr("Keep these display settings? Reverting in %1 seconds").arg(root.countdownSeconds)

                    ColumnLayout {
                        id: safetyCol

                        anchors.fill: parent
                        anchors.margins: Appearance.padding.normal
                        spacing: Appearance.spacing.small

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            Glyph {
                                name: "alert-triangle"
                                color: Signal.palette.signal
                                font.pointSize: Appearance.font.size.large
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    Layout.fillWidth: true
                                    text: qsTr("Keep these display settings? Reverting in %1 s").arg(root.countdownSeconds)
                                    font.weight: Appearance.font.weight.strong
                                    color: Signal.palette.onSignalWell
                                    wrapMode: Text.WordWrap
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: qsTr("If your screen looks wrong or blank, wait %1 s for automatic recovery.").arg(root.countdownSeconds)
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.onSignalWell
                                    wrapMode: Text.WordWrap
                                }
                            }

                            TextButton {
                                text: qsTr("Revert now")
                                type: TextButton.Tonal
                                onClicked: root.rollbackNow()
                            }

                            TextButton {
                                text: qsTr("Keep changes")
                                type: TextButton.Filled
                                onClicked: root.confirmSafetyChanges()
                            }
                        }

                        // Countdown bar
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 3
                            radius: Appearance.rounding.small
                            color: Qt.alpha(Signal.palette.signal, 0.25)

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(0, parent.width * (root.countdownSeconds / 15))
                                radius: Appearance.rounding.small
                                color: Signal.palette.signal

                                Behavior on width {
                                    enabled: Choreography.animated
                                    MotionAnim {
                                        kind: "standard"
                                        speed: "brief"
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Crash / Reload Pending-Rollback Recovery Banner ──────────
                StyledRect {
                    id: recoveryBanner

                    visible: root.recoveryPending !== null && !root.safetyActive
                    Layout.fillWidth: true
                    implicitHeight: recoveryRow.implicitHeight + Appearance.padding.normal * 2
                    radius: Appearance.rounding.small
                    color: Signal.palette.cueWell
                    border.width: 2
                    border.color: Signal.palette.cue

                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: qsTr("Previous unconfirmed display change found")

                    RowLayout {
                        id: recoveryRow

                        anchors.fill: parent
                        anchors.margins: Appearance.padding.normal
                        spacing: Appearance.spacing.normal

                        Glyph {
                            name: "history"
                            color: Signal.palette.cue
                            font.pointSize: Appearance.font.size.large
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Previous unconfirmed display change")
                                font.weight: Appearance.font.weight.strong
                                color: Signal.palette.onCueWell
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("“%1” was interrupted before confirmation. Restore the saved snapshot or dismiss.").arg(root.recoveryPending?.label || qsTr("Display configuration"))
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.onCueWell
                                wrapMode: Text.WordWrap
                            }
                        }

                        TextButton {
                            text: qsTr("Dismiss")
                            type: TextButton.Text
                            onClicked: root.dismissRecovery()
                        }

                        TextButton {
                            text: qsTr("Restore snapshot")
                            type: TextButton.Filled
                            onClicked: root.restoreFromRecovery()
                        }
                    }
                }

                // ── Interactive Visual Monitor Map ──────────────────────────
                ChannelPanel {
                    title: qsTr("Arrangement")
                    readoutAvailable: root.visualOutputs.length > 0
                    readout: root.visualOutputs.length > 1 ? qsTr("%1 outputs").arg(root.visualOutputs.length) : qsTr("single output")

                    StyledRect {
                        id: map

                        readonly property real pad: Appearance.padding.large + 8
                        readonly property real minX: root.visualOutputs.length > 0 ? Math.min(...root.visualOutputs.map(o => o.x)) : 0
                        readonly property real minY: root.visualOutputs.length > 0 ? Math.min(...root.visualOutputs.map(o => o.y)) : 0
                        readonly property real spanX: root.visualOutputs.length > 0 ? Math.max(1, Math.max(...root.visualOutputs.map(o => o.x + (o.logicalWidth ?? o.width))) - minX) : 1
                        readonly property real spanY: root.visualOutputs.length > 0 ? Math.max(1, Math.max(...root.visualOutputs.map(o => o.y + (o.logicalHeight ?? o.height))) - minY) : 1
                        readonly property real k: Math.min((width - pad * 2) / spanX, (height - pad * 2) / spanY)

                        Layout.fillWidth: true
                        implicitHeight: 208
                        visible: root.visualOutputs.length > 0
                        radius: Appearance.rounding.small
                        color: Signal.palette.sunken
                        border.width: 1
                        border.color: Signal.palette.rule
                        clip: true

                        Accessible.role: Accessible.Graphic
                        Accessible.name: qsTr("Display arrangement: %1").arg(root.visualOutputs.map(o => `${o.name} ${o.width}×${o.height} at ${o.x},${o.y}`).join("; "))

                        Repeater {
                            model: root.visualOutputs

                            delegate: StyledRect {
                                id: tile

                                required property var modelData
                                required property int index

                                readonly property bool selected: modelData.name === (root.selectedOutput?.name ?? "")
                                readonly property bool isPrimary: !!modelData.primary || modelData.focused || (modelData.x === 0 && modelData.y === 0)
                                readonly property real logicalW: modelData.logicalWidth ?? modelData.width
                                readonly property real logicalH: modelData.logicalHeight ?? modelData.height
                                readonly property real baseX: map.pad + (modelData.x - map.minX) * map.k + (map.width - map.pad * 2 - map.spanX * map.k) / 2
                                readonly property real baseY: map.pad + (modelData.y - map.minY) * map.k + (map.height - map.pad * 2 - map.spanY * map.k) / 2
                                readonly property int previewX: Math.round(modelData.x + (tileDrag.drag.active ? (x - baseX) / Math.max(0.001, map.k) : 0))
                                readonly property int previewY: Math.round(modelData.y + (tileDrag.drag.active ? (y - baseY) / Math.max(0.001, map.k) : 0))

                                x: baseX
                                y: baseY
                                width: Math.max(76, tile.logicalW * map.k - 2)
                                height: Math.max(54, tile.logicalH * map.k - 2)
                                z: selected || activeFocus ? 3 : 1
                                radius: Appearance.rounding.small
                                color: modelData.disabled ? Signal.palette.panel : (selected ? Signal.palette.signalWell : Signal.palette.raised)
                                border.width: selected ? 2 : 1
                                border.color: selected ? Signal.palette.signal : Signal.palette.ruleStrong
                                opacity: modelData.disabled ? 0.65 : 1.0

                                activeFocusOnTab: true
                                onActiveFocusChanged: {
                                    if (activeFocus)
                                        FocusMode.reportFocus(tileDrag.pressed);
                                }

                                Accessible.role: Accessible.Button
                                Accessible.name: {
                                    const name = tile.modelData.name.length > 0 ? tile.modelData.name : qsTr("Output");
                                    const stateStr = tile.modelData.disabled
                                        ? qsTr("disabled")
                                        : qsTr("%1×%2 at %3,%4").arg(tile.modelData.width).arg(tile.modelData.height).arg(tile.modelData.x).arg(tile.modelData.y);
                                    return tile.isPrimary ? qsTr("%1, primary, %2").arg(name).arg(stateStr) : qsTr("%1, %2").arg(name).arg(stateStr);
                                }

                                Keys.onTabPressed: event => FocusMode.handleTab(tile, event, false)
                                Keys.onBacktabPressed: event => FocusMode.handleTab(tile, event, true)
                                Keys.onReturnPressed: event => {
                                    root.selectedOutputName = tile.modelData.name;
                                    event.accepted = true;
                                }
                                Keys.onEnterPressed: event => {
                                    root.selectedOutputName = tile.modelData.name;
                                    event.accepted = true;
                                }
                                Keys.onSpacePressed: event => {
                                    root.selectedOutputName = tile.modelData.name;
                                    event.accepted = true;
                                }
                                Keys.onLeftPressed: event => {
                                    const step = (event.modifiers & Qt.ShiftModifier) ? 100 : 20;
                                    root.selectedOutputName = tile.modelData.name;
                                    root.nudgeSelected(-step, 0);
                                    event.accepted = true;
                                }
                                Keys.onRightPressed: event => {
                                    const step = (event.modifiers & Qt.ShiftModifier) ? 100 : 20;
                                    root.selectedOutputName = tile.modelData.name;
                                    root.nudgeSelected(step, 0);
                                    event.accepted = true;
                                }
                                Keys.onUpPressed: event => {
                                    const step = (event.modifiers & Qt.ShiftModifier) ? 100 : 20;
                                    root.selectedOutputName = tile.modelData.name;
                                    root.nudgeSelected(0, -step);
                                    event.accepted = true;
                                }
                                Keys.onDownPressed: event => {
                                    const step = (event.modifiers & Qt.ShiftModifier) ? 100 : 20;
                                    root.selectedOutputName = tile.modelData.name;
                                    root.nudgeSelected(0, step);
                                    event.accepted = true;
                                }

                                FocusRing {
                                    radius: tile.radius + 2
                                }

                                Behavior on x {
                                    enabled: !tileDrag.drag.active && Choreography.spatial
                                    MotionAnim {
                                        kind: "settleFast"
                                    }
                                }

                                Behavior on y {
                                    enabled: !tileDrag.drag.active && Choreography.spatial
                                    MotionAnim {
                                        kind: "settleFast"
                                    }
                                }

                                Behavior on width {
                                    enabled: Choreography.spatial
                                    MotionAnim {
                                        kind: "settleFast"
                                    }
                                }

                                Behavior on height {
                                    enabled: Choreography.spatial
                                    MotionAnim {
                                        kind: "settleFast"
                                    }
                                }

                                OnAirBar {
                                    edge: "top"
                                    active: tile.selected
                                }

                                Column {
                                    anchors.centerIn: parent
                                    width: parent.width - 10
                                    spacing: 2

                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        spacing: 4

                                        Glyph {
                                            visible: tile.isPrimary
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: "star"
                                            color: tile.selected ? Signal.palette.signal : Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.small
                                        }

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            mono: true
                                            text: tile.modelData.name.length > 0 ? tile.modelData.name : qsTr("Output")
                                            color: tile.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                            font.pointSize: Appearance.font.size.small
                                            font.weight: Appearance.font.weight.strong
                                            elide: Text.ElideRight
                                        }
                                    }

                                    StyledText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        mono: true
                                        tabular: true
                                        text: tile.modelData.disabled
                                            ? qsTr("Disabled")
                                            : `${tile.modelData.width}×${tile.modelData.height}`
                                        color: tile.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                        font.pointSize: Math.max(8, Appearance.font.size.small - 1)
                                    }

                                    StyledText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        mono: true
                                        tabular: true
                                        text: tileDrag.drag.active
                                            ? `${tile.previewX},${tile.previewY}`
                                            : `${isNaN(tile.modelData.scale) ? "1.0" : Number(tile.modelData.scale).toFixed(2)}× · ${root.transformLabel(tile.modelData.transform ?? 0)}`
                                        color: tileDrag.drag.active ? Signal.palette.signal : Signal.palette.inkMuted
                                        font.pointSize: Math.max(8, Appearance.font.size.small - 1)
                                    }
                                }

                                MouseArea {
                                    id: tileDrag

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                    drag.target: tile
                                    drag.axis: Drag.XAndYAxis
                                    drag.minimumX: 4
                                    drag.maximumX: Math.max(4, map.width - tile.width - 4)
                                    drag.minimumY: 4
                                    drag.maximumY: Math.max(4, map.height - tile.height - 4)
                                    onPressed: {
                                        FocusMode.reportPointer();
                                        root.selectedOutputName = tile.modelData.name;
                                        tile.forceActiveFocus(Qt.MouseFocusReason);
                                    }
                                    onReleased: {
                                        const dx = Math.round((tile.x - tile.baseX) / Math.max(0.001, map.k));
                                        const dy = Math.round((tile.y - tile.baseY) / Math.max(0.001, map.k));
                                        if (Math.abs(dx) >= 20 || Math.abs(dy) >= 20) {
                                            const nx = Math.round((tile.modelData.x + dx) / 10) * 10;
                                            const ny = Math.round((tile.modelData.y + dy) / 10) * 10;
                                            tile.x = Qt.binding(() => tile.baseX);
                                            tile.y = Qt.binding(() => tile.baseY);
                                            root.applyOutputConfig(tile.modelData.name, { x: nx, y: ny }, qsTr("Move %1 to %2,%3").arg(tile.modelData.name).arg(nx).arg(ny));
                                        } else {
                                            tile.x = Qt.binding(() => tile.baseX);
                                            tile.y = Qt.binding(() => tile.baseY);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Position & Snap Controls for selected monitor
                    SettingRow {
                        visible: root.selectedOutput !== null
                        label: root.selectedOutput ? qsTr("Position · %1").arg(root.selectedOutput.name) : qsTr("Position")
                        description: root.selectedOutput ? qsTr("Drag on the map, use arrow keys (±20 px / Shift ±100 px), or snap/nudge (%1,%2). Safe Apply auto-reverts in 15 s if unconfirmed.").arg(root.selectedOutput.x).arg(root.selectedOutput.y) : ""

                        below: [
                            Flow {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                TextButton {
                                    text: qsTr("Snap left")
                                    type: TextButton.Tonal
                                    onClicked: root.snapSelectedTo("left")
                                }

                                TextButton {
                                    text: qsTr("Snap right")
                                    type: TextButton.Tonal
                                    onClicked: root.snapSelectedTo("right")
                                }

                                TextButton {
                                    text: qsTr("Snap above")
                                    type: TextButton.Tonal
                                    onClicked: root.snapSelectedTo("above")
                                }

                                TextButton {
                                    text: qsTr("Snap below")
                                    type: TextButton.Tonal
                                    onClicked: root.snapSelectedTo("below")
                                }

                                TextButton {
                                    text: qsTr("← 100")
                                    type: TextButton.Text
                                    onClicked: root.nudgeSelected(-100, 0)
                                }

                                TextButton {
                                    text: qsTr("→ 100")
                                    type: TextButton.Text
                                    onClicked: root.nudgeSelected(100, 0)
                                }

                                TextButton {
                                    text: qsTr("↑ 100")
                                    type: TextButton.Text
                                    onClicked: root.nudgeSelected(0, -100)
                                }

                                TextButton {
                                    text: qsTr("↓ 100")
                                    type: TextButton.Text
                                    onClicked: root.nudgeSelected(0, 100)
                                }
                            }
                        ]
                    }

                    SettingRow {
                        label: qsTr("Arrange displays")
                        description: qsTr("Apply a multi-display layout with 15 s Safe Apply confirmation.")

                        below: [
                            Flow {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                Repeater {
                                    model: [
                                        { "mode": "extend-right", "label": qsTr("Extend right") },
                                        { "mode": "extend-left", "label": qsTr("Extend left") },
                                        { "mode": "extend-above", "label": qsTr("Extend above") },
                                        { "mode": "extend-below", "label": qsTr("Extend below") },
                                        { "mode": "mirror", "label": qsTr("Mirror") },
                                        { "mode": "internal-only", "label": qsTr("Internal only") },
                                        { "mode": "external-only", "label": qsTr("External only") }
                                    ]

                                    delegate: TextButton {
                                        required property var modelData

                                        text: modelData.label
                                        type: TextButton.Tonal
                                        disabled: Compositor.isNiri && modelData.mode === "mirror"
                                        onClicked: root.applyMode(modelData.mode)
                                    }
                                }
                            },
                            StyledText {
                                Layout.fillWidth: true
                                visible: root.actionText !== ""
                                text: root.actionText
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                                wrapMode: Text.Wrap
                            }
                        ]
                    }
                }

                // ── Selected Output Controls & Inventory ──────────────────────
                ChannelPanel {
                    title: qsTr("Outputs")
                    readoutAvailable: root.visualOutputs.length > 0
                    readout: qsTr("%1 connected").arg(root.visualOutputs.length)

                    Repeater {
                        model: root.visualOutputs

                        delegate: SettingRow {
                            id: outputRow

                            required property var modelData
                            readonly property bool isSelected: modelData.name === (root.selectedOutput?.name ?? "")
                            readonly property bool isPrimary: !!modelData.primary

                            label: modelData.name.length > 0 ? modelData.name : qsTr("Unnamed output")
                            description: {
                                const m = modelData.model.length > 0 ? modelData.model : qsTr("model unavailable");
                                return outputRow.isPrimary ? qsTr("%1 · Primary").arg(m) : m;
                            }

                            TextButton {
                                visible: !outputRow.modelData.disabled && (Compositor.isHyprland || Compositor.isNiri || Compositor.supports("outputManagement"))
                                text: outputRow.isPrimary ? qsTr("Primary") : qsTr("Set primary")
                                type: outputRow.isPrimary ? TextButton.Filled : TextButton.Tonal
                                disabled: outputRow.isPrimary && outputRow.modelData.x === 0 && outputRow.modelData.y === 0
                                onClicked: root.setPrimaryOutput(outputRow.modelData.name)
                            }

                            TextButton {
                                text: outputRow.isSelected ? qsTr("Selected") : qsTr("Select")
                                type: outputRow.isSelected ? TextButton.Filled : TextButton.Tonal
                                onClicked: root.selectedOutputName = outputRow.modelData.name
                            }

                            below: [
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 4
                                    columnSpacing: Appearance.spacing.normal
                                    rowSpacing: Appearance.spacing.small

                                    Instruments.Readout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        label: qsTr("Resolution")
                                        value: outputRow.modelData.width > 0 ? `${outputRow.modelData.width}×${outputRow.modelData.height}` : ""
                                        unit: "px"
                                        valueSize: Appearance.font.size.large
                                    }

                                    Instruments.Readout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        label: qsTr("Refresh")
                                        value: isNaN(outputRow.modelData.hz) ? "" : outputRow.modelData.hz.toFixed(2)
                                        unit: "Hz"
                                        valueSize: Appearance.font.size.large
                                    }

                                    Instruments.Readout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        label: qsTr("Scale")
                                        value: isNaN(outputRow.modelData.scale) ? "" : outputRow.modelData.scale.toFixed(2)
                                        unit: "×"
                                        valueSize: Appearance.font.size.large
                                    }

                                    Instruments.Readout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        label: qsTr("Position")
                                        value: `${outputRow.modelData.x},${outputRow.modelData.y}`
                                        unit: ""
                                        valueSize: Appearance.font.size.large
                                    }
                                }
                            ]
                        }
                    }

                    // Per-output Safe Apply controls for the selected monitor
                    SettingRow {
                        visible: root.selectedOutput !== null && (Compositor.isHyprland || Compositor.isNiri || Compositor.supports("outputManagement"))
                        label: root.selectedOutput ? qsTr("Scale & Orientation · %1").arg(root.selectedOutput.name) : qsTr("Scale & Orientation")
                        description: qsTr("Changes enter a 15-second Safe Apply window with automatic rollback.")

                        below: [
                            Flow {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                Repeater {
                                    model: [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

                                    delegate: TextButton {
                                        required property real modelData
                                        readonly property bool active: root.selectedOutput && Math.abs((root.selectedOutput.scale ?? 1) - modelData) < 0.02

                                        text: `${modelData}×`
                                        type: active ? TextButton.Filled : TextButton.Tonal
                                        onClicked: {
                                            if (root.selectedOutput)
                                                root.applyOutputConfig(root.selectedOutput.name, { scale: modelData }, qsTr("%1 scale %2×").arg(root.selectedOutput.name).arg(modelData));
                                        }
                                    }
                                }

                                Repeater {
                                    model: [
                                        { "t": 0, "label": "0°" },
                                        { "t": 1, "label": "90°" },
                                        { "t": 2, "label": "180°" },
                                        { "t": 3, "label": "270°" }
                                    ]

                                    delegate: TextButton {
                                        required property var modelData
                                        readonly property bool active: root.selectedOutput && (root.selectedOutput.transform ?? 0) === modelData.t

                                        text: modelData.label
                                        type: active ? TextButton.Filled : TextButton.Tonal
                                        onClicked: {
                                            if (root.selectedOutput)
                                                root.applyOutputConfig(root.selectedOutput.name, { transform: modelData.t }, qsTr("%1 orientation %2").arg(root.selectedOutput.name).arg(modelData.label));
                                        }
                                    }
                                }

                                TextButton {
                                    visible: root.selectedOutput !== null && (root.selectedOutput.disabled || root.activeOutputCount > 1)
                                    text: root.selectedOutput?.disabled ? qsTr("Enable output") : qsTr("Disable output")
                                    type: TextButton.Text
                                    onClicked: {
                                        if (root.selectedOutput) {
                                            const nextDisabled = !root.selectedOutput.disabled;
                                            root.applyOutputConfig(root.selectedOutput.name, { disabled: nextDisabled }, nextDisabled ? qsTr("Disable %1").arg(root.selectedOutput.name) : qsTr("Enable %1").arg(root.selectedOutput.name));
                                        }
                                    }
                                }
                            }
                        ]
                    }

                    SettingRow {
                        visible: root.visualOutputs.length === 0
                        label: qsTr("No displays reported")
                        description: root.statusText
                    }
                }

                // ── Display Profiles & Drop-in Persistence ───────────────────
                DisplayProfilesPanel {
                    id: profilesPanel

                    currentTopologyKey: root.topologyKey
                    onRequestProfileApply: (profileId, profileLabel) => root.applyDisplayProfile(profileId, profileLabel)
                }

                ChannelPanel {
                    title: qsTr("Brightness")
                    readoutAvailable: root.brightnessAvailable
                    readout: root.brightnessAvailable ? qsTr("%1 %").arg(Math.round(root.brightness)) : ""

                    SettingRow {
                        label: qsTr("Backlight")
                        description: root.brightnessAvailable
                            ? qsTr("Adjusts your built-in display backlight.")
                            : root.brightnessText

                        below: [
                            SliderInput {
                                Layout.fillWidth: true
                                visible: root.brightnessAvailable
                                label: qsTr("Brightness")
                                value: root.brightness
                                from: 0
                                to: 100
                                stepSize: 1
                                decimals: 0
                                suffix: "%"
                                enabled: root.brightnessAvailable
                                validator: IntValidator {
                                    bottom: 0
                                    top: 100
                                }
                                onValueModified: newValue => {
                                    root.brightness = newValue;
                                    brightnessTimer.restart();
                                }
                            }
                        ]
                    }
                }

                AdvancedDisclosure {
                    title: qsTr("Advanced display modes, VRR, HDR & tiling")
                    summary: qsTr("Per-output refresh rates, variable refresh rate, HDR colour, and compositor layout")
                    session: root.session
                    sectionId: "compositor-layout"
                    matchSections: ["displays-advanced"]

                    ChannelPanel {
                        visible: root.selectedOutput !== null
                        title: qsTr("Per-output modes, VRR & HDR")
                        readoutAvailable: root.selectedOutput !== null
                        readout: root.selectedOutput?.name ?? ""

                        // Grouped & deduplicated resolutions + refresh rates (full list, no truncation)
                        SettingRow {
                            visible: root.selectedOutput !== null && (root.selectedModeGroups.resolutions?.length ?? 0) > 0
                            label: qsTr("Modes · %1").arg(root.selectedOutput?.name ?? "")
                            description: qsTr("All supported compositor resolutions and refresh rates for the selected display.")

                            below: [
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: Appearance.spacing.small

                                        Repeater {
                                            model: root.selectedModeGroups.resolutions ?? []

                                            delegate: TextButton {
                                                required property var modelData
                                                readonly property bool currentGroup: modelData.key === root.activeModeResKey

                                                text: modelData.active ? qsTr("%1 (active)").arg(modelData.label) : modelData.label
                                                type: modelData.active ? TextButton.Filled : (currentGroup ? TextButton.Filled : TextButton.Tonal)
                                                onClicked: {
                                                    root._selectedModeResKey = modelData.key;
                                                    const rates = modelData.rates ?? [];
                                                    if (rates.length > 0 && root.selectedOutput && !modelData.active) {
                                                        const chosen = rates[0];
                                                        root.applyOutputConfig(root.selectedOutput.name, {
                                                            width: modelData.width,
                                                            height: modelData.height,
                                                            hz: chosen.hz,
                                                            exactMode: chosen.modeStr
                                                        }, qsTr("%1 mode %2").arg(root.selectedOutput.name).arg(chosen.modeStr));
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        visible: root.activeModeRates.length > 0
                                        spacing: Appearance.spacing.small

                                        Repeater {
                                            model: root.activeModeRates

                                            delegate: TextButton {
                                                required property var modelData

                                                text: modelData.active ? qsTr("%1 (active)").arg(modelData.label) : modelData.label
                                                type: modelData.active ? TextButton.Filled : TextButton.Tonal
                                                onClicked: {
                                                    const resGroup = (root.selectedModeGroups.resolutions ?? []).find(g => g.key === root.activeModeResKey);
                                                    if (resGroup && root.selectedOutput) {
                                                        root.applyOutputConfig(root.selectedOutput.name, {
                                                            width: resGroup.width,
                                                            height: resGroup.height,
                                                            hz: modelData.hz,
                                                            exactMode: modelData.modeStr
                                                        }, qsTr("%1 mode %2").arg(root.selectedOutput.name).arg(modelData.modeStr));
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            ]
                        }

                        // DSP-01: Capability-gated Variable Refresh Rate (VRR)
                        SettingRow {
                            visible: root.selectedOutput !== null && !root.selectedOutput.disabled && (Compositor.isHyprland || Compositor.isNiri || Compositor.supports("outputManagement"))
                            label: qsTr("Variable refresh rate (VRR) · %1").arg(root.selectedOutput?.name ?? "")
                            description: root.selectedOutput?.vrrSupported
                                ? qsTr("Adaptive sync mode routed through 15 s Safe Apply.")
                                : qsTr("Unavailable — this output does not report VRR support.")

                            SegmentedControl {
                                visible: root.selectedOutput?.vrrSupported === true && Compositor.isHyprland
                                accessibleName: qsTr("Hyprland VRR mode")
                                model: [qsTr("Off"), qsTr("On"), qsTr("Fullscreen")]
                                currentIndex: Math.max(0, Math.min(2, Number(root.selectedOutput?.vrrMode ?? 0)))
                                onActivated: index => {
                                    if (root.selectedOutput) {
                                        const labels = [qsTr("Off"), qsTr("On"), qsTr("Fullscreen")];
                                        root.applyOutputConfig(root.selectedOutput.name, { vrrMode: index }, qsTr("%1 VRR %2").arg(root.selectedOutput.name).arg(labels[index]));
                                    }
                                }
                            }

                            SegmentedControl {
                                visible: root.selectedOutput?.vrrSupported === true && Compositor.isNiri
                                accessibleName: qsTr("Niri VRR mode")
                                model: [qsTr("Off"), qsTr("On"), qsTr("On-demand")]
                                currentIndex: {
                                    const m = String(root.selectedOutput?.vrrMode ?? "off");
                                    return m === "on-demand" ? 2 : (m === "on" ? 1 : 0);
                                }
                                onActivated: index => {
                                    if (root.selectedOutput) {
                                        const modes = ["off", "on", "on-demand"];
                                        root.applyOutputConfig(root.selectedOutput.name, { vrrMode: modes[index] }, qsTr("%1 VRR %2").arg(root.selectedOutput.name).arg(modes[index]));
                                    }
                                }
                            }

                            StyledText {
                                visible: root.selectedOutput?.vrrSupported !== true
                                mono: true
                                text: qsTr("Unavailable")
                                color: Signal.palette.inkMuted
                            }
                        }

                        // DSP-01: Capability-gated HDR / 10-bit & SDR tuning
                        SettingRow {
                            visible: root.selectedOutput !== null && !root.selectedOutput.disabled && (Compositor.isHyprland || Compositor.isNiri || Compositor.supports("outputManagement"))
                            label: qsTr("HDR & 10-bit color · %1").arg(root.selectedOutput?.name ?? "")
                            description: {
                                if (root.selectedOutput?.hdrSupported)
                                    return qsTr("Wide dynamic range and 10-bit pixel format routed through 15 s Safe Apply.");
                                if (Compositor.isNiri)
                                    return qsTr("HDR unavailable on this Niri session");
                                return qsTr("HDR unavailable on this output or compositor version.");
                            }

                            StyledText {
                                visible: root.selectedOutput?.hdrSupported !== true
                                mono: true
                                text: qsTr("Unavailable")
                                color: Signal.palette.inkMuted
                            }

                            below: [
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    visible: root.selectedOutput?.hdrSupported === true
                                    spacing: Appearance.spacing.small

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: Appearance.spacing.small

                                        TextButton {
                                            text: root.selectedOutput?.tenBit ? qsTr("10-bit: On") : qsTr("10-bit: Off")
                                            type: root.selectedOutput?.tenBit ? TextButton.Filled : TextButton.Tonal
                                            onClicked: {
                                                if (root.selectedOutput) {
                                                    const next10 = !root.selectedOutput.tenBit;
                                                    root.applyOutputConfig(root.selectedOutput.name, { tenBit: next10 }, qsTr("%1 10-bit %2").arg(root.selectedOutput.name).arg(next10 ? qsTr("on") : qsTr("off")));
                                                }
                                            }
                                        }

                                        TextButton {
                                            text: root.selectedOutput?.hdr ? qsTr("HDR: On") : qsTr("HDR: Off")
                                            type: root.selectedOutput?.hdr ? TextButton.Filled : TextButton.Tonal
                                            onClicked: {
                                                if (root.selectedOutput) {
                                                    const nextHdr = !root.selectedOutput.hdr;
                                                    root.applyOutputConfig(root.selectedOutput.name, {
                                                        colorManagementPreset: nextHdr ? "hdr" : "srgb",
                                                        tenBit: nextHdr ? true : root.selectedOutput.tenBit
                                                    }, qsTr("%1 HDR %2").arg(root.selectedOutput.name).arg(nextHdr ? qsTr("on") : qsTr("off")));
                                                }
                                            }
                                        }
                                    }

                                    SliderInput {
                                        Layout.fillWidth: true
                                        visible: root.selectedOutput?.hdr === true
                                        label: qsTr("SDR brightness")
                                        value: root.selectedOutput?.sdrBrightness ?? 1.0
                                        from: 0.5
                                        to: 2.0
                                        stepSize: 0.05
                                        decimals: 2
                                        suffix: "×"
                                        validator: DoubleValidator {
                                            bottom: 0.5
                                            top: 2.0
                                            decimals: 2
                                        }
                                        onValueModified: newValue => {
                                            if (root.selectedOutput) {
                                                sdrTimer.targetOutput = root.selectedOutput.name;
                                                sdrTimer.pendingPatch = {
                                                    sdrBrightness: newValue,
                                                    colorManagementPreset: root.selectedOutput.colorManagementPreset || "hdr",
                                                    tenBit: true
                                                };
                                                sdrTimer.summary = qsTr("%1 SDR brightness %2×").arg(root.selectedOutput.name).arg(newValue.toFixed(2));
                                                sdrTimer.restart();
                                            }
                                        }
                                    }

                                    SliderInput {
                                        Layout.fillWidth: true
                                        visible: root.selectedOutput?.hdr === true
                                        label: qsTr("SDR saturation")
                                        value: root.selectedOutput?.sdrSaturation ?? 1.0
                                        from: 0.5
                                        to: 2.0
                                        stepSize: 0.05
                                        decimals: 2
                                        suffix: "×"
                                        validator: DoubleValidator {
                                            bottom: 0.5
                                            top: 2.0
                                            decimals: 2
                                        }
                                        onValueModified: newValue => {
                                            if (root.selectedOutput) {
                                                sdrTimer.targetOutput = root.selectedOutput.name;
                                                sdrTimer.pendingPatch = {
                                                    sdrSaturation: newValue,
                                                    colorManagementPreset: root.selectedOutput.colorManagementPreset || "hdr",
                                                    tenBit: true
                                                };
                                                sdrTimer.summary = qsTr("%1 SDR saturation %2×").arg(root.selectedOutput.name).arg(newValue.toFixed(2));
                                                sdrTimer.restart();
                                            }
                                        }
                                    }
                                }
                            ]
                        }
                    }

                    ChannelPanel {
                        title: qsTr("Compositor")
                        readoutAvailable: root.layoutCurrent !== ""
                        readout: root.layoutCurrent

                        SettingRow {
                            visible: root.layoutCurrent === ""
                            label: qsTr("Unavailable on this session")
                            description: qsTr("Layout and animation controls need the Hyprland backend; nothing is faked.")
                        }

                        SettingRow {
                            visible: root.layoutCurrent !== ""
                            label: qsTr("Layout")

                            SegmentedControl {
                                accessibleName: qsTr("Compositor layout")
                                model: ["scrolling", "dwindle", "master"]
                                currentIndex: Math.max(0, model.indexOf(root.layoutCurrent))
                                onActivated: index => root.applyLayout(model[index])
                            }

                            TextButton {
                                text: qsTr("Restore")
                                type: TextButton.Text
                                onClicked: root.restoreCompositor("layout")
                            }
                        }

                        SettingRow {
                            visible: root.layoutCurrent !== "" && root.animProfiles.length > 0
                            label: qsTr("Animation profile")

                            SegmentedControl {
                                accessibleName: qsTr("Animation profile")
                                model: root.animProfiles
                                currentIndex: Math.max(0, root.animProfiles.indexOf(root.animCurrent))
                                onActivated: index => root.applyAnimProfile(root.animProfiles[index])
                            }

                            TextButton {
                                text: qsTr("Restore")
                                type: TextButton.Text
                                onClicked: root.restoreCompositor("animations")
                            }
                        }

                        SettingRow {
                            visible: root.layoutCurrent !== "" && root.compositorText !== ""
                            label: root.compositorText
                        }
                    }
                }
            }
        }
    }

    InnerBorder {
        id: border

        leftThickness: 0
        rightThickness: Appearance.padding.normal
    }
}
