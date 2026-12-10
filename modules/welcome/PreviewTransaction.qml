pragma Singleton

import "../../services/welcome_preview_tx.js" as TxModel
import qs.config
import qs.services
import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

// Reversible Live Preview Transaction owner for Welcome Personalize & Workstation.
// - Captures baseline { themeId, themeMode, wallpaperPath, layoutPreset, chromaticActive, personality, experienceMode }.
// - Uses zero-write live previews (Signal.beginPreview / Wallpapers.preview / in-memory personality) where supported.
// - Persists active preview transactions to
//   `$XDG_STATE_HOME/hornero/welcome-preview-tx.json` via FileView so an unexpected
//   crash restores the baseline at next Startup.qml evaluation (including pre-2.0.0 payloads).
Singleton {
    id: root

    readonly property string txFilePath: `${Paths.state}/welcome-preview-tx.json`
    readonly property var validPersonalities: ["cozy", "signal", "kawaii", "quiet", "neo", "arcade"]
    readonly property var validWorkspaceFaces: ["plate", "morph", "trace", "cockpit", "minimal", "cozy", "pixel"]

    property var _tx: TxModel.createInitialTx()
    property bool ready: false
    property bool applying: false
    property string lastStatus: ""
    property string currentLayoutPreset: ""
    property bool _layoutChangedOnDisk: false
    property bool _themeChangedOnDisk: false
    property string _stagedChromaticVariant: ""
    property string _pendingChromaticVariant: ""
    property string _committedPersonalityToKeep: ""
    property string _committedWorkspaceFaceToKeep: ""
    property string _previewCompId: ""
    property var _nestFallbackPlan: null
    property bool _nestFallbackChromatic: false
    property string _nestFallbackChromaticVariant: ""

    readonly property bool active: _tx.active === true
    readonly property bool dirty: _tx.dirty === true
    readonly property var baseline: _tx.baseline
    readonly property var staged: _tx.staged

    function _writeTxFile(): void {
        txFile.setText(TxModel.serialize(root._tx));
    }

    function _inferDefaultLayoutPreset(): string {
        const bars = Config.bar && Config.bar.bars ? Config.bar.bars : [];
        if (bars.length === 1 && bars[0]?.edge === "right")
            return "hornero-right";
        if (bars.length === 1 && bars[0]?.edge === "bottom")
            return "dock-bottom";
        if (bars.length === 1 && bars[0]?.style === "islands")
            return "islands";
        if (bars.length >= 2)
            return "cockpit";
        return "hornero-left";
    }

    function _baselineSnapshot(): var {
        return {
            themeId: Signal.themeId || Config.appearance.theme || "hornero-signal-night",
            themeMode: Signal.themeMode || "dark",
            wallpaperPath: Wallpapers.actualCurrent || "",
            layoutPreset: root.currentLayoutPreset || root._inferDefaultLayoutPreset(),
            chromaticActive: Signal.themeId === "hornero-chromatic",
            personality: Appearance.personality.id || Config.appearance.personality || "cozy",
            experienceMode: Experience.mode || "everyday",
            workspaceFace: (Config.bar && Config.bar.workspaces && Config.bar.workspaces.face) ? Config.bar.workspaces.face : (Appearance.personality.suggestedWorkspaceFace || "plate")
        };
    }

    function beginIfNeeded(): void {
        if (root.active)
            return;
        root._layoutChangedOnDisk = false;
        root._themeChangedOnDisk = false;
        root._stagedChromaticVariant = "";
        root._pendingChromaticVariant = "";
        root._committedPersonalityToKeep = "";
        root._committedWorkspaceFaceToKeep = "";
        root._previewCompId = "";
        keepSettleTimer.stop();
        const snap = root._baselineSnapshot();
        root._tx = TxModel.begin(root._tx, snap, Date.now(), new Date().toISOString());
        root._writeTxFile();
    }

    function previewPersonality(personalityId: string): void {
        const p = (personalityId ?? "").trim().toLowerCase();
        if (root.validPersonalities.indexOf(p) === -1)
            return;
        root.beginIfNeeded();
        root._previewCompId = "";
        Config.appearance.personality = p;
        root._tx = TxModel.update(root._tx, { personality: p });
        root._writeTxFile();
        root.lastStatus = qsTr("Previewing %1 personality").arg(p);
    }

    function previewExperienceMode(modeId: string): void {
        const m = (modeId ?? "").trim().toLowerCase();
        if (!Experience.isMode(m))
            return;
        root.beginIfNeeded();
        root._previewCompId = "";
        Experience.set(m, "welcome");
        root._tx = TxModel.update(root._tx, { experienceMode: m });
        root._writeTxFile();
        root.lastStatus = qsTr("Previewing %1 mode").arg(Experience.profileFor(m).label);
    }

    function previewComposition(comp: var): void {
        if (!comp || typeof comp !== "object")
            return;
        root.beginIfNeeded();
        root._previewCompId = (comp.id ?? "").toString().trim();
        const patch = {};

        const p = (comp.personality ?? "").toString().trim().toLowerCase();
        if (root.validPersonalities.indexOf(p) !== -1) {
            Config.appearance.personality = p;
            patch.personality = p;
        }

        const wf = (comp.workspaceFace ?? "").toString().trim().toLowerCase();
        if (root.validWorkspaceFaces.indexOf(wf) !== -1) {
            Config.bar.workspaces.face = wf;
            patch.workspaceFace = wf;
        }

        const themeId = (comp.themeId ?? "").toString().trim();
        if (themeId !== "") {
            root._stagedChromaticVariant = "";
            root._pendingChromaticVariant = "";
            const scheme = ThemePipeline.schemeFor(themeId);
            let mode = "dark";
            if (scheme) {
                mode = scheme.mode === "light" ? "light" : "dark";
                Signal.beginPreview(scheme);
            } else {
                const meta = ThemeCatalogue.themeById(themeId);
                mode = meta && meta.mode === "light" ? "light" : "dark";
                root._themeChangedOnDisk = true;
                ThemePipeline.applyTheme(themeId, Wallpapers.actualCurrent || "");
            }
            patch.themeId = themeId;
            patch.themeMode = mode;
            patch.chromaticActive = false;
        }

        const wall = (comp.wallpaperPath ?? "").toString().trim();
        if (wall !== "") {
            Wallpapers.preview(wall);
            patch.wallpaperPath = wall;
        }

        // Store target experienceMode in preview state only; avoid mutating
        // live PipeWire studio audio or compositor gaming geometry until apply().
        const modeId = (comp.experienceMode ?? "").toString().trim().toLowerCase();
        if (modeId !== "" && Experience.isMode(modeId))
            patch.experienceMode = modeId;

        const preset = (comp.layoutPreset ?? "").toString().trim();
        if (preset !== "") {
            const curPreset = root.currentLayoutPreset || root._inferDefaultLayoutPreset();
            if (preset !== curPreset) {
                root._layoutChangedOnDisk = true;
                root.currentLayoutPreset = preset;
                PresetApply.apply(preset, preset, false);
            }
            patch.layoutPreset = preset;
        }

        root._tx = TxModel.update(root._tx, patch);
        root._writeTxFile();
        root.lastStatus = qsTr("Previewing %1").arg((comp.name || comp.id || "").toString());
    }

    function previewTheme(themeId: string): void {
        const id = (themeId ?? "").trim();
        if (id === "")
            return;
        root.beginIfNeeded();
        root._previewCompId = "";
        root._stagedChromaticVariant = "";
        root._pendingChromaticVariant = "";
        const scheme = ThemePipeline.schemeFor(id);
        let mode = "dark";
        if (scheme) {
            mode = scheme.mode === "light" ? "light" : "dark";
            Signal.beginPreview(scheme);
        } else {
            const meta = ThemeCatalogue.themeById(id);
            mode = meta && meta.mode === "light" ? "light" : "dark";
            root._themeChangedOnDisk = true;
            ThemePipeline.applyTheme(id, Wallpapers.actualCurrent || "");
        }
        root._tx = TxModel.update(root._tx, {
            themeId: id,
            themeMode: mode,
            chromaticActive: false
        });
        root._writeTxFile();
        root.lastStatus = qsTr("Previewing %1").arg((scheme && scheme.name) || id);
    }

    function previewWallpaper(path: string): void {
        const p = (path ?? "").trim();
        if (p === "")
            return;
        root.beginIfNeeded();
        root._previewCompId = "";
        Wallpapers.preview(p);
        root._tx = TxModel.update(root._tx, { wallpaperPath: p });
        root._writeTxFile();
        root.lastStatus = qsTr("Previewing wallpaper");
    }

    function previewLayout(presetName: string): void {
        const name = (presetName ?? "").trim();
        if (name === "")
            return;
        root.beginIfNeeded();
        root._previewCompId = "";
        root._layoutChangedOnDisk = true;
        root._tx = TxModel.update(root._tx, { layoutPreset: name });
        root._writeTxFile();
        root.currentLayoutPreset = name;
        PresetApply.apply(name, name, false);
        root.lastStatus = qsTr("Previewing layout %1").arg(name);
    }

    function previewChromaticVariant(variant: string): void {
        const v = (variant ?? "").trim();
        if (v === "")
            return;
        root.beginIfNeeded();
        root._previewCompId = "";
        root._stagedChromaticVariant = v;
        const cached = ChromaticPreview.variantSchemes ? ChromaticPreview.variantSchemes[v] : null;
        if (cached) {
            root._pendingChromaticVariant = "";
            Signal.beginPreview(cached);
        } else {
            root._pendingChromaticVariant = v;
            ChromaticPreview.variantPreviewsWanted = true;
            ChromaticPreview.refreshVariantPreviews();
            if (ChromaticPreview.result && ChromaticPreview.result.scheme && ChromaticPreview.request?.variant === v) {
                root._pendingChromaticVariant = "";
                Signal.beginPreview(ChromaticPreview.result.scheme);
            }
        }
        root._tx = TxModel.update(root._tx, {
            themeId: "hornero-chromatic",
            chromaticActive: true
        });
        root._writeTxFile();
        root.lastStatus = qsTr("Previewing Chromatic (%1)").arg(v);
    }

    function apply(): void {
        if (!root.active)
            return;
        root.applying = true;
        keepSettleTimer.stop();
        const compId = root._previewCompId;
        root._previewCompId = "";
        const wantsChromatic = (root._tx.staged && root._tx.staged.chromaticActive === true);
        const stagedVariant = root._stagedChromaticVariant;
        const plan = TxModel.commit(root._tx);

        if (compId !== "") {
            Signal.commitPreview();
            if (plan.persistPersonality && plan.targetPersonality !== "")
                Config.appearance.personality = plan.targetPersonality;
            if (plan.persistWorkspaceFace && plan.targetWorkspaceFace !== "")
                Config.bar.workspaces.face = plan.targetWorkspaceFace;
            root._nestFallbackPlan = plan;
            root._nestFallbackChromatic = wantsChromatic;
            root._nestFallbackChromaticVariant = stagedVariant;
            nestApplyProc.command = ["horneroctl", "nest", "apply", compId, "--yes"];
            nestApplyProc.running = true;
            root._tx = plan.tx;
            root._layoutChangedOnDisk = false;
            root._themeChangedOnDisk = false;
            root._stagedChromaticVariant = "";
            root._pendingChromaticVariant = "";
            root._writeTxFile();
            root.lastStatus = qsTr("Applying desktop Nest…");
            return;
        }

        root._applyIndividualPlan(plan, wantsChromatic, stagedVariant);
        root._tx = plan.tx;
        root._layoutChangedOnDisk = false;
        root._themeChangedOnDisk = false;
        root._stagedChromaticVariant = "";
        root._pendingChromaticVariant = "";
        root._writeTxFile();
        root.applying = false;
        root.lastStatus = qsTr("Changes applied");
        Toaster.toast(qsTr("Hornero Welcome"), qsTr("Desktop personalization applied."), "circle-check", Toast.Success);
    }

    function _applyIndividualPlan(plan: var, wantsChromatic: bool, stagedVariant: string): void {
        if (!plan)
            return;
        if (wantsChromatic && (plan.persistTheme || stagedVariant !== "")) {
            Signal.commitPreview();
            if (plan.persistWallpaper)
                Wallpapers.setWallpaper(plan.targetWallpaperPath);
            if (stagedVariant !== "" && ChromaticPreview.set)
                ChromaticPreview.set("variant", stagedVariant);
            if (ChromaticPreview.enable)
                ChromaticPreview.enable();
        } else if (plan.persistTheme) {
            Signal.commitPreview();
            const keepWallpaper = plan.persistWallpaper ? plan.targetWallpaperPath : (Wallpapers.actualCurrent || "");
            ThemePipeline.applyTheme(plan.targetThemeId, keepWallpaper);
        } else {
            Signal.commitPreview();
            if (plan.persistWallpaper)
                Wallpapers.setWallpaper(plan.targetWallpaperPath);
        }
        let needSave = false;
        if (plan.persistPersonality && plan.targetPersonality !== "") {
            Config.appearance.personality = plan.targetPersonality;
            root._committedPersonalityToKeep = PresetApply.applying ? plan.targetPersonality : "";
            needSave = true;
            personalityApplyProc.command = ["horneroctl", "appearance", "personality", "set", plan.targetPersonality, "--yes"];
            personalityApplyProc.running = true;
        } else {
            root._committedPersonalityToKeep = "";
        }
        if (plan.persistWorkspaceFace && plan.targetWorkspaceFace !== "") {
            Config.bar.workspaces.face = plan.targetWorkspaceFace;
            root._committedWorkspaceFaceToKeep = PresetApply.applying ? plan.targetWorkspaceFace : "";
            needSave = true;
        } else {
            root._committedWorkspaceFaceToKeep = "";
        }
        if (needSave)
            Config.save();
        if (plan.persistExperienceMode && plan.targetExperienceMode !== "") {
            if (Experience.mode !== plan.targetExperienceMode)
                Experience.set(plan.targetExperienceMode, "welcome");
        }
        if (!plan.persistWallpaper && Wallpapers.showPreview)
            Wallpapers.stopPreview();
    }

    function revert(): void {
        if (!root.active)
            return;
        const plan = TxModel.revert(root._tx);
        root._previewCompId = "";
        root._stagedChromaticVariant = "";
        root._pendingChromaticVariant = "";
        keepSettleTimer.stop();
        Signal.cancelPreview();
        if (ChromaticPreview.cancel)
            ChromaticPreview.cancel();
        Wallpapers.stopPreview();
        let startedOrQueuedPreset = false;
        if (plan.baseline) {
            if (root._themeChangedOnDisk && plan.baseline.themeId) {
                if (plan.baseline.themeId === "hornero-chromatic")
                    ChromaticPreview.enable();
                else
                    ThemePipeline.applyTheme(plan.baseline.themeId, plan.baseline.wallpaperPath || Wallpapers.actualCurrent || "");
            }
            if (root._layoutChangedOnDisk && plan.baseline.layoutPreset) {
                root.currentLayoutPreset = plan.baseline.layoutPreset;
                PresetApply.apply(plan.baseline.layoutPreset, plan.baseline.layoutPreset, false);
                startedOrQueuedPreset = true;
            }
            const presetInFlight = PresetApply.applying || startedOrQueuedPreset;
            let needSave = false;
            if (plan.baseline.personality && plan.baseline.personality !== "") {
                if (Config.appearance.personality !== plan.baseline.personality)
                    Config.appearance.personality = plan.baseline.personality;
                root._committedPersonalityToKeep = presetInFlight ? plan.baseline.personality : "";
                if (plan.restorePersonality || presetInFlight)
                    needSave = true;
            } else {
                root._committedPersonalityToKeep = "";
            }
            if (plan.baseline.workspaceFace && plan.baseline.workspaceFace !== "") {
                if (Config.bar.workspaces.face !== plan.baseline.workspaceFace)
                    Config.bar.workspaces.face = plan.baseline.workspaceFace;
                root._committedWorkspaceFaceToKeep = presetInFlight ? plan.baseline.workspaceFace : "";
                if (plan.restoreWorkspaceFace || presetInFlight)
                    needSave = true;
            } else {
                root._committedWorkspaceFaceToKeep = "";
            }
            if (needSave)
                Config.save();
            if (plan.baseline.experienceMode && plan.baseline.experienceMode !== "" && Experience.mode !== plan.baseline.experienceMode)
                Experience.set(plan.baseline.experienceMode, "welcome");
        } else {
            root._committedPersonalityToKeep = "";
            root._committedWorkspaceFaceToKeep = "";
        }
        root._tx = plan.tx;
        root._layoutChangedOnDisk = false;
        root._themeChangedOnDisk = false;
        root._writeTxFile();
        root.lastStatus = qsTr("Reverted to previous look");
    }

    function _reapplyCommittedKeep(): void {
        let changed = false;
        if (root._committedPersonalityToKeep !== "" && Config.appearance.personality !== root._committedPersonalityToKeep) {
            Config.appearance.personality = root._committedPersonalityToKeep;
            changed = true;
        }
        if (root._committedWorkspaceFaceToKeep !== "" && Config.bar.workspaces.face !== root._committedWorkspaceFaceToKeep) {
            Config.bar.workspaces.face = root._committedWorkspaceFaceToKeep;
            changed = true;
        }
        if (changed || root._committedPersonalityToKeep !== "" || root._committedWorkspaceFaceToKeep !== "")
            Config.save();
    }

    Timer {
        id: keepSettleTimer

        interval: Layouts.settleMs + 250
        repeat: false
        onTriggered: {
            root._committedPersonalityToKeep = "";
            root._committedWorkspaceFaceToKeep = "";
        }
    }

    Connections {
        target: Config.appearance
        enabled: !root.active && root._committedPersonalityToKeep !== ""

        function onPersonalityChanged(): void {
            if (Config.appearance.personality !== root._committedPersonalityToKeep) {
                Config.appearance.personality = root._committedPersonalityToKeep;
                Config.save();
            }
        }
    }

    Connections {
        target: Config.bar.workspaces
        enabled: !root.active && root._committedWorkspaceFaceToKeep !== ""

        function onFaceChanged(): void {
            if (Config.bar.workspaces.face !== root._committedWorkspaceFaceToKeep) {
                Config.bar.workspaces.face = root._committedWorkspaceFaceToKeep;
                Config.save();
            }
        }
    }

    Connections {
        target: ChromaticPreview

        function onVariantSchemesChanged(): void {
            if (!root.active || root._pendingChromaticVariant === "")
                return;
            const scheme = ChromaticPreview.variantSchemes?.[root._pendingChromaticVariant];
            if (scheme) {
                root._pendingChromaticVariant = "";
                Signal.beginPreview(scheme);
            }
        }
    }

    Connections {
        target: PresetApply

        function onFinished(ok: bool, name: string): void {
            if (root.active && root._tx.staged) {
                if (root._tx.staged.personality && root._tx.staged.personality !== "" && Config.appearance.personality !== root._tx.staged.personality)
                    Config.appearance.personality = root._tx.staged.personality;
                if (root._tx.staged.workspaceFace && root._tx.staged.workspaceFace !== "" && Config.bar.workspaces.face !== root._tx.staged.workspaceFace)
                    Config.bar.workspaces.face = root._tx.staged.workspaceFace;
            } else if (root._committedPersonalityToKeep !== "" || root._committedWorkspaceFaceToKeep !== "") {
                root._reapplyCommittedKeep();
                Qt.callLater(() => {
                    if (!PresetApply.applying && !root.active && (root._committedPersonalityToKeep !== "" || root._committedWorkspaceFaceToKeep !== "")) {
                        root._reapplyCommittedKeep();
                        keepSettleTimer.restart();
                    }
                });
            }
        }
    }

    function checkAndRecoverOnStartup(): bool {
        if (!TxModel.needsCrashRecovery(root._tx))
            return false;
        const b = root._tx.baseline || ({});
        if (b.themeId && b.themeId !== "hornero-chromatic")
            ThemePipeline.applyTheme(b.themeId, b.wallpaperPath || "");
        else if (b.wallpaperPath)
            Wallpapers.setWallpaper(b.wallpaperPath);
        if (b.layoutPreset) {
            root.currentLayoutPreset = b.layoutPreset;
            PresetApply.apply(b.layoutPreset, b.layoutPreset, false);
        }
        let needSave = false;
        if (typeof b.personality === "string" && b.personality !== "") {
            Config.appearance.personality = b.personality;
            root._committedPersonalityToKeep = b.layoutPreset ? b.personality : "";
            needSave = true;
        }
        if (typeof b.workspaceFace === "string" && b.workspaceFace !== "") {
            Config.bar.workspaces.face = b.workspaceFace;
            root._committedWorkspaceFaceToKeep = b.layoutPreset ? b.workspaceFace : "";
            needSave = true;
        }
        if (needSave)
            Config.save();
        if (typeof b.experienceMode === "string" && b.experienceMode !== "" && Experience.isMode(b.experienceMode)) {
            if (Experience.mode !== b.experienceMode)
                Experience.set(b.experienceMode, "welcome");
        }
        root._tx = TxModel.createInitialTx();
        root._writeTxFile();
        Toaster.toast(
            qsTr("Hornero Welcome"),
            qsTr("Restored your previous desktop look after an interrupted Welcome preview."),
            "refresh-alert",
            Toast.Info
        );
        return true;
    }

    Process {
        id: nestApplyProc

        onExited: (exitCode, exitStatus) => {
            const fallbackPlan = root._nestFallbackPlan;
            const fallbackChrom = root._nestFallbackChromatic;
            const fallbackVar = root._nestFallbackChromaticVariant;
            root._nestFallbackPlan = null;
            root._nestFallbackChromatic = false;
            root._nestFallbackChromaticVariant = "";
            if (exitCode !== 0 && fallbackPlan && !root.active) {
                root._applyIndividualPlan(fallbackPlan, fallbackChrom, fallbackVar);
            } else if (exitCode === 0) {
                Signal.reloadFromDisk();
                if (Wallpapers.showPreview)
                    Wallpapers.stopPreview();
                if (fallbackPlan && fallbackPlan.targetExperienceMode && fallbackPlan.targetExperienceMode !== "" && Experience.mode !== fallbackPlan.targetExperienceMode)
                    Experience.set(fallbackPlan.targetExperienceMode, "welcome");
            }
            root.applying = false;
            root.lastStatus = qsTr("Changes applied");
            Toaster.toast(qsTr("Hornero Welcome"), qsTr("Desktop personalization applied."), "circle-check", Toast.Success);
        }
    }

    Process {
        id: personalityApplyProc
    }

    FileView {
        id: txFile

        // Optional crash-recovery state: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.txFilePath
        onLoaded: {
            root._tx = TxModel.parse(text());
            root.ready = true;
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[welcome] could not read ${root.txFilePath}: ${FileViewError.toString(err)}`);
            root._tx = TxModel.createInitialTx();
            root.ready = true;
        }
    }

    FileView {
        id: presetPointerFile

        // Optional preset pointer: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: `${Paths.state}/current-shell-preset`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.currentLayoutPreset = text().trim()
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[welcome] could not read preset pointer: ${FileViewError.toString(err)}`);
            root.currentLayoutPreset = "";
        }
    }
}
