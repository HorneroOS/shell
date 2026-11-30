import QtQuick

// A NumberAnimation timed by a named RFC 0001 §3.6 motion (and therefore
// by the active motion level): `kind` picks the curve and its default
// duration, `speed` optionally overrides the duration token.
//
//   Behavior on x { MotionAnim { kind: "settle" } }
//   Behavior on opacity { MotionAnim { kind: "enter"; speed: "quick" } }
//
// settle/settleFast overshoot slightly and are for position, size and
// shape only; use enter/exit/standard for opacity and colour.
NumberAnimation {
    id: root

    property string kind: "standard"
    property string speed: ""

    readonly property var _defaults: ({
            "standard": "medium",
            "enter": "brief",
            "exit": "quick",
            "sweep": "extended",
            "settle": "settle",
            "settleFast": "settleFast"
        })

    readonly property string _requestedToken: speed !== "" ? speed : (_defaults[kind] ?? "medium")
    readonly property bool _fallbackSettle: (_requestedToken === "settle" || _requestedToken === "settleFast") && !Choreography.morph && Choreography.animated
    readonly property string _durationToken: _fallbackSettle ? (_requestedToken === "settle" ? "medium" : "brief") : _requestedToken

    duration: Choreography[_durationToken] ?? Choreography.medium
    easing.type: Easing.BezierSpline
    easing.bezierCurve: (!Choreography.spatial && (kind === "settle" || kind === "settleFast")) ? Choreography.curves.standard : (Choreography.curves[kind] ?? Choreography.curves.standard)
}
