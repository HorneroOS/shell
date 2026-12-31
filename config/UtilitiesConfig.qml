import Quickshell.Io

JsonObject {
    property bool enabled: true
    property bool showOnHover: true
    // Horizontal corner along the bottom edge: "right" or "left".
    property string align: "right"
    property int maxToasts: 4
    // Toast stack corner: "bottom-right", "bottom-left", "top-right", "top-left".
    property string toastCorner: "bottom-right"
    // Live drawer card, tab, and quick-toggle customization.
    property list<string> cardOrder: []
    property var cardDensity: ({})
    property list<string> hiddenCards: []
    property var toggleSpans: ({})
    property list<string> toggleOrder: ["wifi", "bluetooth", "microphone", "networkSettings", "gaming", "dnd", "vpn"]
    property list<string> hiddenToggles: []
    property int toggleColumns: 4
    property bool showCaptureStrip: true
    property list<string> tabOrder: ["controls", "tools", "window"]
    property list<string> hiddenTabs: []

    property Sizes sizes: Sizes {}
    property Toasts toasts: Toasts {}
    property Vpn vpn: Vpn {}

    component Sizes: JsonObject {
        property int width: 430
        property int toastWidth: 430
    }

    component Toasts: JsonObject {
        // Routine notices stay out of the way unless the user opts in:
        // errors still toast regardless.
        property bool configLoaded: false
        property bool chargingChanged: true
        property bool dndChanged: true
        property bool audioOutputChanged: true
        property bool audioInputChanged: true
        property bool capsLockChanged: true
        property bool numLockChanged: false
        property bool kbLayoutChanged: true
        property bool kbLimit: true
        property bool vpnChanged: true
        property bool nowPlaying: true
        // Set once the one-shot quiet-routine migration has run, so a
        // later opt-in to a routine toast is never reset.
        property bool routineQuiet: false
    }

    component Vpn: JsonObject {
        property bool enabled: false
        property list<var> provider: ["netbird"]
    }
}
