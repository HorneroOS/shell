pragma Singleton

import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    property alias appearance: adapter.appearance
    property alias general: adapter.general
    property alias background: adapter.background
    property alias bar: adapter.bar
    property alias border: adapter.border
    property alias dashboard: adapter.dashboard
    property alias controlCenter: adapter.controlCenter
    property alias launcher: adapter.launcher
    property alias notifs: adapter.notifs
    property alias osd: adapter.osd
    property alias session: adapter.session
    property alias winfo: adapter.winfo
    property alias keybinds: adapter.keybinds
    property alias lock: adapter.lock
    property alias utilities: adapter.utilities
    property alias sounds: adapter.sounds
    property alias sidebar: adapter.sidebar
    property alias services: adapter.services
    property alias paths: adapter.paths
    property alias plugins: adapter.plugins
    property alias experience: adapter.experience
    property alias layouts: adapter.layouts

    property bool editSessionActive: false
    property bool hasPendingChanges: false

    function beginEditSession(): void {
        editSessionActive = true;
    }

    function endEditSession(): void {
        editSessionActive = false;
    }

    function writeNow(): void {
        timer.restart();
        try {
            // Merge over the on-disk document instead of replacing it:
            // sections the shell does not model (written by horneroctl or
            // a newer shell) must survive a shell-initiated save.
            let config = {};
            try {
                config = JSON.parse(fileView.text());
            } catch (e) {
                config = {};
            }

            const serialized = serializeConfig();
            for (const key of Object.keys(serialized))
                config[key] = serialized[key];
            const out = JSON.stringify(config, null, 2);
            root._expectSelfFileChange = true;
            selfFileChangeCooldown.restart();
            fileView.setText(out);
            recentlySaved = true;
            recentSaveCooldown.restart();
            hasPendingChanges = false;
            const elapsed = timer.elapsedMs();
            if (adapter.utilities.toasts.configLoaded && elapsed > 0)
                Toaster.toast(qsTr("Config saved"), qsTr("Config reloaded in %1ms").arg(elapsed), "settings-check");
        } catch (e) {
            root._expectSelfFileChange = false;
            selfFileChangeCooldown.stop();
            Toaster.toast(qsTr("Failed to serialize config"), e.message, "settings-exclamation", Toast.Error);
        }
    }

    function revertChanges(): void {
        hasPendingChanges = false;
        recentlySaved = false;
        _expectSelfFileChange = false;
        selfFileChangeCooldown.stop();
        fileView.reload();
    }

    // Public save function - call this to persist config changes
    function save(): void {
        if (editSessionActive) {
            hasPendingChanges = true;
            return;
        }
        saveTimer.restart();
        recentlySaved = true;
        recentSaveCooldown.restart();
        hasPendingChanges = false;
    }

    property bool recentlySaved: false
    property bool _expectSelfFileChange: false
    // True once shell.json was read (or found missing) and migrated.
    property bool loaded: false
    signal reloaded()

    ElapsedTimer {
        id: timer
    }

    Timer {
        id: saveTimer

        interval: 500
        onTriggered: {
            writeNow();
        }
    }

    Timer {
        id: recentSaveCooldown

        interval: 2000
        onTriggered: {
            recentlySaved = false;
        }
    }

    Timer {
        id: selfFileChangeCooldown

        interval: 250
        onTriggered: {
            root._expectSelfFileChange = false;
        }
    }

    // One-shot data migration to Hornero Signal (RFC 0001). Rewrites
    // persisted values that name removed Material-era choices; it is not
    // an alias layer — once saved, the old values are gone.
    readonly property var _legacyThemeIds: ({
            "hornero-dark": "hornero-signal-night",
            "hornero-light": "hornero-signal-day",
            "hornero-199x": "hornero-signal-night",
            "neon-city": "hornero-signal-night",
            "vapor-dreams": "hornero-signal-night",
            "soft-morning": "hornero-signal-day",
            "warm-sunset": "hornero-signal-day"
        })
    readonly property var _legacyFontFamilies: ({
            "Rubik": "IBM Plex Sans",
            "CaskaydiaCove NF": "IBM Plex Mono"
        })

    function migrateLegacyAppearance(): bool {
        let changed = false;
        const theme = adapter.appearance.theme;
        if (_legacyThemeIds.hasOwnProperty(theme)) {
            adapter.appearance.theme = _legacyThemeIds[theme];
            changed = true;
        }
        const family = adapter.appearance.font.family;
        if (_legacyFontFamilies.hasOwnProperty(family.sans)) {
            family.sans = _legacyFontFamilies[family.sans];
            changed = true;
        }
        if (_legacyFontFamilies.hasOwnProperty(family.mono)) {
            family.mono = _legacyFontFamilies[family.mono];
            changed = true;
        }
        // Persisted Material-era icon names are not Hornero Glyphs:
        // fall back to the shipped default for that slot.
        const icons = adapter.session.icons;
        for (const key of ["logout", "shutdown", "hibernate", "reboot"]) {
            if (icons[key] && !Glyphs.has(icons[key])) {
                icons[key] = sessionDefaults.icons[key];
                changed = true;
            }
        }
        const levels = adapter.general.battery.warnLevels ?? [];
        const defaultLevels = generalDefaults.battery.warnLevels;
        let levelsChanged = false;
        const migratedLevels = levels.map((level, i) => {
            if (!level || !level.icon || Glyphs.has(level.icon))
                return level;
            levelsChanged = true;
            return Object.assign({}, level, {
                icon: defaultLevels[Math.min(i, defaultLevels.length - 1)]?.icon ?? "battery"
            });
        });
        if (levelsChanged) {
            adapter.general.battery.warnLevels = migratedLevels;
            changed = true;
        }
        const defaultActionIcons = {};
        for (const action of launcherDefaults.actions)
            defaultActionIcons[action.name] = action.icon;
        const actions = adapter.launcher.actions ?? [];
        const migrated = [];
        let actionsChanged = false;
        for (let action of actions) {
            if (action && action.icon && !Glyphs.has(action.icon)) {
                actionsChanged = true;
                action = Object.assign({}, action, {
                    icon: defaultActionIcons[action.name] ?? "terminal-2"
                });
            }
            const command = action?.command ?? [];
            if (command[0] === "autocomplete" && (command[1] === "scheme" || command[1] === "variant")) {
                actionsChanged = true;
                continue;
            }
            if (command[0] === "setMode") {
                actionsChanged = true;
                migrated.push(Object.assign({}, action, {
                    command: ["theme", command[1] === "light" ? "hornero-signal-day" : "hornero-signal-night"]
                }));
                continue;
            }
            if (action?.name === "Random"
                    && command.length === 3
                    && command[0] === "sh"
                    && command[1] === "-c"
                    && command[2] === "f=\"$(find -L \"$HOME/Pictures/Wallpapers\" -type f | shuf -n 1)\"; [ -n \"$f\" ] && horneroctl wallpaper set --yes \"$f\"") {
                actionsChanged = true;
                migrated.push(Object.assign({}, action, {
                    command: ["wallpaper", "random"]
                }));
                continue;
            }
            migrated.push(action);
        }
        if (actionsChanged) {
            adapter.launcher.actions = migrated;
            changed = true;
        }
        return changed;
    }

    // One-shot: the retired Gaming Focus toast switch
    // (utilities.toasts.gameModeChanged) becomes experience.toasts. The
    // adapter ignores the old key, so it is read from the raw file and
    // dropped on the next save.
    function migrateLegacyExperience(raw: string): bool {
        let data;
        try {
            data = JSON.parse(raw);
        } catch (e) {
            return false;
        }
        const legacy = data?.utilities?.toasts?.gameModeChanged;
        if (typeof legacy !== "boolean")
            return false;
        if (data?.experience?.toasts === undefined)
            adapter.experience.toasts = legacy;
        return true;
    }

    // One-shot: `Config loaded` and `Num lock` toasts were on by default and
    // fire on every reload/boot (visual audit VA-15). Existing configs that
    // still carry them are switched off once; the marker keeps a later
    // opt-in from being reset.
    function migrateRoutineToasts(raw: string): bool {
        let data;
        try {
            data = JSON.parse(raw);
        } catch (e) {
            return false;
        }
        const toasts = data?.utilities?.toasts;
        if (toasts?.routineQuiet === true)
            return false;
        adapter.utilities.toasts.configLoaded = false;
        adapter.utilities.toasts.numLockChanged = false;
        adapter.utilities.toasts.routineQuiet = true;
        return true;
    }

    // Pristine compiled defaults for the migration above.
    SessionConfig {
        id: sessionDefaults
    }

    GeneralConfig {
        id: generalDefaults
    }

    LauncherConfig {
        id: launcherDefaults
    }

    // Helper function to serialize the config object
    function serializeConfig(): var {
        return {
            appearance: serializeAppearance(),
            general: serializeGeneral(),
            background: serializeBackground(),
            bar: serializeBar(),
            border: serializeBorder(),
            dashboard: serializeDashboard(),
            controlCenter: serializeControlCenter(),
            launcher: serializeLauncher(),
            notifs: serializeNotifs(),
            osd: serializeOsd(),
            session: serializeSession(),
            winfo: serializeWinfo(),
            keybinds: serializeKeybinds(),
            lock: serializeLock(),
            utilities: serializeUtilities(),
            sounds: serializeSounds(),
            sidebar: serializeSidebar(),
            services: serializeServices(),
            paths: serializePaths(),
            plugins: serializePlugins(),
            experience: serializeExperience(),
            layouts: serializeLayouts()
        };
    }

    function serializeAppearance(): var {
        return {
            theme: appearance.theme,
            personality: appearance.personality,
            highContrast: appearance.highContrast,
            reducedMotion: appearance.reducedMotion,
            motionProfile: appearance.motionProfile,
            cozyChips: appearance.cozyChips,
            rounding: {
                scale: appearance.rounding.scale
            },
            spacing: {
                scale: appearance.spacing.scale
            },
            padding: {
                scale: appearance.padding.scale
            },
            font: {
                family: {
                    sans: appearance.font.family.sans,
                    mono: appearance.font.family.mono,
                    display: appearance.font.family.display
                },
                size: {
                    scale: appearance.font.size.scale
                },
                weight: {
                    shift: appearance.font.weight.shift
                }
            },
            anim: {
                mediaGifSpeedAdjustment: appearance.anim.mediaGifSpeedAdjustment,
                sessionGifSpeed: appearance.anim.sessionGifSpeed,
                curveStyle: appearance.anim.curveStyle,
                trailRatio: appearance.anim.trailRatio,
                durations: {
                    scale: appearance.anim.durations.scale
                }
            },
            glow: {
                intensity: appearance.glow.intensity,
                limit: appearance.glow.limit
            },
            sliders: {
                readout: appearance.sliders.readout,
                readoutHold: appearance.sliders.readoutHold
            },
            atmosphere: {
                enabled: appearance.atmosphere.enabled,
                lamp: appearance.atmosphere.lamp,
                warmth: appearance.atmosphere.warmth,
                innerLight: appearance.atmosphere.innerLight,
                vignette: appearance.atmosphere.vignette,
                grain: appearance.atmosphere.grain,
                scanlines: appearance.atmosphere.scanlines,
                plateTracking: appearance.atmosphere.plateTracking,
                mascot: appearance.atmosphere.mascot,
                tone: appearance.atmosphere.tone
            },
            transparency: {
                enabled: appearance.transparency.enabled,
                base: appearance.transparency.base,
                layers: appearance.transparency.layers,
                elements: appearance.transparency.elements
            },
            accent: {
                color: appearance.accent.color,
                perMode: {
                    dark: appearance.accent.perMode.dark,
                    light: appearance.accent.perMode.light
                },
                perExperience: appearance.accent.perExperience
            },
            chromatic: {
                source: appearance.chromatic.source,
                seeds: appearance.chromatic.seeds,
                variant: appearance.chromatic.variant,
                mode: appearance.chromatic.mode,
                contrast: appearance.chromatic.contrast,
                surfaceDepth: appearance.chromatic.surfaceDepth,
                chroma: appearance.chromatic.chroma,
                hueShift: appearance.chromatic.hueShift,
                follow: appearance.chromatic.follow,
                perMode: {
                    dark: {
                        variant: appearance.chromatic.perMode.dark.variant
                    },
                    light: {
                        variant: appearance.chromatic.perMode.light.variant
                    }
                },
                fallback: {
                    dark: appearance.chromatic.fallback.dark,
                    light: appearance.chromatic.fallback.light
                },
                transition: appearance.chromatic.transition
            }
        };
    }

    function serializeGeneral(): var {
        return {
            logo: general.logo,
            language: general.language,
            apps: {
                terminal: general.apps.terminal,
                audio: general.apps.audio,
                playback: general.apps.playback,
                explorer: general.apps.explorer
            },
            idle: {
                keepAwake: general.idle.keepAwake,
                lockBeforeSleep: general.idle.lockBeforeSleep,
                inhibitWhenAudio: general.idle.inhibitWhenAudio,
                timeouts: general.idle.timeouts
            },
            battery: {
                warnLevels: general.battery.warnLevels,
                criticalLevel: general.battery.criticalLevel
            }
        };
    }

    function serializeBackground(): var {
        return {
            enabled: background.enabled,
            wallpaperEnabled: background.wallpaperEnabled,
            wallpaperFit: background.wallpaperFit,
            wallpaperTransition: background.wallpaperTransition,
            wallpaperTransitionOrigin: background.wallpaperTransitionOrigin,
            wallpaperTransitionMs: background.wallpaperTransitionMs,
            perScreenWallpapers: background.perScreenWallpapers,
            desktopClock: {
                enabled: background.desktopClock.enabled,
                scale: background.desktopClock.scale,
                position: background.desktopClock.position,
                fx: background.desktopClock.fx,
                fy: background.desktopClock.fy,
                invertColors: background.desktopClock.invertColors,
                timeFormat: background.desktopClock.timeFormat,
                showSeconds: background.desktopClock.showSeconds,
                showDate: background.desktopClock.showDate,
                layout: background.desktopClock.layout,
                align: background.desktopClock.align,
                fontWeight: background.desktopClock.fontWeight,
                surface: background.desktopClock.surface,
                cornerRadius: background.desktopClock.cornerRadius,
                customColor: background.desktopClock.customColor,
                background: {
                    enabled: background.desktopClock.background.enabled,
                    opacity: background.desktopClock.background.opacity,
                    blur: background.desktopClock.background.blur
                },
                shadow: {
                    enabled: background.desktopClock.shadow.enabled,
                    opacity: background.desktopClock.shadow.opacity,
                    blur: background.desktopClock.shadow.blur
                }
            },
            visualiser: {
                enabled: background.visualiser.enabled,
                autoHide: background.visualiser.autoHide,
                blur: background.visualiser.blur,
                rounding: background.visualiser.rounding,
                spacing: background.visualiser.spacing,
                layoutMode: background.visualiser.layoutMode,
                fx: background.visualiser.fx,
                fy: background.visualiser.fy,
                width: background.visualiser.width,
                height: background.visualiser.height,
                bands: background.visualiser.bands,
                style: background.visualiser.style,
                direction: background.visualiser.direction,
                peakHold: background.visualiser.peakHold,
                colorRole: background.visualiser.colorRole,
                customColor: background.visualiser.customColor,
                opacity: background.visualiser.opacity
            },
            video: {
                enabled: background.video.enabled,
                pauseOnFullscreen: background.video.pauseOnFullscreen,
                pauseOnGameMode: background.video.pauseOnGameMode,
                pauseOnOccluded: background.video.pauseOnOccluded,
                batteryLimitEnabled: background.video.batteryLimitEnabled,
                batteryLimit: background.video.batteryLimit
            },
            slideshow: {
                enabled: background.slideshow.enabled,
                intervalMs: background.slideshow.intervalMs,
                order: background.slideshow.order,
                scope: background.slideshow.scope,
                pauseOnBattery: background.slideshow.pauseOnBattery,
                pauseOnFullscreen: background.slideshow.pauseOnFullscreen
            }
        };
    }

    function serializeBar(): var {
        return {
            persistent: bar.persistent,
            showOnHover: bar.showOnHover,
            revealDelayMs: bar.revealDelayMs,
            hideDelayMs: bar.hideDelayMs,
            revealEdgePx: bar.revealEdgePx,
            hideMiddleOnDesktop: bar.hideMiddleOnDesktop,
            clearStyle: bar.clearStyle,
            clearInk: {
                strength: bar.clearInk.strength,
                outline: bar.clearInk.outline,
                polarity: bar.clearInk.polarity
            },
            typeface: bar.typeface,
            mark: bar.mark,
            dragThreshold: bar.dragThreshold,
            perScreen: bar.perScreen,
            bars: bar.bars,
            scrollActions: {
                workspaces: bar.scrollActions.workspaces,
                volume: bar.scrollActions.volume,
                brightness: bar.scrollActions.brightness
            },
            popouts: {
                activeWindow: bar.popouts.activeWindow,
                tray: bar.popouts.tray,
                statusIcons: bar.popouts.statusIcons
            },
            workspaces: {
                face: bar.workspaces.face,
                shown: bar.workspaces.shown,
                maxWindowIcons: bar.workspaces.maxWindowIcons,
                glyphScale: bar.workspaces.glyphScale,
                activeIndicator: bar.workspaces.activeIndicator,
                occupiedBg: bar.workspaces.occupiedBg,
                showWindows: bar.workspaces.showWindows,
                showWindowsOnSpecialWorkspaces: bar.workspaces.showWindowsOnSpecialWorkspaces,
                activeTrail: bar.workspaces.activeTrail,
                trailRatio: bar.workspaces.trailRatio,
                showUnoccupied: bar.workspaces.showUnoccupied,
                activeOnly: bar.workspaces.activeOnly,
                gapBreaks: bar.workspaces.gapBreaks,
                activeInset: bar.workspaces.activeInset,
                perMonitorWorkspaces: bar.workspaces.perMonitorWorkspaces,
                label: bar.workspaces.label,
                occupiedLabel: bar.workspaces.occupiedLabel,
                activeLabel: bar.workspaces.activeLabel,
                capitalisation: bar.workspaces.capitalisation,
                specialWorkspaceIcons: bar.workspaces.specialWorkspaceIcons
            },
            activeWindow: {
                compact: bar.activeWindow.compact,
                inverted: bar.activeWindow.inverted,
                maxWidth: bar.activeWindow.maxWidth,
                showIcon: bar.activeWindow.showIcon
            },
            tray: {
                background: bar.tray.background,
                recolour: bar.tray.recolour,
                compact: bar.tray.compact,
                iconSize: bar.tray.iconSize,
                iconSubs: bar.tray.iconSubs,
                hiddenIcons: bar.tray.hiddenIcons
            },
            extensions: {
                background: bar.extensions.background,
                recolour: bar.extensions.recolour,
                compact: bar.extensions.compact,
                iconSize: bar.extensions.iconSize,
                iconSubs: bar.extensions.iconSubs,
                hiddenIcons: bar.extensions.hiddenIcons,
                itemMaxWidth: bar.extensions.itemMaxWidth,
                sectionBudget: bar.extensions.sectionBudget,
                islandBudget: bar.extensions.islandBudget
            },
            status: {
                showAudio: bar.status.showAudio,
                showMicrophone: bar.status.showMicrophone,
                showKbLayout: bar.status.showKbLayout,
                showNetwork: bar.status.showNetwork,
                showWifi: bar.status.showWifi,
                showBluetooth: bar.status.showBluetooth,
                showBattery: bar.status.showBattery,
                showLockStatus: bar.status.showLockStatus
            },
            clock: {
                showIcon: bar.clock.showIcon,
                showDate: bar.clock.showDate,
                showSeconds: bar.clock.showSeconds,
                dateFormat: bar.clock.dateFormat,
                background: bar.clock.background
            },
            sizes: {
                innerWidth: bar.sizes.innerWidth,
                islandInset: bar.sizes.islandInset,
                autoDensity: bar.sizes.autoDensity,
                densityScale: bar.sizes.densityScale,
                contentScale: bar.sizes.contentScale,
                iconScale: bar.sizes.iconScale,
                textScale: bar.sizes.textScale,
                itemSpacing: bar.sizes.itemSpacing,
                textWeight: bar.sizes.textWeight,
                windowPreviewSize: bar.sizes.windowPreviewSize,
                trayMenuWidth: bar.sizes.trayMenuWidth,
                batteryWidth: bar.sizes.batteryWidth,
                networkWidth: bar.sizes.networkWidth,
                kbLayoutWidth: bar.sizes.kbLayoutWidth,
                popoutScale: bar.sizes.popoutScale
            },
            excludedScreens: bar.excludedScreens
        };
    }

    function serializeBorder(): var {
        return {
            frameEnabled: border.frameEnabled,
            thickness: border.thickness,
            rounding: border.rounding,
            edgeWidth: border.edgeWidth,
            fillet: border.fillet
        };
    }

    function serializeDashboard(): var {
        return {
            enabled: dashboard.enabled,
            showOnHover: dashboard.showOnHover,
            align: dashboard.align,
            scale: dashboard.scale,
            paneWidth: dashboard.paneWidth,
            columns: dashboard.columns,
            composition: dashboard.composition,
            hiddenTiles: dashboard.hiddenTiles,
            tileSpans: dashboard.tileSpans,
            tileOrder: dashboard.tileOrder,
            tabOrder: dashboard.tabOrder,
            hiddenTabs: dashboard.hiddenTabs,
            quickTogglesOrder: dashboard.quickTogglesOrder,
            hiddenQuickToggles: dashboard.hiddenQuickToggles,
            mediaUpdateInterval: dashboard.mediaUpdateInterval,
            resourceUpdateInterval: dashboard.resourceUpdateInterval,
            sensorUpdateInterval: dashboard.sensorUpdateInterval,
            diskUpdateInterval: dashboard.diskUpdateInterval,
            dragThreshold: dashboard.dragThreshold,
            vinylMode: dashboard.vinylMode,
            orbitalWeather: dashboard.orbitalWeather,
            performance: {
                showBattery: dashboard.performance.showBattery,
                showGpu: dashboard.performance.showGpu,
                showCpu: dashboard.performance.showCpu,
                showMemory: dashboard.performance.showMemory,
                showStorage: dashboard.performance.showStorage,
                showNetwork: dashboard.performance.showNetwork
            },
            workspaces: {
                showLivePreview: dashboard.workspaces.showLivePreview,
                showSpecialWorkspaces: dashboard.workspaces.showSpecialWorkspaces,
                showWindowBadges: dashboard.workspaces.showWindowBadges,
                showMonitorBadge: dashboard.workspaces.showMonitorBadge,
                maxAppIcons: dashboard.workspaces.maxAppIcons,
                previewHeight: dashboard.workspaces.previewHeight,
                enableWindowActions: dashboard.workspaces.enableWindowActions
            },
            media: {
                spectrum: dashboard.media.spectrum,
                peakHold: dashboard.media.peakHold,
                bands: dashboard.media.bands,
                javi: dashboard.media.javi
            },
            sizes: {
                tabIndicatorHeight: dashboard.sizes.tabIndicatorHeight,
                tabIndicatorSpacing: dashboard.sizes.tabIndicatorSpacing,
                infoWidth: dashboard.sizes.infoWidth,
                infoIconSize: dashboard.sizes.infoIconSize,
                dateTimeWidth: dashboard.sizes.dateTimeWidth,
                mediaWidth: dashboard.sizes.mediaWidth,
                mediaProgressSweep: dashboard.sizes.mediaProgressSweep,
                mediaProgressThickness: dashboard.sizes.mediaProgressThickness,
                weatherWidth: dashboard.sizes.weatherWidth,
                mediaCoverArtSize: dashboard.sizes.mediaCoverArtSize,
                mediaVisualiserSize: dashboard.sizes.mediaVisualiserSize,
                resourceSize: dashboard.sizes.resourceSize
            }
        };
    }

    function serializeControlCenter(): var {
        return {
            sizes: {
                heightMult: controlCenter.sizes.heightMult,
                ratio: controlCenter.sizes.ratio
            },
            undoSeconds: controlCenter.undoSeconds,
            appearanceOpenSections: controlCenter.appearanceOpenSections,
            appearanceHoverPreview: controlCenter.appearanceHoverPreview
        };
    }

    function serializeLauncher(): var {
        return {
            enabled: launcher.enabled,
            showOnHover: launcher.showOnHover,
            edge: launcher.edge,
            align: launcher.align,
            searchPosition: launcher.searchPosition,
            showCategoryBar: launcher.showCategoryBar,
            maxShown: launcher.maxShown,
            maxWallpapers: launcher.maxWallpapers,
            specialPrefix: launcher.specialPrefix,
            actionPrefix: launcher.actionPrefix,
            enableDangerousActions: launcher.enableDangerousActions,
            dragThreshold: launcher.dragThreshold,
            vimKeybinds: launcher.vimKeybinds,
            favouriteApps: launcher.favouriteApps,
            hiddenApps: launcher.hiddenApps,
            useFuzzy: {
                apps: launcher.useFuzzy.apps,
                actions: launcher.useFuzzy.actions,
                wallpapers: launcher.useFuzzy.wallpapers
            },
            sizes: {
                itemWidth: launcher.sizes.itemWidth,
                itemHeight: launcher.sizes.itemHeight,
                wallpaperWidth: launcher.sizes.wallpaperWidth,
                wallpaperHeight: launcher.sizes.wallpaperHeight
            },
            actions: launcher.actions
        };
    }

    function serializeNotifs(): var {
        return {
            expire: notifs.expire,
            edge: notifs.edge,
            align: notifs.align,
            defaultExpireTimeout: notifs.defaultExpireTimeout,
            clearThreshold: notifs.clearThreshold,
            expandThreshold: notifs.expandThreshold,
            actionOnClick: notifs.actionOnClick,
            groupPreviewNum: notifs.groupPreviewNum,
            openExpanded: notifs.openExpanded,
            timeoutTick: notifs.timeoutTick,
            sizes: {
                width: notifs.sizes.width,
                image: notifs.sizes.image,
                badge: notifs.sizes.badge
            }
        };
    }

    function serializeOsd(): var {
        return {
            enabled: osd.enabled,
            hideDelay: osd.hideDelay,
            edge: osd.edge,
            align: osd.align,
            enableVolume: osd.enableVolume,
            enableBrightness: osd.enableBrightness,
            enableMicrophone: osd.enableMicrophone,
            sizes: {
                sliderWidth: osd.sizes.sliderWidth,
                sliderHeight: osd.sizes.sliderHeight
            }
        };
    }

    function serializeSession(): var {
        return {
            enabled: session.enabled,
            dragThreshold: session.dragThreshold,
            vimKeybinds: session.vimKeybinds,
            align: session.align,
            confirmDestructiveOnly: session.confirmDestructiveOnly,
            actionsOrder: session.actionsOrder,
            hiddenActions: session.hiddenActions,
            icons: {
                lock: session.icons.lock,
                suspend: session.icons.suspend,
                logout: session.icons.logout,
                shutdown: session.icons.shutdown,
                hibernate: session.icons.hibernate,
                reboot: session.icons.reboot
            },
            commands: {
                lock: session.commands.lock,
                suspend: session.commands.suspend,
                logout: session.commands.logout,
                shutdown: session.commands.shutdown,
                hibernate: session.commands.hibernate,
                reboot: session.commands.reboot
            },
            sizes: {
                button: session.sizes.button
            }
        };
    }

    function serializeKeybinds(): var {
        return {
            overlay: {
                runOnEnter: keybinds.overlay.runOnEnter,
                closeAfterRun: keybinds.overlay.closeAfterRun,
                showSubmaps: keybinds.overlay.showSubmaps,
                showMouse: keybinds.overlay.showMouse,
                compact: keybinds.overlay.compact
            },
            superHold: {
                enabled: keybinds.superHold.enabled,
                holdMs: keybinds.superHold.holdMs,
                tapLauncher: keybinds.superHold.tapLauncher,
                tapMaxMs: keybinds.superHold.tapMaxMs
            }
        };
    }

    function serializeWinfo(): var {
        return {
            sizes: {
                heightMult: winfo.sizes.heightMult,
                detailsWidth: winfo.sizes.detailsWidth
            }
        };
    }

    function serializeLock(): var {
        return {
            hideNotifs: lock.hideNotifs,
            enableFprint: lock.enableFprint,
            maxFprintTries: lock.maxFprintTries,
            diagonalRule: lock.diagonalRule,
            layout: lock.layout,
            clockScale: lock.clockScale,
            showMediaCard: lock.showMediaCard,
            showWeather: lock.showWeather,
            showSystemBadges: lock.showSystemBadges,
            blurWallpaper: lock.blurWallpaper,
            scrimOpacity: lock.scrimOpacity,
            sizes: {
                heightMult: lock.sizes.heightMult,
                ratio: lock.sizes.ratio,
                centerWidth: lock.sizes.centerWidth
            }
        };
    }

    function serializeSounds(): var {
        return {
            enabled: sounds.enabled,
            volume: sounds.volume,
            theme: sounds.theme,
            alwaysChime: sounds.alwaysChime,
            events: {
                notification: sounds.events.notification,
                battery: sounds.events.battery,
                charger: sounds.events.charger
            }
        };
    }

    function serializeUtilities(): var {
        return {
            enabled: utilities.enabled,
            showOnHover: utilities.showOnHover,
            align: utilities.align,
            maxToasts: utilities.maxToasts,
            toastCorner: utilities.toastCorner,
            cardOrder: utilities.cardOrder,
            cardDensity: utilities.cardDensity,
            hiddenCards: utilities.hiddenCards,
            toggleSpans: utilities.toggleSpans,
            toggleOrder: utilities.toggleOrder,
            hiddenToggles: utilities.hiddenToggles,
            toggleColumns: utilities.toggleColumns,
            showCaptureStrip: utilities.showCaptureStrip,
            tabOrder: utilities.tabOrder,
            hiddenTabs: utilities.hiddenTabs,
            sizes: {
                width: utilities.sizes.width,
                toastWidth: utilities.sizes.toastWidth
            },
            toasts: {
                configLoaded: utilities.toasts.configLoaded,
                chargingChanged: utilities.toasts.chargingChanged,
                dndChanged: utilities.toasts.dndChanged,
                audioOutputChanged: utilities.toasts.audioOutputChanged,
                audioInputChanged: utilities.toasts.audioInputChanged,
                capsLockChanged: utilities.toasts.capsLockChanged,
                numLockChanged: utilities.toasts.numLockChanged,
                kbLayoutChanged: utilities.toasts.kbLayoutChanged,
                kbLimit: utilities.toasts.kbLimit,
                vpnChanged: utilities.toasts.vpnChanged,
                nowPlaying: utilities.toasts.nowPlaying,
                routineQuiet: utilities.toasts.routineQuiet
            },
            vpn: {
                enabled: utilities.vpn.enabled,
                provider: utilities.vpn.provider
            }
        };
    }

    function serializeSidebar(): var {
        return {
            enabled: sidebar.enabled,
            showOnHover: sidebar.showOnHover,
            edge: sidebar.edge,
            hoverIntentMs: sidebar.hoverIntentMs,
            dragThreshold: sidebar.dragThreshold,
            sizes: {
                width: sidebar.sizes.width
            }
        };
    }

    function serializeServices(): var {
        return {
            weatherLocation: services.weatherLocation,
            useFahrenheit: services.useFahrenheit,
            useFahrenheitPerformance: services.useFahrenheitPerformance,
            useTwelveHourClock: services.useTwelveHourClock,
            gpuType: services.gpuType,
            visualiserBars: services.visualiserBars,
            audioIncrement: services.audioIncrement,
            brightnessIncrement: services.brightnessIncrement,
            maxVolume: services.maxVolume,
            smartScheme: services.smartScheme,
            defaultPlayer: services.defaultPlayer,
            playerAliases: services.playerAliases
        };
    }

    function serializePaths(): var {
        return {
            wallpaperDir: paths.wallpaperDir,
            sessionGif: paths.sessionGif,
            mediaGif: paths.mediaGif
        };
    }

    function serializePlugins(): var {
        return {
            settings: plugins.settings,
            instances: plugins.instances,
            quickTiles: plugins.quickTiles,
            desktopWidgetSlots: plugins.desktopWidgetSlots,
            desktopWidgets: plugins.desktopWidgets,
            desktopWidgetEnabled: plugins.desktopWidgetEnabled,
            desktopWidgetStyles: plugins.desktopWidgetStyles,
            desktopSurfaceStyle: plugins.desktopSurfaceStyle,
            desktopSnapGrid: plugins.desktopSnapGrid,
            desktopGridSize: plugins.desktopGridSize,
            desktopShowGrid: plugins.desktopShowGrid,
            desktopGridStyle: plugins.desktopGridStyle,
            desktopSnapGuides: plugins.desktopSnapGuides,
            desktopSafeMargin: plugins.desktopSafeMargin,
            desktopLayoutPresets: plugins.desktopLayoutPresets,
            dashboardLayout: plugins.dashboardLayout,
            safeMode: plugins.safeMode,
            storeRefreshOnOpen: plugins.storeRefreshOnOpen,
            storeShowCost: plugins.storeShowCost,
            storeAutoUpdate: plugins.storeAutoUpdate,
            storeLanguage: plugins.storeLanguage
        };
    }

    function serializeLayouts(): var {
        return {
            overrides: layouts.overrides
        };
    }

    function serializeExperience(): var {
        return {
            modes: experience.modes,
            toasts: experience.toasts,
            deck: experience.deck,
            auto: {
                fullscreenGaming: experience.auto.fullscreenGaming,
                gamePatterns: experience.auto.gamePatterns
            }
        };
    }

    // Runtime shell settings live at $XDG_CONFIG_HOME/hornero/shell.json.
    // A missing user file means compiled defaults apply (see onLoadFailed).
    FileView {
        id: fileView

        path: `${Paths.config}/shell.json`
        watchChanges: true
        onFileChanged: {
            // Skip reload on our own writeNow() flush so we neither loop nor
            // re-run migrations, while still allowing external writes right after.
            if (root._expectSelfFileChange) {
                root._expectSelfFileChange = false;
                selfFileChangeCooldown.stop();
                return;
            }
            timer.restart();
            reload();
        }
        onLoaded: {
            const migratedAppearance = root.migrateLegacyAppearance();
            const migratedExperience = root.migrateLegacyExperience(text());
            const migratedToasts = root.migrateRoutineToasts(text());
            if (migratedAppearance || migratedExperience || migratedToasts)
                root.save();
            root.loaded = true;
            root.reloaded();
            try {
                JSON.parse(text());
                const elapsed = timer.elapsedMs();
                if (adapter.utilities.toasts.configLoaded && elapsed > 0) {
                    Toaster.toast(qsTr("Config loaded"), qsTr("Config loaded in %1ms").arg(elapsed), "settings-check");
                }
            } catch (e) {
                Toaster.toast(qsTr("Failed to load config"), e.message, "settings-exclamation", Toast.Error);
            }
        }
        onLoadFailed: err => {
            root.loaded = true;
            if (err !== FileViewError.FileNotFound)
                Toaster.toast(qsTr("Failed to read config file"), FileViewError.toString(err), "settings-exclamation", Toast.Warning);
        }
        onSaveFailed: err => Toaster.toast(qsTr("Failed to save config"), FileViewError.toString(err), "settings-exclamation", Toast.Error)

        JsonAdapter {
            id: adapter

            property AppearanceConfig appearance: AppearanceConfig {}
            property GeneralConfig general: GeneralConfig {}
            property BackgroundConfig background: BackgroundConfig {}
            property BarConfig bar: BarConfig {}
            property BorderConfig border: BorderConfig {}
            property DashboardConfig dashboard: DashboardConfig {}
            property ControlCenterConfig controlCenter: ControlCenterConfig {}
            property LauncherConfig launcher: LauncherConfig {}
            property NotifsConfig notifs: NotifsConfig {}
            property OsdConfig osd: OsdConfig {}
            property SessionConfig session: SessionConfig {}
            property WInfoConfig winfo: WInfoConfig {}
            property KeybindsConfig keybinds: KeybindsConfig {}
            property LockConfig lock: LockConfig {}
            property UtilitiesConfig utilities: UtilitiesConfig {}
            property SoundsConfig sounds: SoundsConfig {}
            property SidebarConfig sidebar: SidebarConfig {}
            property ServiceConfig services: ServiceConfig {}
            property UserPaths paths: UserPaths {}
            property PluginsConfig plugins: PluginsConfig {}
            property ExperienceConfig experience: ExperienceConfig {}
            property LayoutsConfig layouts: LayoutsConfig {}
        }
    }

    // Kept outside FileView: its default property is the typed
    // `adapter`, so a bare Connections child fails config load on
    // current Quickshell ("Cannot assign ... FileViewAdapter*").
    Connections {
        target: adapter.plugins
        function onSaveRequested(): void {
            root.save();
        }
    }
}
