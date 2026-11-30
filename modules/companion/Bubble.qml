pragma ComponentBehavior: Bound

import qs.components.motion
import qs.services
import QtQuick

// Companion speech bubble: wrapping text, a max width, edge flipping,
// timed dismissal (owned by CompanionStore), and three themes
// (dark / light / pampa). Purely presentational.
Item {
    id: root

    property string text: ""
    property bool shown: true
    // Preserve last non-empty text during exit FadeAnim so the bubble does
    // not collapse to empty before fading out.
    property string _renderedText: ""
    // Accent kind: "speech" (default), "alert" (warning/error says),
    // or "tip". Only the edge color changes; shape stays identical.
    property string kind: "speech"
    // Resolved theme name: "dark", "light", or "pampa".
    property string theme: "dark"
    property int maxWidth: 240
    // When true the bubble grows leftwards (companion near right edge).
    property bool flip: false

    Accessible.role: Accessible.StaticText
    Accessible.name: root.text

    onTextChanged: {
        if (root.text !== "")
            root._renderedText = root.text;
    }
    Component.onCompleted: {
        if (root.text !== "")
            root._renderedText = root.text;
    }

    visible: opacity > 0
    opacity: root.shown && root.text !== "" ? 1 : 0

    Behavior on opacity {
        FadeAnim {
            leaving: !root.shown || root.text === ""
        }
    }

    readonly property color bg: root.theme === "light" ? (Signal.light ? Signal.palette.lifted : Signal.palette.inverse) : root.theme === "pampa" ? (Signal.light ? Signal.palette.raised : Signal.palette.inverse) : (Signal.light ? Signal.palette.inverse : Signal.palette.panel)
    readonly property color fg: root.theme === "dark" ? (Signal.light ? Signal.palette.onInverse : Signal.palette.ink) : (Signal.light ? Signal.palette.ink : Signal.palette.onInverse)
    readonly property color edge: root.kind === "alert" ? Signal.palette.alert : root.kind === "tip" ? Signal.palette.phosphor : root.theme === "pampa" ? (Signal.light ? Signal.palette.cue : Signal.palette.inverseSignal) : root.theme === "light" ? (Signal.light ? Signal.palette.ruleStrong : Signal.palette.rule) : Signal.palette.ruleStrong

    // Natural width comes from an unwrapped measure probe, never the
    // wrapped label: the label wraps to the bubble width, so sizing the
    // bubble from the label is circular and clips text.
    implicitWidth: Math.min(root.maxWidth, Math.max(80, measure.implicitWidth + 24))
    implicitHeight: label.implicitHeight + 20

    Text {
        id: measure

        visible: false
        text: root._renderedText
        textFormat: Text.PlainText
        font.pixelSize: 13
    }

    Rectangle {
        id: box

        anchors.fill: parent
        radius: 3
        color: root.bg
        border.color: root.edge
        border.width: 1
        opacity: 0.97

        Text {
            id: label

            anchors.fill: parent
            anchors.margins: 12
            anchors.topMargin: 10
            anchors.bottomMargin: 10
            text: root._renderedText
            textFormat: Text.PlainText
            color: root.fg
            font.pixelSize: 13
            wrapMode: Text.Wrap
            maximumLineCount: 6
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }

        // Little tail pointing down at the companion.
        Rectangle {
            width: 12
            height: 12
            color: root.bg
            border.color: root.edge
            border.width: 1
            rotation: 45
            anchors.top: parent.bottom
            anchors.topMargin: -7
            x: root.flip ? parent.width - 34 : 22
        }
    }
}
