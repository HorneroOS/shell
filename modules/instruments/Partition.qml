pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.config
import QtQuick

// Partitioned quantity with a dimension line (Signal Bezel §6.4, borrowed
// from Carta): one bar split used / cache / free (`ink`, `inkFaint`,
// empty) and a 1 px `inkFaint` dimension line with 9 px end ticks and
// Plex Mono 11 labels on a `panel` knockout. Shows proportions, never
// motion. `cache` < 0 means the source does not report it.
Item {
    id: root

    property real total: 0
    property real used: 0
    property real cache: -1
    property string usedLabel: ""
    property string cacheLabel: ""
    property string totalLabel: ""
    property color knockout: Signal.palette.panel
    readonly property bool available: total > 0
    readonly property real usedFrac: available ? Math.max(0, Math.min(1, used / total)) : 0
    readonly property real cacheFrac: available && cache > 0 ? Math.max(0, Math.min(1 - usedFrac, cache / total)) : 0
    readonly property real _usedSpanPx: Math.round(usedFrac * dim.width)
    readonly property real _filledEndPx: Math.round((usedFrac + cacheFrac) * dim.width)
    readonly property bool _usedFitsInSpan: usedLabel !== "" && _usedSpanPx > 0 && (usedFallbackMeasure.implicitWidth + 20 < _usedSpanPx)
    readonly property bool _usedNeedsFallback: usedLabel !== "" && !_usedFitsInSpan
    readonly property bool _usedFitsInUnfilledTrack: _usedNeedsFallback && (dim.width - _filledEndPx >= usedFallbackMeasure.implicitWidth + 6)

    implicitHeight: bar.height + 6 + dim.height + (usedOverflowLabel.visible ? usedOverflowLabel.implicitHeight + 2 : 0)
    implicitWidth: 240

    Rectangle {
        id: bar

        readonly property bool pillBar: VisualTokens.meterStyle === "pill"

        width: parent.width
        height: pillBar ? 10 : 12
        color: pillBar ? Qt.alpha(Signal.palette.rule, 0.35) : "transparent"
        border.width: pillBar ? 0 : 1
        border.color: Signal.palette.rule
        radius: pillBar ? height / 2 : VisualTokens.meterStyle === "hairline" ? 3 : 1
        clip: true

        Rectangle {
            x: bar.pillBar ? 0 : 1
            y: bar.pillBar ? 0 : 1
            width: Math.round((bar.width - (bar.pillBar ? 0 : 2)) * root.usedFrac)
            height: bar.height - (bar.pillBar ? 0 : 2)
            radius: bar.pillBar ? height / 2 : 0
            color: bar.pillBar ? Signal.palette.signal : Signal.palette.ink
        }

        Rectangle {
            x: (bar.pillBar ? 0 : 1) + Math.round((bar.width - (bar.pillBar ? 0 : 2)) * root.usedFrac)
            y: bar.pillBar ? 0 : 1
            width: Math.round((bar.width - (bar.pillBar ? 0 : 2)) * root.cacheFrac)
            height: bar.height - (bar.pillBar ? 0 : 2)
            color: Signal.palette.inkFaint
        }
    }

    // Dimension line across the used span, label centred on a knockout.
    Item {
        id: dim

        anchors.top: bar.bottom
        anchors.topMargin: 6
        width: parent.width
        height: 14

        component Span: Item {
            id: span

            property real from: 0
            property real to: 0
            property string label: ""
            readonly property real px: Math.round(span.from * dim.width)
            readonly property real pw: Math.max(0, Math.round((span.to - span.from) * dim.width))

            visible: label !== "" && pw > 0
            x: px
            width: pw
            height: dim.height

            Rectangle {
                visible: VisualTokens.showDimensionTicks
                y: Math.round(span.height / 2)
                width: parent.width
                height: 1
                color: Signal.palette.inkFaint
            }
            Rectangle {
                visible: VisualTokens.showDimensionTicks
                y: Math.round(span.height / 2) - 4
                width: 1
                height: 9
                color: Signal.palette.inkFaint
            }
            Rectangle {
                visible: VisualTokens.showDimensionTicks
                x: parent.width - 1
                y: Math.round(span.height / 2) - 4
                width: 1
                height: 9
                color: Signal.palette.inkFaint
            }
            Rectangle {
                anchors.centerIn: parent
                width: spanLabel.implicitWidth + 8
                height: spanLabel.implicitHeight
                color: VisualTokens.showDimensionTicks ? root.knockout : "transparent"
                visible: spanLabel.implicitWidth + 20 < span.width

                StyledText {
                    id: spanLabel

                    anchors.centerIn: parent
                    mono: VisualTokens.monoEyebrows
                    text: span.label
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }
            }
        }

        Span {
            from: 0
            to: root.usedFrac
            label: root.usedLabel
        }

        Span {
            from: root.usedFrac
            to: root.usedFrac + root.cacheFrac
            label: root.cacheLabel
        }

        // Hidden metric for consistent width calculation regardless of span width.
        StyledText {
            id: usedFallbackMeasure

            visible: false
            mono: VisualTokens.monoEyebrows
            text: root.usedLabel
            font.pointSize: Appearance.font.size.small
        }

        // Right-aligned readout in the unfilled track when the used span is too narrow.
        Rectangle {
            visible: root._usedNeedsFallback && root._usedFitsInUnfilledTrack
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: usedTrackLabel.implicitWidth + 4
            height: usedTrackLabel.implicitHeight
            color: VisualTokens.showDimensionTicks ? root.knockout : "transparent"

            StyledText {
                id: usedTrackLabel

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                mono: VisualTokens.monoEyebrows
                text: root.usedLabel
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }
        }
    }

    // Secondary fallback row only when both the used span and unfilled track are too narrow.
    StyledText {
        id: usedOverflowLabel

        visible: root._usedNeedsFallback && !root._usedFitsInUnfilledTrack
        anchors.top: dim.bottom
        anchors.topMargin: 2
        anchors.right: parent.right
        mono: VisualTokens.monoEyebrows
        text: root.usedLabel
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.small
    }
}
