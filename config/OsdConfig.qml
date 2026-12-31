import Quickshell.Io

JsonObject {
    property bool enabled: true
    property int hideDelay: 2000
    // Which vertical edge hosts the OSD: "right" or "left".
    property string edge: "right"
    // Where the OSD sits along the edge: "top", "center" or "bottom".
    property string align: "center"
    property bool enableVolume: true
    property bool enableBrightness: true
    property bool enableMicrophone: true
    property Sizes sizes: Sizes {}

    component Sizes: JsonObject {
        property int sliderWidth: 30
        property int sliderHeight: 150
    }
}
