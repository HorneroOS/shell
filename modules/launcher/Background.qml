import qs.components
import qs.services
import qs.config
import QtQuick
import QtQuick.Shapes
import "../../components/placement/Fillet.js" as Fillet

// Launcher sheet (Signal Bezel §7.1): an attached `panel` surface with a
// 1 px `rule` border on its three free edges and radius `small` on the
// two corners away from the anchor edge. At the anchor edge it grows out
// of the bezel through a machined fillet (see dashboard/Background.qml):
// radius `fillet`, tangent to the junction outline `rule` px inside the
// anchor line; 0 keeps the flush square junction. The host still starts
// this path `rounding` px left of the wrapper, so the first PathMove skips
// that offset.
ShapePath {
    id: root

    required property Wrapper wrapper
    property string edge: "bottom"
    property real fillet: 0
    property real rule: 0
    readonly property bool floating: edge === "center"
    readonly property real dirY: edge === "bottom" ? -1 : 1
    readonly property int filletArcDir: edge === "bottom" ? PathArc.Counterclockwise : PathArc.Clockwise
    readonly property int freeArcDir: edge === "bottom" ? PathArc.Clockwise : PathArc.Counterclockwise
    readonly property real rounding: Config.border.rounding
    readonly property real r: Math.min(VisualTokens.surfaceRadius, wrapper.height / 2, wrapper.width / 2)
    readonly property bool open: wrapper.width > 0 && wrapper.height > 0
    readonly property real c: floating ? 0 : (fillet > 0 ? rule : 0)
    readonly property real f: floating ? 0 : Fillet.fit(fillet, wrapper.height, r, c)
    readonly property real rAnchor: floating ? r : 0

    strokeWidth: open ? VisualTokens.borderWidth : -1
    strokeColor: VisualTokens.softBorderColor
    fillColor: open ? Signal.surface(Signal.palette.panel, "launcher") : "transparent"

    PathMove {
        relativeX: root.rounding - root.f
        relativeY: root.floating ? root.r : 0
    }
    PathLine {
        relativeX: 0
        relativeY: root.dirY * root.c
    }
    PathArc {
        relativeX: root.f
        relativeY: root.dirY * root.f
        radiusX: root.f
        radiusY: root.f
        direction: root.filletArcDir
    }
    PathLine {
        relativeX: 0
        relativeY: root.dirY * (root.wrapper.height - root.r - root.rAnchor - root.f - root.c)
    }
    PathArc {
        relativeX: root.r
        relativeY: root.dirY * root.r
        radiusX: root.r
        radiusY: root.r
        direction: root.freeArcDir
    }
    PathLine {
        relativeX: root.wrapper.width - root.r * 2
        relativeY: 0
    }
    PathArc {
        relativeX: root.r
        relativeY: -root.dirY * root.r
        radiusX: root.r
        radiusY: root.r
        direction: root.freeArcDir
    }
    PathLine {
        relativeX: 0
        relativeY: -root.dirY * (root.wrapper.height - root.r - root.rAnchor - root.f - root.c)
    }
    PathArc {
        relativeX: root.floating ? -root.r : root.f
        relativeY: -root.dirY * (root.floating ? root.r : root.f)
        radiusX: root.floating ? root.r : root.f
        radiusY: root.floating ? root.r : root.f
        direction: root.floating ? PathArc.Counterclockwise : root.filletArcDir
    }
    PathLine {
        relativeX: root.floating ? -(root.wrapper.width - root.r * 2) : 0
        relativeY: root.floating ? 0 : -root.dirY * root.c
    }
    PathArc {
        relativeX: root.floating ? -root.r : 0
        relativeY: root.floating ? root.r : 0
        radiusX: root.floating ? root.r : 0
        radiusY: root.floating ? root.r : 0
        direction: PathArc.Counterclockwise
    }

    Behavior on fillColor {
        CAnim {}
    }
}
