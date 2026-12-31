import Quickshell.Io

JsonObject {
    property bool enabled: true
    property bool showOnHover: true
    // Where the dashboard sits along the top edge: "left", "center" or "right".
    property string align: "center"
    // Overall dashboard scale multiplier (0.75..1.35), default pane width
    // (720..1400 px), and custom tile grid columns (2..4).
    property real scale: 1.0
    property int paneWidth: 968
    property int columns: 3
    // Home composition: "console" (clock, tall media deck hero, thin weather
    // strip), "classic" (the earlier even grid) or "compact" (classic
    // without the media row).
    property string composition: "console"
    // Per-tile and per-tab customization (empty = composition default).
    property list<string> hiddenTiles: []
    property var tileSpans: ({})
    property list<string> tileOrder: []
    property list<string> tabOrder: []
    property list<string> hiddenTabs: []
    property list<string> quickTogglesOrder: ["night", "game", "record"]
    property list<string> hiddenQuickToggles: []
    property int mediaUpdateInterval: 500
    property int resourceUpdateInterval: 1000
    // Probes that fork a process (sensors, GPU read) and the lsblk disk scan
    // run on their own, slower budgets (shell#651).
    property int sensorUpdateInterval: 2000
    property int diskUpdateInterval: 30000
    property int dragThreshold: 50
    // Optional Living Desktop widgets in the dashboard.
    property bool vinylMode: true
    property bool orbitalWeather: true
    property Sizes sizes: Sizes {}
    property Performance performance: Performance {}
    property Workspaces workspaces: Workspaces {}
    property Media media: Media {}

    // The home media deck (docs/DASHBOARD.md, "Media deck").
    component Media: JsonObject {
        // Stereo spectrum columns beside the cover well. Drawn only when
        // motion is not off (Gaming and reduced motion keep the deck still).
        property bool spectrum: true
        // Amber peak-hold tick per band (holds 600 ms, then falls).
        property bool peakHold: true
        // Bands per channel, 8..24.
        property int bands: 12
        // Javi dozes in the empty cover well when nothing plays (needs the
        // mascot, Appearance > Atmosphere).
        property bool javi: true
    }

    component Workspaces: JsonObject {
        property bool showLivePreview: true
        property bool showSpecialWorkspaces: true
        property bool showWindowBadges: true
        property bool showMonitorBadge: true
        property int maxAppIcons: 4
        property int previewHeight: 200
        property bool enableWindowActions: true
    }

    component Performance: JsonObject {
        property bool showBattery: true
        property bool showGpu: true
        property bool showCpu: true
        property bool showMemory: true
        property bool showStorage: true
        property bool showNetwork: true
    }

    component Sizes: JsonObject {
        readonly property int tabIndicatorHeight: 3
        readonly property int tabIndicatorSpacing: 5
        readonly property int infoWidth: 200
        readonly property int infoIconSize: 25
        readonly property int dateTimeWidth: 110
        readonly property int mediaWidth: 200
        readonly property int mediaProgressSweep: 180
        readonly property int mediaProgressThickness: 8
        readonly property int weatherWidth: 250
        readonly property int mediaCoverArtSize: 150
        readonly property int mediaVisualiserSize: 80
        readonly property int resourceSize: 200
    }
}
