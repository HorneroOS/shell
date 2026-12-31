//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QSG_RENDER_LOOP=threaded
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import "modules"
import "modules/drawers"
import "modules/background"
import "modules/areapicker"
import "modules/companion"
import "modules/plugins"
import "modules/lock"
import "modules/polkit"
import "modules/welcome"
import "modules/keybinds"
import "modules/clipboard"
import "modules/overview"
import "modules/wallpaper"
import qs.services
import Quickshell
import QtQml

ShellRoot {
    // External lock process (shell#257, opt-in): with
    // HORNERO_EXTERNAL_LOCK=1 the standalone lock.qml instance owns
    // session-lock acquisition and this shell's requestLock() no-ops.
    // Unset (default) keeps the in-shell lock exactly as before.
    readonly property bool externalLock: ["1", "true"].includes((Quickshell.env("HORNERO_EXTERNAL_LOCK") ?? "").toLowerCase())
    // Instantiates the Language service at startup so the UI language
    // (Config.general.language, docs/I18N.md) is installed before panes open.
    readonly property string uiLanguage: Language.active
    readonly property bool keepAwakeActive: IdleInhibitor.enabled

    Background {
        lock: lock
    }
    Drawers {}
    AreaPicker {}
    Lock {
        id: lock

        lockOwner: !externalLock
    }
    Binding {
        target: Keybinds
        property: "sessionLocked"
        value: lock.lock.locked || Wallpapers.sessionLocked
    }
    PolkitHost {}

    Shortcuts {}
    KeybindsOverlay {}
    ClipboardHost {}
    OverviewHost {}
    WallpaperGalleryHost {}
    CompanionHost {
        lock: lock.lock
    }
    RadioPanel {}
    PluginHost {}
    PluginLauncherHost {}
    PluginCommandHost {}
    Startup {}
    BatteryMonitor {}
    IdleMonitors {
        lock: lock
    }
}
