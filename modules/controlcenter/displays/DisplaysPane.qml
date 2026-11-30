pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.motion
import Quickshell
import qs.modules.instruments as Instruments
import qs.components.containers
import qs.config
import qs.services
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Displays: real monitor inventory, interactive visual monitor
// map with selection/drag/snap positioning, per-output mode/scale/orientation
// adjustments (Hyprland & Niri), and Safe Apply with a 15-second confirmation
// countdown and automatic rollback to the pre-change snapshot.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    property var monitors: []
    property var hyprMonitors: []
    property string selectedOutputName: ""
    property string statusText: qsTr("Reading displays…")
    property string actionText: ""
    property real brightness: 50
    property string brightnessText: qsTr("Reading brightness…")
    property bool brightnessAvailable: false
    property string layoutCurrent: ""
    property string compositorText: ""
    property var animProfiles: []
    property string animCurrent: ""

    // Safe Apply 15-second confirmation & automatic rollback state
    property bool safetyActive: false
    property int countdownSeconds: 15
    property var _safetySnapshot: []
    property string _safetyLabel: ""
    property string _safetyBackend: ""

    // Real output inventory: Quickshell's screens (compositor-agnostic geometry)
    // joined with the active compositor backend's metadata for refresh rate
    // and scale (Hyprland or Niri). A field the session does not report stays
    // empty and renders as an em dash, never as a guess.
    readonly property var outputs: Quickshell.screens.map((s, idx) => {
        const meta = Compositor.outputMetadataFor(s);
        const hm = root.hyprMonitors.find(m => m.name === s.name) ?? null;
        return {
            "name": s.name,
            "model": s.model || (hm?.description ?? ""),
            "width": s.width,
            "height": s.height,
            "x": s.x,
            "y": s.y,
            "hz": meta.hz,
            "scale": meta.scale,
            "transform": hm ? Number(hm.transform ?? 0) : 0,
            "disabled": hm ? !!hm.disabled : false,
            "focused": hm ? !!hm.focused : (idx === 0),
            "availableModes": hm?.availableModes ?? []
        };
    })

    // Visual map includes disabled Hyprland outputs when known so users can
    // inspect and re-enable them.
    readonly property var visualOutputs: {
        const list = root.outputs.slice();
        if (Compositor.isHyprland && root.hyprMonitors.length > 0) {
            for (const hm of root.hyprMonitors) {
                if (!list.some(o => o.name === hm.name)) {
                    list.push({
                        "name": hm.name,
                        "model": hm.description ?? "",
                        "width": Number(hm.width ?? 1920),
                        "height": Number(hm.height ?? 1080),
                        "x": Number(hm.x ?? 0),
                        "y": Number(hm.y ?? 0),
                        "hz": Number(hm.refreshRate ?? 60),
                        "scale": Number(hm.scale ?? 1),
                        "transform": Number(hm.transform ?? 0),
                        "disabled": !!hm.disabled,
                        "focused": !!hm.focused,
                        "availableModes": hm.availableModes ?? []
                    });
                }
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

    onOutputsChanged: {
        if (root.selectedOutputName === "" && root.outputs.length > 0)
            root.selectedOutputName = root.outputs[0].name;
    }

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

    // ---- Safe Apply & 15-second automatic rollback --------------------------

    function captureSnapshot(): var {
        if (Compositor.isHyprland && root.hyprMonitors.length > 0)
            return JSON.parse(JSON.stringify(root.hyprMonitors));
        return root.visualOutputs.map(o => ({
            "name": o.name,
            "width": o.width,
            "height": o.height,
            "refreshRate": isNaN(o.hz) ? 60 : o.hz,
            "x": o.x,
            "y": o.y,
            "scale": isNaN(o.scale) ? 1 : o.scale,
            "transform": o.transform ?? 0,
            "disabled": !!o.disabled
        }));
    }

    function startSafetyConfirmation(snap: var, label: string, backend: string): void {
        root._safetySnapshot = snap;
        root._safetyLabel = label;
        root._safetyBackend = backend;
        root.countdownSeconds = 15;
        root.safetyActive = true;
        safetyTimer.restart();
    }

    function confirmSafetyChanges(): void {
        safetyTimer.stop();
        const snap = root._safetySnapshot;
        const label = root._safetyLabel;
        const backend = root._safetyBackend;
        root.safetyActive = false;
        root._safetySnapshot = [];
        root._safetyLabel = "";
        root._safetyBackend = "";
        if (backend === "hyprland" && snap.length > 0)
            Undo.offerCommand("displays", label || qsTr("Display configuration"), root.restoreArgs(snap), qsTr("Undo puts every screen back where it was."));
        root.actionText = qsTr("Display configuration kept.");
    }

    function niriRestoreBatch(snap: var): var {
        const cmds = [];
        for (const m of snap) {
            if (m.disabled) {
                cmds.push(`niri msg output ${m.name} off`);
            } else {
                cmds.push(`niri msg output ${m.name} on`);
                cmds.push(`niri msg output ${m.name} position set ${Math.round(m.x)} ${Math.round(m.y)}`);
                if (m.scale > 0)
                    cmds.push(`niri msg output ${m.name} scale ${Number(m.scale)}`);
            }
        }
        return ["sh", "-c", cmds.join(" ; ")];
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
        if (!snap || snap.length === 0)
            return;
        Quickshell.execDetached(root.rollbackArgs(snap, backend));
    }

    Timer {
        id: safetyTimer

        interval: 1000
        repeat: true
        running: root.safetyActive && root.visible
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

        if (Compositor.isHyprland) {
            const kw = nextDisabled
                ? `keyword monitor ${outputName},disable`
                : `keyword monitor ${outputName},${nextW}x${nextH}@${Number(nextHz).toFixed(2)},${nextX}x${nextY},${Number(nextScale)}${nextTransform !== 0 ? `,transform,${nextTransform}` : ""}`;
            applyOutProc.label = summary;
            applyOutProc.backend = "hyprland";
            applyOutProc.snap = snap;
            applyOutProc.command = ["hyprctl", "--batch", kw];
            applyOutProc.running = true;
            root.actionText = qsTr("Applying %1…").arg(summary);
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
                if (patch.width !== undefined || patch.height !== undefined || patch.hz !== undefined)
                    cmds.push(["niri", "msg", "output", outputName, "mode", `${nextW}x${nextH}@${Number(nextHz).toFixed(3)}`]);
                if (patch.transform !== undefined) {
                    const niriTransforms = ["normal", "90", "180", "270"];
                    cmds.push(["niri", "msg", "output", outputName, "transform", niriTransforms[nextTransform] ?? "normal"]);
                }
            }
            if (cmds.length === 0)
                return;
            const joined = cmds.map(argv => argv.map(a => `'${String(a).replace(/'/g, "'\\''")}'`).join(" ")).join(" && ");
            applyOutProc.label = summary;
            applyOutProc.backend = "niri";
            applyOutProc.snap = snap;
            applyOutProc.command = ["sh", "-c", joined];
            applyOutProc.running = true;
            root.actionText = qsTr("Applying %1…").arg(summary);
            return;
        }

        root.actionText = qsTr("Per-output configuration requires Hyprland or Niri.");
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
        if (direction === "left") {
            nx = other.x - o.width;
            ny = other.y;
        } else if (direction === "right") {
            nx = other.x + other.width;
            ny = other.y;
        } else if (direction === "above") {
            nx = other.x;
            ny = other.y - o.height;
        } else if (direction === "below") {
            nx = other.x;
            ny = other.y + other.height;
        }
        root.applyOutputConfig(o.name, { x: nx, y: ny }, qsTr("Snap %1 %2").arg(o.name).arg(direction));
    }

    // An arrangement can blank a screen, so it snapshots first and starts
    // the 15-second confirmation countdown & Undo offer.
    property string arrangeMode: ""
    property string arrangeQueued: ""
    property var arrangeSnap: []
    // One `monitors set` per choice, whichever of the snapshot and the guard
    // timer comes first.
    property bool arrangeStarted: false

    function applyMode(mode: string): void {
        if (!Compositor.isHyprland) {
            root.actionText = qsTr("Display arrangement requires Hyprland.");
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

    // The arrangement itself never waits on the safety copy: when hyprctl
    // cannot start (another compositor), apply without Undo after a moment.
    function proceedArrange(): void {
        snapGuard.stop();
        if (root.arrangeStarted || setProc.running)
            return;
        root.arrangeStarted = true;
        setProc.out = "";
        setProc.command = ["horneroctl", "hypr", "monitors", "set", root.arrangeMode, "--yes", "--json"];
        setProc.running = true;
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
        return `keyword monitor ${m.name},${m.width}x${m.height}@${refresh},${m.x}x${m.y},${m.scale}${transform}${mirror}`;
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

    Timer {
        id: brightnessTimer

        interval: 400
        onTriggered: root.setBrightness(root.brightness)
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
                Undo.report("displays", qsTr("Display setting was not changed"), qsTr("The compositor rejected the display command."));
                root.actionText = qsTr("Failed to apply %1.").arg(applyOutProc.label);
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
            // Too late for this choice: it already applied without Undo.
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
                root.actionText = qsTr("The arrangement command did not answer. Check: horneroctl hypr monitors status");
            }
            const snap = root.arrangeSnap;
            if (!ok) {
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
                        readonly property real spanX: root.visualOutputs.length > 0 ? Math.max(1, Math.max(...root.visualOutputs.map(o => o.x + o.width)) - minX) : 1
                        readonly property real spanY: root.visualOutputs.length > 0 ? Math.max(1, Math.max(...root.visualOutputs.map(o => o.y + o.height)) - minY) : 1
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
                                readonly property bool isPrimary: modelData.focused || (modelData.x === 0 && modelData.y === 0)
                                readonly property real baseX: map.pad + (modelData.x - map.minX) * map.k + (map.width - map.pad * 2 - map.spanX * map.k) / 2
                                readonly property real baseY: map.pad + (modelData.y - map.minY) * map.k + (map.height - map.pad * 2 - map.spanY * map.k) / 2
                                readonly property int previewX: Math.round(modelData.x + (tileDrag.drag.active ? (x - baseX) / Math.max(0.001, map.k) : 0))
                                readonly property int previewY: Math.round(modelData.y + (tileDrag.drag.active ? (y - baseY) / Math.max(0.001, map.k) : 0))

                                x: baseX
                                y: baseY
                                width: Math.max(76, modelData.width * map.k - 2)
                                height: Math.max(54, modelData.height * map.k - 2)
                                z: selected ? 3 : 1
                                radius: Appearance.rounding.small
                                color: modelData.disabled ? Signal.palette.panel : (selected ? Signal.palette.signalWell : Signal.palette.raised)
                                border.width: selected ? 2 : 1
                                border.color: selected ? Signal.palette.signal : Signal.palette.ruleStrong
                                opacity: modelData.disabled ? 0.65 : 1.0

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
                                    onPressed: root.selectedOutputName = tile.modelData.name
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
                        description: root.selectedOutput ? qsTr("Drag on the map above or snap/nudge coordinates (%1,%2). Safe Apply auto-reverts in 15 s if unconfirmed.").arg(root.selectedOutput.x).arg(root.selectedOutput.y) : ""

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
                        description: qsTr("Applied through horneroctl (Hyprland) with 15 s Safe Apply confirmation.")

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

                            label: modelData.name.length > 0 ? modelData.name : qsTr("Unnamed output")
                            description: modelData.model.length > 0 ? modelData.model : qsTr("model unavailable")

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
                        visible: root.selectedOutput !== null && (Compositor.isHyprland || Compositor.isNiri)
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

                    // Real reported modes (when available from Hyprland)
                    SettingRow {
                        visible: root.selectedOutput !== null && (root.selectedOutput.availableModes?.length ?? 0) > 0
                        label: qsTr("Modes · %1").arg(root.selectedOutput?.name ?? "")
                        description: qsTr("Reported compositor modes for the selected display.")

                        below: [
                            Flow {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                Repeater {
                                    model: (root.selectedOutput?.availableModes ?? []).slice(0, 8)

                                    delegate: TextButton {
                                        required property string modelData

                                        text: modelData
                                        type: TextButton.Tonal
                                        onClicked: {
                                            const m = modelData.match(/^(\d+)x(\d+)@([\d.]+)/);
                                            if (m && root.selectedOutput) {
                                                root.applyOutputConfig(root.selectedOutput.name, {
                                                    width: parseInt(m[1], 10),
                                                    height: parseInt(m[2], 10),
                                                    hz: parseFloat(m[3])
                                                }, qsTr("%1 mode %2").arg(root.selectedOutput.name).arg(modelData));
                                            }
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

                ChannelPanel {
                    title: qsTr("Brightness")
                    readoutAvailable: root.brightnessAvailable
                    readout: root.brightnessAvailable ? qsTr("%1 %").arg(Math.round(root.brightness)) : ""

                    SettingRow {
                        label: qsTr("Backlight")
                        description: root.brightnessText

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

    InnerBorder {
        id: border

        leftThickness: 0
        rightThickness: Appearance.padding.normal
    }
}
