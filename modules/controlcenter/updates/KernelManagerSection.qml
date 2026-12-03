pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Hornero Kernel Manager UI: reads `horneroctl --json kernel list|status|recommend|plan`
// and `repo status`, previews full transaction plans (NVIDIA coherence, ESP space,
// bootloader entries, reboot notice) before two-step confirmation, disables removal
// of the running or last bootable kernel, and never auto-reboots.
ColumnLayout {
    id: root

    required property Session session

    property bool loading: false
    property bool busy: false
    property string backendError: ""
    property string actionFeedback: ""
    property string actionError: ""

    // Status & recommendation state
    property string runningKernel: ""
    property string runningRelease: ""
    property string bootloader: ""
    property string defaultBootKernel: ""
    property bool kernelRebootRequired: false
    property string kernelRebootReason: ""
    property bool fallbackPresent: false
    property string nvidiaCoherence: ""
    property string espFreeMiB: ""
    property string recommendedId: ""
    property string recommendReason: ""
    property string repoLevelLabel: ""

    // Kernel inventory
    property var kernels: []
    property int installedCount: 0

    // Planned transaction preview + two-step arming
    property var activePlan: null
    property string planAction: ""
    property string planKernelId: ""
    property bool planLoading: false
    property string planError: ""
    property string armedActionKey: ""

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

    function _matchesDefaultBootKernel(kernelId: string, defaultBoot: string): bool {
        const k = String(kernelId || "").trim();
        const d = String(defaultBoot || "").trim();
        if (k === "" || d === "")
            return false;
        if (d === k)
            return true;
        const stripped = d.replace(/^\*+|\*+$/g, "").replace(/\.conf$/i, "");
        if (stripped === k)
            return true;
        return stripped.endsWith("_" + k) || stripped.endsWith("-" + k);
    }

    function _normalizeKernel(raw: var): var {
        if (!raw || typeof raw !== "object")
            return null;
        const id = String(raw.id || raw.name || "").trim();
        if (id === "")
            return null;
        const installed = root._parseBool(raw.installed, false);
        const running = root._parseBool(raw.running, false) || (root.runningKernel !== "" && id === root.runningKernel);
        const nextBoot = root._parseBool(raw.next_boot !== undefined ? raw.next_boot : raw.nextBoot, false);
        const canRemoveRaw = raw.can_remove !== undefined ? raw.can_remove : raw.canRemove;
        const canRemove = canRemoveRaw !== undefined ? root._parseBool(canRemoveRaw, true) : (!running && installed);
        return {
            "id": id,
            "provider": String(raw.provider || "arch-official"),
            "maturity": String(raw.maturity || "supported"),
            "repositoryLevel": Number(raw.repository_level !== undefined ? raw.repository_level : (raw.repositoryLevel !== undefined ? raw.repositoryLevel : 0)),
            "installed": installed,
            "running": running,
            "nextBoot": nextBoot,
            "schedExt": root._parseBool(raw.sched_ext !== undefined ? raw.sched_ext : raw.schedExt, false),
            "eacSigned": root._parseBool(raw.eac_signed !== undefined ? raw.eac_signed : raw.eacSigned, false),
            "nvidiaCompatible": root._parseBool(raw.nvidia_compatible !== undefined ? raw.nvidia_compatible : raw.nvidiaCompatible, true),
            "nvidiaNote": String(raw.nvidia_note || raw.nvidiaNote || raw.nvidia_module || ""),
            "canRemove": canRemove,
            "removeBlockedReason": String(raw.remove_blocked_reason || raw.removeBlockedReason || ""),
            "notes": String(raw.notes || "")
        };
    }

    function refresh(): void {
        if (listProc.running || statusProc.running)
            return;
        root.loading = true;
        root.backendError = "";
        statusProc.running = true;
        listProc.running = true;
        recommendProc.running = true;
        repoProc.running = true;
    }

    function requestPlan(action: string, kernelId: string): void {
        if (root.busy || root.planLoading)
            return;
        root.armedActionKey = "";
        root.planError = "";
        root.actionError = "";
        root.actionFeedback = "";
        root.planAction = action;
        root.planKernelId = kernelId;
        root.activePlan = null;
        root.planLoading = true;
        const cliVerb = action === "next-boot" ? "switch" : action;
        const argv = ["horneroctl", "--json", "kernel", "plan", cliVerb, kernelId];
        if (action === "next-boot")
            argv.push("--next-boot");
        planProc.command = argv;
        planProc.running = true;
    }

    function clearPlan(): void {
        root.activePlan = null;
        root.planAction = "";
        root.planKernelId = "";
        root.planError = "";
        root.armedActionKey = "";
    }

    function executePlannedAction(): void {
        if (root.busy || !root.activePlan || root.activePlan.safe === false)
            return;
        const key = `${root.planAction}:${root.planKernelId}`;
        if (root.armedActionKey !== key) {
            root.armedActionKey = key;
            return;
        }
        root.armedActionKey = "";
        root.busy = true;
        root.actionError = "";
        root.actionFeedback = "";
        const verb = root.planAction === "next-boot" ? "switch" : root.planAction;
        const argv = ["horneroctl", "--json", "kernel", verb, root.planKernelId];
        if (root.planAction === "next-boot")
            argv.push("--next-boot");
        argv.push("--yes");
        execProc.command = argv;
        execProc.running = true;
    }

    function isRemovalBlocked(k: var): bool {
        if (!k || !k.installed)
            return true;
        if (k.running)
            return true;
        if (root.installedCount <= 1)
            return true;
        return k.canRemove === false;
    }

    function removalBlockReason(k: var): string {
        if (!k)
            return "";
        if (k.removeBlockedReason && k.removeBlockedReason.length > 0)
            return k.removeBlockedReason;
        if (k.running)
            return qsTr("Running kernel cannot be removed.");
        if (root.installedCount <= 1)
            return qsTr("Last remaining bootable kernel cannot be removed.");
        if (k.canRemove === false)
            return qsTr("Removal blocked by kernel safety guard.");
        return "";
    }

    Component.onCompleted: root.refresh()

    Process {
        id: statusProc

        command: ["horneroctl", "--json", "kernel", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true || !env.data)
                    return;
                const d = env.data;
                root.runningKernel = String(d.running_pkgbase || d.running_kernel || d.running || "");
                root.runningRelease = String(d.running_release || d.release || "");
                root.bootloader = String(d.bootloader || "");
                root.defaultBootKernel = String(d.default_boot_kernel || d.default_kernel || "").trim();
                root.kernelRebootRequired = root._parseBool(d.reboot_required, false);
                root.kernelRebootReason = String(d.reboot_reason || "");
                root.fallbackPresent = root._parseBool(d.fallback_present, false);
                const dkmsReady = root._parseBool(d.nvidia_dkms_present, false);
                const hasNvidia = root._parseBool(d.has_nvidia, false);
                const nvVer = String(d.nvidia_module_version || "");
                root.nvidiaCoherence = String(d.nvidia_coherence || d.module_coherence || (dkmsReady ? qsTr("DKMS ready (%1)").arg(nvVer !== "" ? nvVer : "nvidia") : (hasNvidia ? qsTr("NVIDIA module check required") : "")));
                const espKb = Number(d.esp_free_kb);
                root.espFreeMiB = String(d.esp_free_mib || (!isNaN(espKb) && espKb > 0 ? Math.round(espKb / 1024) : ""));
            }
        }
    }

    Process {
        id: listProc

        command: ["horneroctl", "--json", "kernel", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true) {
                    root.backendError = (env && env.message) ? String(env.message) : qsTr("Kernel Manager backend is unavailable.");
                    root.kernels = [];
                    return;
                }
                const d = env.data || {};
                if (d.running_pkgbase || d.running_kernel || d.running)
                    root.runningKernel = String(d.running_pkgbase || d.running_kernel || d.running);
                const rawList = root._parseArray(d.kernels !== undefined ? d.kernels : d.items);
                const normalized = [];
                let instCount = 0;
                for (let i = 0; i < rawList.length; i++) {
                    const k = root._normalizeKernel(rawList[i]);
                    if (k) {
                        normalized.push(k);
                        if (k.installed)
                            instCount++;
                    }
                }
                const explicitCount = parseInt(d.installed_count, 10);
                root.installedCount = !isNaN(explicitCount) ? explicitCount : instCount;
                root.kernels = normalized;
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.loading = false;
            if ((exitCode !== 0 || exitStatus !== 0) && root.kernels.length === 0 && root.backendError === "")
                root.backendError = qsTr("Kernel Manager is unavailable (horneroctl kernel exited %1).").arg(exitCode);
        }
    }

    Process {
        id: recommendProc

        command: ["horneroctl", "--json", "kernel", "recommend"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true || !env.data)
                    return;
                const d = env.data;
                root.recommendedId = String(d.recommended_kernel || d.recommended_id || d.recommended || "");
                root.recommendReason = String(d.reason || env.message || "");
            }
        }
    }

    Process {
        id: repoProc

        command: ["horneroctl", "--json", "repo", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true || !env.data)
                    return;
                const d = env.data;
                const providerName = String(d.provider || "");
                const levelName = String(d.integration_level || d.level || "");
                root.repoLevelLabel = String(d.level_label || d.cachyos_level || (providerName !== "" ? (levelName !== "" ? `${providerName} (${levelName})` : providerName) : (d.status || "")));
            }
        }
    }

    Process {
        id: planProc

        stdout: StdioCollector {
            onStreamFinished: {
                root.planLoading = false;
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true) {
                    const errCode = (env && env.data && env.data.error_code) ? `[${env.data.error_code}] ` : "";
                    root.planError = (env && env.message) ? `${errCode}${env.message}` : qsTr("Could not compute kernel transaction plan.");
                    root.activePlan = null;
                    return;
                }
                const d = env.data || {};
                const planEspKb = Number(d.esp_free_kb);
                const rawFreeMib = d.esp_free_mib !== undefined && d.esp_free_mib !== null ? String(d.esp_free_mib).trim() : "";
                const rawReqMib = d.esp_required_mib !== undefined && d.esp_required_mib !== null ? String(d.esp_required_mib).trim() : "";
                root.activePlan = {
                    "action": String(d.operation || d.action || root.planAction),
                    "kernelId": String(d.kernel || d.kernel_id || root.planKernelId),
                    "packages": root._parseArray(d.packages),
                    "headers": String(d.headers || ""),
                    "commandLine": String(d.command_line || ""),
                    "repoLevel": String(d.repo_level !== undefined ? d.repo_level : (d.repository_level !== undefined ? d.repository_level : "")),
                    "nvidiaCoherence": String(d.nvidia_coherence || d.nvidia_status || d.nvidia_module || ""),
                    "nvidiaWarning": String(d.nvidia_warning || ""),
                    "espFreeMiB": rawFreeMib !== "" ? rawFreeMib : (d.esp_free_kb !== undefined && !isNaN(planEspKb) && planEspKb >= 0 ? String(Math.round(planEspKb / 1024)) : ""),
                    "espRequiredMiB": rawReqMib,
                    "espWarning": String(d.esp_warning || ""),
                    "rebootRequired": root._parseBool(d.reboot_required, root.planAction !== "remove"),
                    "safe": root._parseBool(d.safe, true),
                    "blockedReason": String(d.blocked_reason || ""),
                    "warnings": root._parseArray(d.warnings),
                    "summary": String(env.message || "")
                };
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.planLoading = false;
            if ((exitCode !== 0 || exitStatus !== 0) && !root.activePlan && root.planError === "")
                root.planError = qsTr("Kernel transaction plan failed (exit %1).").arg(exitCode);
        }
    }

    Process {
        id: execProc

        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false;
                const env = root._parseEnvelope(text);
                if (!env || env.ok !== true) {
                    root.actionError = (env && env.message) ? String(env.message) : qsTr("Kernel action failed.");
                    return;
                }
                root.actionFeedback = String(env.message || qsTr("Kernel operation completed. Restart from the Power menu when ready."));
                root.clearPlan();
                root.refresh();
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.busy = false;
            if ((exitCode !== 0 || exitStatus !== 0) && root.actionError === "" && root.actionFeedback === "")
                root.actionError = qsTr("Kernel command failed (exit %1).").arg(exitCode);
        }
    }

    ChannelPanel {
        id: kernelPanel

        title: qsTr("Kernel Manager")
        readoutAvailable: root.runningKernel.length > 0 || root.runningRelease.length > 0
        readout: root.runningKernel.length > 0 ? root.runningKernel : root.runningRelease

        SettingRow {
            label: root.runningRelease.length > 0
                ? qsTr("Running: %1 (%2)").arg(root.runningKernel || qsTr("kernel")).arg(root.runningRelease)
                : qsTr("Inspect installed Arch & CachyOS kernels")
            description: {
                const parts = [];
                if (root.bootloader !== "")
                    parts.push(qsTr("Bootloader: %1").arg(root.bootloader));
                if (root.espFreeMiB !== "")
                    parts.push(qsTr("ESP free: %1 MiB").arg(root.espFreeMiB));
                if (root.repoLevelLabel !== "")
                    parts.push(qsTr("CachyOS repo: %1").arg(root.repoLevelLabel));
                if (root.nvidiaCoherence !== "")
                    parts.push(qsTr("NVIDIA modules: %1").arg(root.nvidiaCoherence));
                if (parts.length === 0)
                    return qsTr("Official Arch Linux kernels and opt-in CachyOS variants are managed declaratively without auto-rebooting.");
                return parts.join(" · ");
            }

            TextButton {
                text: root.loading ? qsTr("Checking…") : qsTr("Refresh")
                type: TextButton.Text
                enabled: !root.loading && !root.busy
                onClicked: root.refresh()
            }
        }

        SettingRow {
            visible: root.kernelRebootRequired
            label: qsTr("Reboot required for pending kernel switch")
            description: (root.kernelRebootReason.length > 0 ? root.kernelRebootReason + " " : "") + qsTr("Restart from the Power menu when ready. Hornero never reboots automatically.")

            Glyph {
                name: "reload"
                color: Signal.palette.signal
            }
        }

        SettingRow {
            visible: root.recommendedId.length > 0
            label: qsTr("Recommended for this hardware: %1").arg(root.recommendedId)
            description: root.recommendReason
        }

        SettingRow {
            visible: root.backendError.length > 0
            label: qsTr("Kernel Manager unavailable")
            description: root.backendError
        }

        SettingRow {
            visible: root.actionFeedback.length > 0
            label: qsTr("Kernel update recorded")
            description: root.actionFeedback
        }

        SettingRow {
            visible: root.actionError.length > 0
            label: qsTr("Kernel action could not be completed")
            description: root.actionError
        }

        Repeater {
            model: root.kernels

            delegate: SettingRow {
                required property var modelData

                readonly property bool isNextBoot: modelData.nextBoot || (modelData.installed && root._matchesDefaultBootKernel(modelData.id, root.defaultBootKernel))

                label: {
                    const tags = [];
                    if (modelData.running)
                        tags.push(qsTr("Running"));
                    else if (modelData.installed)
                        tags.push(qsTr("Installed"));
                    if (isNextBoot)
                        tags.push(qsTr("Next boot"));
                    if (modelData.eacSigned)
                        tags.push(qsTr("EAC signed"));
                    if (modelData.schedExt)
                        tags.push("sched-ext");
                    return tags.length > 0 ? `${modelData.id} (${tags.join(" · ")})` : modelData.id;
                }
                description: {
                    const bits = [`${modelData.provider} · ${modelData.maturity}`];
                    if (modelData.nvidiaNote !== "")
                        bits.push(modelData.nvidiaNote);
                    else if (!modelData.nvidiaCompatible)
                        bits.push(qsTr("NVIDIA prebuilt/DKMS caution"));
                    const blk = root.removalBlockReason(modelData);
                    if (blk !== "" && modelData.installed)
                        bits.push(blk);
                    if (modelData.notes !== "")
                        bits.push(modelData.notes);
                    return bits.join(" — ");
                }

                Flow {
                    spacing: Appearance.spacing.small

                    TextButton {
                        visible: !modelData.installed
                        text: qsTr("Plan Install")
                        type: TextButton.Tonal
                        enabled: !root.busy && !root.planLoading
                        onClicked: root.requestPlan("install", modelData.id)
                    }

                    TextButton {
                        visible: modelData.installed && !modelData.running
                        text: qsTr("Plan Switch")
                        type: TextButton.Tonal
                        enabled: !root.busy && !root.planLoading
                        onClicked: root.requestPlan("switch", modelData.id)
                    }

                    TextButton {
                        visible: modelData.installed && !modelData.running
                        text: qsTr("Next Boot")
                        type: TextButton.Text
                        enabled: !root.busy && !root.planLoading
                        onClicked: root.requestPlan("next-boot", modelData.id)
                    }

                    TextButton {
                        visible: modelData.installed
                        text: qsTr("Plan Remove")
                        type: TextButton.Text
                        enabled: !root.busy && !root.planLoading && !root.isRemovalBlocked(modelData)
                        onClicked: root.requestPlan("remove", modelData.id)
                    }
                }
            }
        }
    }

    ChannelPanel {
        visible: root.planLoading || root.planError.length > 0 || root.activePlan !== null
        title: qsTr("Kernel transaction plan preview")
        readoutAvailable: root.activePlan !== null
        readout: root.activePlan ? `${root.activePlan.action}: ${root.activePlan.kernelId}` : ""

        SettingRow {
            visible: root.planLoading
            label: qsTr("Computing transaction plan for %1…").arg(root.planKernelId)
            description: qsTr("Checking packages, headers, NVIDIA module coherence, and ESP free space.")
        }

        SettingRow {
            visible: root.planError.length > 0
            label: qsTr("Plan failed")
            description: root.planError
        }

        SettingRow {
            visible: root.activePlan !== null
            label: root.activePlan
                ? qsTr("%1 %2 — %3").arg(root.activePlan.action).arg(root.activePlan.kernelId).arg(root.activePlan.packages.join(", ") || root.activePlan.kernelId)
                : ""
            description: {
                if (!root.activePlan)
                    return "";
                const p = root.activePlan;
                const lines = [];
                if (p.headers !== "")
                    lines.push(qsTr("Headers: %1").arg(p.headers));
                if (p.commandLine !== "")
                    lines.push(qsTr("Command: %1").arg(p.commandLine));
                if (p.nvidiaCoherence !== "")
                    lines.push(qsTr("NVIDIA coherence: %1").arg(p.nvidiaCoherence));
                if (p.nvidiaWarning !== "")
                    lines.push(qsTr("NVIDIA warning: %1").arg(p.nvidiaWarning));
                if (p.espFreeMiB !== "" && p.espRequiredMiB !== "")
                    lines.push(qsTr("ESP space: %1 MiB free / %2 MiB required").arg(p.espFreeMiB).arg(p.espRequiredMiB));
                else if (p.espFreeMiB !== "")
                    lines.push(qsTr("ESP free: %1 MiB").arg(p.espFreeMiB));
                else if (p.espRequiredMiB !== "")
                    lines.push(qsTr("ESP required: %1 MiB").arg(p.espRequiredMiB));
                if (p.espWarning !== "")
                    lines.push(qsTr("ESP warning: %1").arg(p.espWarning));
                if (p.warnings.length > 0)
                    lines.push(p.warnings.join(" "));
                if (p.blockedReason !== "")
                    lines.push(p.blockedReason);
                if (p.rebootRequired)
                    lines.push(qsTr("Reboot required after completion (no automatic reboot)."));
                return lines.join(" · ");
            }

            Flow {
                spacing: Appearance.spacing.small

                TextButton {
                    text: qsTr("Cancel")
                    type: TextButton.Text
                    enabled: !root.busy
                    onClicked: root.clearPlan()
                }

                TextButton {
                    readonly property string actionKey: `${root.planAction}:${root.planKernelId}`
                    readonly property bool isArmed: root.armedActionKey === actionKey

                    text: isArmed ? qsTr("Click again to confirm") : qsTr("Confirm %1").arg(root.planAction)
                    type: isArmed ? TextButton.Filled : TextButton.Tonal
                    enabled: !root.busy && root.activePlan !== null && root.activePlan.safe !== false
                    onClicked: root.executePlannedAction()
                }
            }
        }
    }
}
