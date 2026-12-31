pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import qs.modules.plugins
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    // Region tone: the plain Signal palette, or per-region ink on Cockpit Clear.
    property var tone: ClearInk.neutral

    required property ShellScreen screen
    // Bar edge, for the per-bar overflow key (shell#531).
    property string barEdge: ""

    property color colour: root.tone.ink
    // Orientation of the owning bar (set by Bar.qml); defaults to the
    // primary bar for standalone use.
    property bool vertical: Config.bar.isVerticalFor(screen?.name ?? "")
    // Per-entry options (docs/LAYOUTS.md): showDate, showSeconds, dateFormat
    // override the global bar.clock.* settings for this bar entry.
    property var options: ({})
    readonly property bool showDate: typeof options?.showDate === "boolean" ? options.showDate : Config.bar.clock.showDate
    readonly property bool showSeconds: typeof options?.showSeconds === "boolean" ? options.showSeconds : Config.bar.clock.showSeconds
    readonly property string dateFormat: (typeof options?.dateFormat === "string" && options.dateFormat.trim().length > 0)
        ? options.dateFormat.trim()
        : (Config.bar.clock.dateFormat && Config.bar.clock.dateFormat.trim().length > 0 ? Config.bar.clock.dateFormat.trim() : "ddd d MMM")
    readonly property string formattedDate: Time.format(root.dateFormat)
    // Clean typography (Sans): the time is the same face as every other
    // value, one step larger; the Signal face is Plex Sans Condensed Medium.
    readonly property string timeFamily: Density.clean ? Appearance.font.family.sans : Appearance.font.family.display
    readonly property int timeWeight: {
        const base = Density.clean ? Density.textWeight : Font.Medium;
        return root.tone.weight > Font.Normal ? Math.max(base, root.tone.weight) : base;
    }

    signal popoutRequested(string how)

    implicitWidth: Math.max(24, layout.implicitWidth)
    implicitHeight: Math.max(24, layout.implicitHeight)

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: `${Time.hourStr}:${Time.minuteStr} ${Time.format("dddd, d MMMM yyyy")}`
    onActiveFocusChanged: {
        if (activeFocus)
            FocusMode.reportFocus(false);
    }
    Keys.onReturnPressed: event => {
        root.popoutRequested("keyboard");
        event.accepted = true;
    }
    Keys.onEnterPressed: event => {
        root.popoutRequested("keyboard");
        event.accepted = true;
    }
    Keys.onSpacePressed: event => {
        root.popoutRequested("keyboard");
        event.accepted = true;
    }

    FocusRing {
        radius: Appearance.rounding.small
    }

    Tooltip {
        target: root
        text: Time.format("dddd, d MMMM yyyy")
    }

    StyledRect {
        visible: Config.bar.clock.background && !root.vertical && !root.tone.active
        anchors.fill: parent
        anchors.margins: -Appearance.padding.normal
        color: Signal.tPalette.panel
        radius: Appearance.rounding.small
    }

    MouseArea {
        id: clockHit

        anchors.fill: parent
        z: -1
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popoutRequested("click")
    }

    TactileLayer {
        id: tactile

        anchors.fill: parent
        implicitWidth: Math.max(24, layout.implicitWidth)
        implicitHeight: Math.max(24, layout.implicitHeight)
        interactive: false
        pressed: clockHit.pressed
        hovered: clockHit.containsMouse
        pressScale: 0.96

        GridLayout {
            id: layout

            anchors.centerIn: parent

            flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
            rows: root.vertical ? -1 : 1
            columns: root.vertical ? 1 : -1
            rowSpacing: Appearance.spacing.small
            columnSpacing: Appearance.spacing.small

        Loader {
            Layout.alignment: Qt.AlignCenter

            active: Config.bar.clock.showIcon
            visible: active

            sourceComponent: Glyph {
                size: Density.iconPt
                name: "clock"
                color: root.colour
            }
        }

        // Time (signal-visual-language §4.1): IBM Plex Sans Condensed Medium
        // 18, tabular figures. Hours and minutes sit in fixed-width cells so
        // the clock never changes width between "11:11" and "10:00".
        RowLayout {
            Layout.alignment: Qt.AlignCenter
            spacing: 1

            visible: !root.vertical

            TextMetrics {
                id: hourMetrics

                text: "00"
                font.pointSize: Density.clockPt
                font.family: root.timeFamily
                font.weight: root.timeWeight
                font.features: {
                    "tnum": 1
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline

                text: Time.hourStr
                font.pointSize: Density.clockPt
                font.family: root.timeFamily
                font.weight: root.timeWeight
                font.features: {
                    "tnum": 1
                }
                color: root.colour
                Layout.preferredWidth: hourMetrics.width
                horizontalAlignment: StyledText.AlignRight
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline
                text: ":"
                font.pointSize: Density.clockPt
                font.family: root.timeFamily
                font.weight: root.timeWeight
                color: root.colour
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline

                text: Time.minuteStr
                font.pointSize: Density.clockPt
                font.family: root.timeFamily
                font.weight: root.timeWeight
                font.features: {
                    "tnum": 1
                }
                color: root.colour
                Layout.preferredWidth: hourMetrics.width
                horizontalAlignment: StyledText.AlignLeft
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline
                visible: root.showSeconds
                text: ":"
                font.pointSize: Density.clockPt
                font.family: root.timeFamily
                font.weight: root.timeWeight
                color: root.tone.inkMuted
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline
                visible: root.showSeconds

                text: Time.secondStr
                font.pointSize: Density.clockPt
                font.family: root.timeFamily
                font.weight: root.timeWeight
                font.features: {
                    "tnum": 1
                }
                color: root.tone.inkMuted
                Layout.preferredWidth: hourMetrics.width
                horizontalAlignment: StyledText.AlignLeft
            }

            BarText {
                Layout.leftMargin: Appearance.spacing.small / 2
                Layout.alignment: Qt.AlignBaseline
                visible: Config.services.useTwelveHourClock
                role: "label"
                text: Density.clean ? Time.amPmStr.toLowerCase() : Time.amPmStr
                color: root.tone.inkMuted
                font.weight: root.tone.weight > Font.Normal ? Math.max(Density.textWeight, root.tone.weight) : Density.textWeight
            }

            // Date: `inkMuted` after the time, on the time's baseline. Mono
            // type is upper case ("TUE 17 NOV"); clean type is sentence case.
            BarText {
                Layout.alignment: Qt.AlignBaseline
                Layout.leftMargin: Appearance.spacing.small
                visible: root.showDate

                role: "label"
                text: Density.clean ? root.formattedDate : root.formattedDate.toUpperCase()
                color: root.tone.inkMuted
                font.weight: root.tone.weight > Font.Normal ? Math.max(Density.textWeight, root.tone.weight) : Density.textWeight
            }
        }

        // Keep a rail clock compact: the meridiem shares the minute row
        // instead of stretching the clock to a third full-size line.
        ColumnLayout {
            Layout.alignment: Qt.AlignCenter
            visible: root.vertical
            spacing: 0

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Time.hourStr
                font.pointSize: Density.textPt
                font.family: Density.dataFamily
                color: root.colour
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Time.minuteStr
                font.pointSize: Density.textPt
                font.family: Density.dataFamily
                color: root.colour
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                visible: root.showSeconds
                text: Time.secondStr
                font.pointSize: Density.microPt
                font.family: Density.dataFamily
                color: root.tone.inkMuted
            }

            // Stacked under the minutes: a rail is too narrow for "14 AM".
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                visible: Config.services.useTwelveHourClock && Time.amPmStr !== ""
                text: Time.amPmStr
                font.pointSize: Density.microPt
                font.family: Density.dataFamily
                color: root.tone.inkMuted
            }

            // Compact vertical date when showDate is enabled on a rail.
            BarText {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 2
                visible: root.showDate
                role: "eyebrow"
                text: {
                    const fmt = root.dateFormat === "ddd d MMM" ? "d MMM" : root.dateFormat;
                    const txt = Time.format(fmt);
                    return Density.clean ? txt : txt.toUpperCase();
                }
                color: root.tone.inkMuted
                font.pointSize: Density.microPt
                font.weight: root.tone.weight > Font.Normal ? Math.max(Density.textWeight, root.tone.weight) : Density.textWeight
            }
        }

        // Extension indicators that join this island (shell#439): same
        // icon colour and size as the native items around them.
        PluginBarWidgets {
            vertical: root.vertical
            section: "clock"
            iconColour: root.colour
            textColour: root.colour
            iconSize: Density.iconPt
            textSize: Density.textPt
            microSize: Density.microPt
            textFamily: Density.dataFamily
            textWeight: Density.textWeight
            thickness: Density.inner
            screenName: root.screen?.name ?? ""
            barEdge: root.barEdge
        }
        }
    }
}
