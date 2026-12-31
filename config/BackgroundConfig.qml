import Quickshell.Io

JsonObject {
    property bool enabled: true
    property bool wallpaperEnabled: true
    // How a wallpaper that does not match the screen is placed:
    // "crop" (fill, factory), "fit" (whole image, bars of colour), "stretch" or "center".
    property string wallpaperFit: "crop"
    // Living Desktop wallpaper transition shader & reveal origin.
    // Note: `wallpaperTransitionMs` is the persisted config fallback knob;
    // live shader transitions in `modules/background/Wallpaper.qml` read
    // `Appearance.anim.wallpaperRevealMs` so motion profiles and duration
    // scaling stay unified.
    property string wallpaperTransition: "circular"
    property string wallpaperTransitionOrigin: "cursor"
    property int wallpaperTransitionMs: 650
    // Per-monitor wallpaper overrides (screenName -> path).
    property var perScreenWallpapers: ({})
    property DesktopClock desktopClock: DesktopClock {}
    property Visualiser visualiser: Visualiser {}
    property Video video: Video {}
    property Slideshow slideshow: Slideshow {}

    component DesktopClock: JsonObject {
        property bool enabled: true
        property real scale: 1.0
        property string position: "bottom-right"
        property bool invertColors: false
        property DesktopClockBackground background: DesktopClockBackground {}
        property DesktopClockShadow shadow: DesktopClockShadow {}
    }

    component DesktopClockBackground: JsonObject {
        property bool enabled: false
        property real opacity: 0.7
        property bool blur: true
    }

    component DesktopClockShadow: JsonObject {
        property bool enabled: true
        property real opacity: 0.7
        property real blur: 0.4
    }

    component Video: JsonObject {
        property bool enabled: true
        property bool pauseOnFullscreen: true
        property bool pauseOnGameMode: true
        property bool pauseOnOccluded: true
        property bool batteryLimitEnabled: false
        property int batteryLimit: 20
    }

    component Slideshow: JsonObject {
        property bool enabled: false
        property int intervalMs: 300000
        property string order: "sequential"
        property string scope: "focused"
        property bool pauseOnBattery: true
        property bool pauseOnFullscreen: true
    }

    component Visualiser: JsonObject {
        property bool enabled: true
        property bool autoHide: true
        property bool blur: false
        property real rounding: 1
        property real spacing: 1
    }
}
