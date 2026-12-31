import Quickshell.Io

JsonObject {
    property bool enabled: true
    property bool showOnHover: true
    // Which vertical edge hosts the notification centre: "right" or "left".
    property string edge: "right"
    property int hoverIntentMs: 240
    property int dragThreshold: 80
    property Sizes sizes: Sizes {}

    component Sizes: JsonObject {
        property int width: 430
    }
}
