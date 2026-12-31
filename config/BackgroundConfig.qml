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
        // Optional free-placed coordinates as fractions (0..1) of safe canvas space.
        // -1 uses the 9-slot `position` anchor.
        property real fx: -1
        property real fy: -1
        property bool invertColors: false
        property string timeFormat: "auto"
        property bool showSeconds: false
        property bool showDate: true
        property string layout: "horizontal"
        property string align: "left"
        property int fontWeight: 500
        property string surface: "inherit"
        property int cornerRadius: -1
        property string customColor: ""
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
        // "split-bottom" preserves the default split edge spectrum; "floating"
        // positions a draggable/resizable box using fx/fy/width/height.
        property string layoutMode: "split-bottom"
        property real fx: 0.5
        property real fy: 1.0
        property int width: 720
        property int height: 220
        property int bands: 0
        property string style: "bars"
        property string direction: "bottom"
        property bool peakHold: false
        property string colorRole: "phosphor"
        property string customColor: ""
        property real opacity: 0.6
    }
}
