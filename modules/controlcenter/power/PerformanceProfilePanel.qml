pragma ComponentBehavior: Bound

import "../components"
import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Workstation 7 Performance Profiles & sched-ext (SCX) scheduler switcher.
// Consumes `horneroctl --json perf status|list|set` and
// `horneroctl --json perf scheduler status|set|disable` without running
// conflicting scheduler services or auto-rebooting.
ColumnLayout {
    id: root

    property bool loading: false
    property bool busy: false
    property string backendError: ""
    property string actionError: ""
    property string currentProfile: ""
    property string activeScheduler: ""
    property bool schedExtSupported: true
    property bool rebootRequired: false
    property string rebootReason: ""
    property string activeSlice: ""
    property string powerProfile: ""
    property string _rebootStateProfile: ""

    readonly property var fallbackProfiles: [
        { "id": "balanced", "title": qsTr("Balanced"), "scxScheduler": "", "powerProfile": "balanced", "systemdSlice": "user.slice", "requiresRebootForEac": false },
        { "id": "performance", "title": qsTr("Performance"), "scxScheduler": "scx_bpfland", "powerProfile": "performance", "systemdSlice": "user.slice", "requiresRebootForEac": false },
        { "id": "development", "title": qsTr("Development"), "scxScheduler": "scx_rusty", "powerProfile": "balanced", "systemdSlice": "app-agents.slice", "requiresRebootForEac": false },
        { "id": "studio", "title": qsTr("Studio"), "scxScheduler": "scx_lavd", "powerProfile": "performance", "systemdSlice": "app-studio.slice", "requiresRebootForEac": false },
        { "id": "gaming", "title": qsTr("Gaming"), "scxScheduler": "scx_lavd", "powerProfile": "performance", "systemdSlice": "app-games.slice", "requiresRebootForEac": false },
        { "id": "competitive-gaming", "title": qsTr("Competitive Gaming (EAC)"), "scxScheduler": "scx_flash", "powerProfile": "performance", "systemdSlice": "app-games.slice", "requiresRebootForEac": true },
        { "id": "battery", "title": qsTr("Battery"), "scxScheduler": "scx_cosmos", "powerProfile": "power-saver", "systemdSlice": "user.slice", "requiresRebootForEac": false }
    ]
    property var profiles: root.fallbackProfiles
    property var availableSchedulers: ["scx_bpfland", "scx_lavd", "scx_rusty", "scx_flash", "scx_cosmos"]

    spacing: Appearance.spacing.large

    function _parseEnvelope(text: string): var {
        try {
            return JSON.parse(String(text || "").trim());
        } catch (e) {
            return null;
        }
    }

    function _parseArray(val: var): var {
        if (Array.isArray(val))
            return val;
        if (typeof val === "string") {
            const t = val.trim();
            if (t.length === 0)
                return [];
            try {
                const parsed = JSON.parse(t);
                if (Array.isArray(parsed))
                    return parsed;
            } catch (e) {}
            return t.split(",").map(s => s.trim()).filter(s => s.length > 0);
        }
        return [];
    }

    function _parseBool(val: var, fallback: bool): bool {
        if (val === true || val === "true" || val === 1 || val === "1")
            return true;
        if (val === false || val === "false" || val === 0 || val === "0")
            return false;
        return fallback;
    }

    function _isNativeEevdf(sched: string): bool {
        const s = String(sched || "").trim().toLowerCase();
        return s === "" || s === "eevdf" || s === "eevdf (native)";
    }

    function _extractScheduler(d: var): string {
        if (!d || typeof d !== "object")
            return "";
        const scx = String(d.active_scx_scheduler || "").trim();
        if (scx !== "")
            return scx;
        const eff = String(d.effective_scheduler || d.active || d.scheduler || d.scx_scheduler || "").trim();
        if (eff === "eevdf" || eff === "eevdf (native)")
            return "eevdf (native)";
        return eff;
    }

    function _findProfile(profileId: string): var {
        for (let i = 0; i < root.profiles.length; i++) {
            if (root.profiles[i].id === profileId)
                return root.profiles[i];
        }
        return null;
    }

    function refresh(): void {
        if (statusProc.running || listProc.running || schedStatusProc.running || schedListProc.running)
            return;
        root.loading = true;
        root.backendError = "";
        statusProc.running = true;
        listProc.running = true;
        schedStatusProc.running = true;
        schedListProc.running = true;
    }

    function selectProfile(profileId: string): void {
        if (root.busy || profileId === root.currentProfile)
            return;
        const prev = root.currentProfile;
        root.busy = true;
        root.actionError = "";
        mutProc.pendingLabel = qsTr("Performance profile %1").arg(profileId);
        mutProc.undoPrevArgv = prev !== "" ? ["horneroctl", "--json", "perf", "set", prev, "--yes"] : [];
        mutProc.undoSummary = prev !== "" ? qsTr("Undo returns to %1.").arg(prev) : "";
        mutProc.command = ["horneroctl", "--json", "perf", "set", profileId, "--yes"];
        mutProc.running = true;
    }

    function setScheduler(schedId: string): void {
        if (root.busy || schedId === root.activeScheduler)
            return;
        const prev = root.activeScheduler;
        root.busy = true;
        root.actionError = "";
        mutProc.pendingLabel = qsTr("Scheduler %1").arg(schedId);
        mutProc.undoPrevArgv = !root._isNativeEevdf(prev)
            ? ["horneroctl", "--json", "perf", "scheduler", "set", prev, "--yes"]
            : ["horneroctl", "--json", "perf", "scheduler", "disable", "--yes"];
        mutProc.undoSummary = !root._isNativeEevdf(prev) ? qsTr("Undo returns to %1.").arg(prev) : qsTr("Undo restores native EEVDF scheduler.");
        mutProc.command = ["horneroctl", "--json", "perf", "scheduler", "set", schedId, "--yes"];
        mutProc.running = true;
    }

    function disableScheduler(): void {
        if (root.busy || root._isNativeEevdf(root.activeScheduler))
            return;
        const prev = root.activeScheduler;
        root.busy = true;
        root.actionError = "";
        mutProc.pendingLabel = qsTr("Native EEVDF scheduler");
        mutProc.undoPrevArgv = !root._isNativeEevdf(prev)
            ? ["horneroctl", "--json", "perf", "scheduler", "set", prev, "--yes"]
            : [];
        mutProc.undoSummary = !root._isNativeEevdf(prev) ? qsTr("Undo restores %1.").arg(prev) : "";
        mutProc.command = ["horneroctl", "--json", "perf", "scheduler", "disable", "--yes"];
        mutProc.running = true;
    }

    function profileApplyBadge(p: var): string {
        if (p.requiresRebootForEac)
            return qsTr("Reboot required for EAC kernel");
        if (p.scxScheduler && p.scxScheduler !== "" && !root.schedExtSupported)
            return qsTr("Reboot to sched-ext kernel required for SCX");
        return qsTr("Applies at runtime");
    }

    Component.onCompleted: root.refresh()

    Connections {
        target: Undo

        function onCommandFinished(key: string, ok: bool): void {
            if (key === "workstation-perf-profile")
                root.refresh();
        }
    }

    Process {
        id: statusProc

        command: ["horneroctl", "--json", "perf", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true) {
                    root.backendError = (env && env.message) ? String(env.message) : qsTr("Workstation performance profiles unavailable.");
                    return;
                }
                const d = env.data || {};
                root.currentProfile = String(d.active_profile || d.profile || d.current || "");
                root.activeScheduler = root._extractScheduler(d);
                root.schedExtSupported = root._parseBool(d.sched_ext_supported, true);
                root.powerProfile = String(d.power_profile || "");
                if (d.systemd_slice !== undefined || d.slice !== undefined) {
                    root.activeSlice = String(d.systemd_slice || d.slice || "");
                } else if (root._rebootStateProfile !== root.currentProfile || root.activeSlice === "") {
                    const matchedSliceProfile = root._findProfile(root.currentProfile);
                    root.activeSlice = matchedSliceProfile ? String(matchedSliceProfile.systemdSlice || "") : "";
                }
                if (d.reboot_required !== undefined) {
                    root.rebootRequired = root._parseBool(d.reboot_required, false);
                    root.rebootReason = String(d.reboot_reason || d.reboot_actions || "");
                } else if (root._rebootStateProfile !== root.currentProfile) {
                    root._rebootStateProfile = "";
                    const matched = root._findProfile(root.currentProfile);
                    const pkgbase = String(d.running_pkgbase || "");
                    const eacNeedsReboot = matched !== null && matched.requiresRebootForEac === true && pkgbase !== "" && pkgbase !== "linux-cachyos-eac";
                    const scxNeedsReboot = matched !== null && matched.scxScheduler !== "" && !root.schedExtSupported;
                    root.rebootRequired = eacNeedsReboot || scxNeedsReboot;
                    if (eacNeedsReboot)
                        root.rebootReason = qsTr("Competitive gaming EAC readiness requires booting linux-cachyos-eac.");
                    else if (scxNeedsReboot)
                        root.rebootReason = qsTr("Running kernel lacks sched_ext; boot a sched-ext kernel to activate %1.").arg(matched.scxScheduler);
                    else
                        root.rebootReason = "";
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.loading = false;
            if ((exitCode !== 0 || exitStatus !== 0) && root.currentProfile === "" && root.backendError === "")
                root.backendError = qsTr("Performance profile status unavailable (update horneroctl for 7-profile controls).");
        }
    }

    Process {
        id: listProc

        command: ["horneroctl", "--json", "perf", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true || !env.data)
                    return;
                const rawList = root._parseArray(env.data.profiles);
                if (rawList.length === 0)
                    return;
                const parsed = [];
                for (let i = 0; i < rawList.length; i++) {
                    const p = rawList[i];
                    if (p && typeof p === "object" && p.id) {
                        parsed.push({
                            "id": String(p.id),
                            "title": String(p.title || p.id),
                            "scxScheduler": String(p.scx_scheduler || p.scxScheduler || ""),
                            "powerProfile": String(p.power_profile || p.powerProfile || "balanced"),
                            "systemdSlice": String(p.systemd_slice || p.systemdSlice || "user.slice"),
                            "requiresRebootForEac": root._parseBool(p.requires_eac_kernel !== undefined ? p.requires_eac_kernel : (p.requires_reboot_for_eac !== undefined ? p.requires_reboot_for_eac : p.requiresRebootForEac), false)
                        });
                    }
                }
                if (parsed.length > 0) {
                    root.profiles = parsed;
                    if (root.activeSlice === "" && root.currentProfile !== "") {
                        const matched = root._findProfile(root.currentProfile);
                        if (matched)
                            root.activeSlice = String(matched.systemdSlice || "");
                    }
                }
            }
        }
    }

    Process {
        id: schedStatusProc

        command: ["horneroctl", "--json", "perf", "scheduler", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true || !env.data)
                    return;
                const d = env.data;
                const extracted = root._extractScheduler(d);
                if (extracted !== "")
                    root.activeScheduler = extracted;
                if (d.sched_ext_supported !== undefined)
                    root.schedExtSupported = root._parseBool(d.sched_ext_supported, root.schedExtSupported);
                const avail = root._parseArray(d.available !== undefined ? d.available : d.schedulers);
                if (avail.length > 0)
                    root.availableSchedulers = avail;
            }
        }
    }

    Process {
        id: schedListProc

        command: ["horneroctl", "--json", "perf", "scheduler", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true || !env.data)
                    return;
                const avail = root._parseArray(env.data.schedulers !== undefined ? env.data.schedulers : env.data.available);
                if (avail.length > 0)
                    root.availableSchedulers = avail;
            }
        }
    }

    Process {
        id: mutProc

        property string pendingLabel: ""
        property var undoPrevArgv: []
        property string undoSummary: ""

        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false;
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true) {
                    const errMsg = (env && env.message) ? String(env.message) : qsTr("Failed to apply performance setting.");
                    root.actionError = errMsg;
                    if (mutProc.pendingLabel !== "")
                        Undo.report("workstation-perf-profile", qsTr("%1 was not applied").arg(mutProc.pendingLabel), errMsg);
                    root.refresh();
                    return;
                }
                const d = env.data || {};
                if (d.profile !== undefined)
                    root.currentProfile = String(d.profile || "");
                if (d.power_profile !== undefined)
                    root.powerProfile = String(d.power_profile || "");
                if (d.systemd_slice !== undefined || d.slice !== undefined)
                    root.activeSlice = String(d.systemd_slice || d.slice || "");
                if (d.reboot_required !== undefined) {
                    root.rebootRequired = root._parseBool(d.reboot_required, false);
                    root.rebootReason = String(d.reboot_reason || d.reboot_actions || "");
                    root._rebootStateProfile = String(d.profile || root.currentProfile);
                }
                if (d.scx_scheduler !== undefined) {
                    const scx = String(d.scx_scheduler || "").trim();
                    root.activeScheduler = scx !== "" ? scx : "eevdf (native)";
                } else if (d.scheduler !== undefined) {
                    const scx = String(d.scheduler || "").trim();
                    root.activeScheduler = root._isNativeEevdf(scx) ? "eevdf (native)" : scx;
                } else if (d.fallback !== undefined) {
                    const fb = String(d.fallback || "").trim();
                    root.activeScheduler = root._isNativeEevdf(fb) ? "eevdf (native)" : fb;
                }
                if (mutProc.undoPrevArgv.length > 0)
                    Undo.offerCommand("workstation-perf-profile", mutProc.pendingLabel, mutProc.undoPrevArgv, mutProc.undoSummary);
                root.refresh();
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.busy = false;
            if ((exitCode !== 0 || exitStatus !== 0) && root.actionError === "")
                root.actionError = qsTr("Performance command failed (exit %1).").arg(exitCode);
        }
    }

    ChannelPanel {
        title: qsTr("Workstation performance profiles")
        readoutAvailable: root.currentProfile.length > 0
        readout: root.currentProfile

        SettingRow {
            label: root.currentProfile.length > 0
                ? qsTr("Active profile: %1").arg(root.currentProfile)
                : qsTr("7 hardware-aware profiles (Runtime vs Reboot-required)")
            description: {
                const bits = [];
                if (root.activeScheduler !== "")
                    bits.push(qsTr("Scheduler: %1").arg(root.activeScheduler));
                if (root.powerProfile !== "")
                    bits.push(qsTr("Power: %1").arg(root.powerProfile));
                if (root.activeSlice !== "")
                    bits.push(qsTr("Slice: %1").arg(root.activeSlice));
                if (bits.length === 0)
                    return qsTr("Applies runtime scheduler, power profile, and systemd resource slice policies without running conflicting daemons.");
                return bits.join(" · ");
            }

            TextButton {
                text: root.loading ? qsTr("Checking…") : qsTr("Refresh")
                type: TextButton.Text
                enabled: !root.loading && !root.busy
                onClicked: root.refresh()
            }
        }

        SettingRow {
            visible: root.rebootRequired
            label: qsTr("Reboot required for kernel-level switch")
            description: (root.rebootReason.length > 0 ? root.rebootReason + " " : "") + qsTr("Runtime tuning is active; restart from the Power menu when ready for kernel changes.")

            Glyph {
                name: "reload"
                color: Signal.palette.signal
            }
        }

        SettingRow {
            visible: root.backendError.length > 0
            label: qsTr("Performance backend unavailable")
            description: root.backendError
        }

        SettingRow {
            visible: root.actionError.length > 0
            label: qsTr("Could not switch performance setting")
            description: root.actionError
        }

        Repeater {
            model: root.profiles

            delegate: SettingRow {
                required property var modelData

                readonly property bool isCurrent: root.currentProfile === modelData.id

                label: isCurrent ? qsTr("%1 (Active)").arg(modelData.title) : modelData.title
                description: {
                    const sched = modelData.scxScheduler !== "" ? modelData.scxScheduler : qsTr("native EEVDF");
                    return `${sched} · ${modelData.powerProfile} · ${modelData.systemdSlice} · ${root.profileApplyBadge(modelData)}`;
                }

                TextButton {
                    text: isCurrent ? qsTr("Active") : qsTr("Switch")
                    type: isCurrent ? TextButton.Filled : TextButton.Tonal
                    enabled: !root.busy && !isCurrent && root.backendError === ""
                    onClicked: root.selectProfile(modelData.id)
                }
            }
        }
    }

    ChannelPanel {
        title: qsTr("sched-ext (SCX) scheduler")
        readoutAvailable: root.activeScheduler.length > 0
        readout: root.activeScheduler

        SettingRow {
            label: root.schedExtSupported
                ? qsTr("Kernel sched_ext support: available")
                : qsTr("Kernel sched_ext support: unavailable on running kernel (reboot required)")
            description: qsTr("Only one scheduler runs at a time; fallback to native Linux EEVDF is always one click away.")

            TextButton {
                text: qsTr("Disable SCX (EEVDF)")
                type: TextButton.Text
                enabled: !root.busy && root.backendError === "" && !root._isNativeEevdf(root.activeScheduler)
                onClicked: root.disableScheduler()
            }
        }

        SettingRow {
            label: qsTr("Active SCX scheduler")
            description: qsTr("Switch runtime sched-ext policy immediately when supported by the running kernel.")

            Flow {
                spacing: Appearance.spacing.small

                Repeater {
                    model: root.availableSchedulers

                    delegate: TextButton {
                        required property string modelData

                        text: modelData
                        toggle: true
                        checked: root.activeScheduler === modelData
                        type: TextButton.Tonal
                        enabled: !root.busy && root.schedExtSupported && root.backendError === ""
                        onClicked: root.setScheduler(modelData)
                    }
                }
            }
        }
    }
}
