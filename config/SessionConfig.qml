import Quickshell.Io

JsonObject {
    property bool enabled: true
    property int dragThreshold: 30
    property bool vimKeybinds: false
    // Vertical placement along the right edge: "top", "center" or "bottom".
    property string align: "center"
    // When true, Lock and Suspend fire on first press while destructive actions
    // (Log out, Shut down, Hibernate, Restart) still arm-to-confirm.
    property bool confirmDestructiveOnly: false
    property list<string> actionsOrder: ["lock", "suspend", "logout", "shutdown", "hibernate", "reboot"]
    property list<string> hiddenActions: []
    property Icons icons: Icons {}
    property Commands commands: Commands {}

    property Sizes sizes: Sizes {}

    component Icons: JsonObject {
        property string lock: "lock"
        property string suspend: "moon"
        property string logout: "logout"
        property string shutdown: "power"
        property string hibernate: "zzz"
        property string reboot: "refresh"
    }

    component Commands: JsonObject {
        property list<string> lock: ["horneroctl", "lock", "now"]
        property list<string> suspend: ["systemctl", "suspend"]
        property list<string> logout: ["loginctl", "terminate-user", ""]
        property list<string> shutdown: ["systemctl", "poweroff"]
        property list<string> hibernate: ["systemctl", "hibernate"]
        property list<string> reboot: ["systemctl", "reboot"]
    }

    component Sizes: JsonObject {
        property int button: 80
    }
}
