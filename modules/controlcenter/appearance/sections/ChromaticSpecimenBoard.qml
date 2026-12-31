pragma ComponentBehavior: Bound

import qs.config
import qs.services
import QtQuick
import QtQuick.Layouts

// A mini desktop rendered live from a CANDIDATE palette (RFC 0002 §13.3)
// plus live geometry, visual personality, border frame, transparency,
// density, and typography tokens so adjusting any Appearance slider gives
// immediate visual feedback.
Item {
    id: root

    // Flat role map: {ground: "#..", ..., term0: "#.."}.
    property var palette: ({})
    property bool light: false
    // Wallpaper behind the desktop; empty draws the ground colour.
    property string wallpaper: ""
    property var minSurfaceAlpha: ({})

    implicitWidth: 560
    implicitHeight: 356

    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Live desktop preview showing active personality, corner rounding, border frame, transparency, spacing, typography, and candidate palette")

    function c(role: string): color {
        const v = root.palette[role];
        return v ? v : "#808080";
    }

    function surface(role: string): color {
        const minA = root.minSurfaceAlpha[role];
        const baseA = Config.appearance.transparency.enabled ? Math.max(0.22, Math.min(1.0, Config.appearance.transparency.base)) : 1.0;
        const a = typeof minA === "number" ? Math.max(minA, baseA) : baseA;
        return Qt.alpha(root.c(role), a);
    }

    function layerSurface(role: string): color {
        if (!Config.appearance.transparency.enabled)
            return root.c(role);
        const a = Math.max(0.28, Math.min(1.0, Config.appearance.transparency.base * 0.65 + Config.appearance.transparency.layers * 0.35));
        return Qt.alpha(root.c(role), a);
    }

    readonly property string monoFamily: Appearance.font.family.mono
    readonly property string sansFamily: Appearance.font.family.sans

    // Live multi-property visual tokens scaled for the miniature canvas.
    readonly property int bezelInset: Config.border.frameEnabled ? Math.min(10, Math.max(0, Math.round(Config.border.thickness * 0.45))) : 0
    readonly property int bezelRadius: Config.border.frameEnabled ? Math.min(14, Math.max(0, Math.round(Config.border.rounding * 0.45))) : 0
    readonly property int frameStrokeWidth: Config.border.frameEnabled ? Math.max(0, Math.min(3, Config.border.edgeWidth)) : 0
    readonly property int surfaceRadius: Math.min(12, Math.max(0, Math.round(VisualTokens.surfaceRadius * 0.65)))
    readonly property int cardRadius: Math.min(10, Math.max(0, Math.round(VisualTokens.cardRadius * 0.65)))
    readonly property int chipRadius: Math.min(8, Math.max(0, Math.round(2 * Math.max(0, Config.appearance.rounding.scale) * Appearance.personality.roundingBias)))
    readonly property int borderStroke: Math.max(1, VisualTokens.borderWidth)
    readonly property int gap: Math.max(4, Math.min(12, Math.round(8 * Config.appearance.spacing.scale)))
    readonly property int pad: Math.max(4, Math.min(12, Math.round(8 * Config.appearance.padding.scale)))
    readonly property real textScale: Math.max(0.8, Math.min(1.25, Config.appearance.font.size.scale))
    readonly property int regularWeight: Appearance.font.weight.regular
    readonly property int mediumWeight: Appearance.font.weight.medium
    readonly property int strongWeight: Appearance.font.weight.strong

    readonly property string personalityLabel: {
        switch (VisualTokens.personalityId) {
        case "signal":
            return qsTr("Signal");
        case "kawaii":
            return qsTr("Kawaii");
        case "quiet":
            return qsTr("Quiet");
        case "neo":
            return qsTr("Neo");
        case "arcade":
            return qsTr("Arcade");
        default:
            return qsTr("Cozy");
        }
    }

    readonly property string densityLabel: {
        const s = Config.appearance.spacing.scale;
        const p = Config.appearance.padding.scale;
        const eq = (a, b) => Math.abs(a - b) < 0.02;
        if (eq(s, 0.75) && eq(p, 0.75))
            return qsTr("Compact");
        if (eq(s, 1.0) && eq(p, 1.0))
            return qsTr("Cosy");
        if (eq(s, 1.25) && eq(p, 1.25))
            return qsTr("Airy");
        return `${s.toFixed(1)}×/${p.toFixed(1)}×`;
    }

    readonly property string transparencyLabel: Config.appearance.transparency.enabled
        ? qsTr("%1% glass").arg(Math.round(Config.appearance.transparency.base * 100))
        : qsTr("Opaque")

    ColumnLayout {
        anchors.fill: parent
        spacing: Appearance.spacing.small

        // Outer frame represents the screen bezel (border.frameEnabled + thickness + rounding).
        Rectangle {
            id: bezel

            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Config.border.frameEnabled ? root.c("base") : root.c("ground")
            border.width: root.borderStroke
            border.color: root.c("rule")
            radius: root.surfaceRadius
            clip: true

            Rectangle {
                id: desk

                anchors.fill: parent
                anchors.margins: root.bezelInset
                color: root.c("ground")
                border.width: root.frameStrokeWidth
                border.color: root.c("ruleStrong")
                radius: root.bezelRadius
                clip: true

                Image {
                    anchors.fill: parent
                    source: root.wallpaper ? ("file://" + root.wallpaper) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 640
                    visible: status === Image.Ready
                }

                // Subtle wallpaper texture pattern when no wallpaper image is loaded so
                // transparency changes remain immediately visible.
                Row {
                    anchors.fill: parent
                    opacity: Config.appearance.transparency.enabled && !root.wallpaper ? 0.16 : 0
                    spacing: 24

                    Repeater {
                        model: 12

                        Rectangle {
                            required property int index
                            width: 14
                            height: parent.height
                            color: index % 2 === 0 ? root.c("signal") : root.c("cue")
                        }
                    }
                }

                // Bar
                Rectangle {
                    id: bar

                    x: root.pad
                    y: root.pad
                    width: parent.width - root.pad * 2
                    height: Math.max(24, Math.min(32, Math.round(26 * root.textScale)))
                    color: root.surface("base")
                    border.width: root.borderStroke
                    border.color: root.c("rule")
                    radius: root.surfaceRadius

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Math.max(4, Math.round(root.pad * 0.75))
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Math.max(2, Math.round(root.gap * 0.4))

                        Repeater {
                            model: 5

                            Rectangle {
                                required property int index

                                width: index === 1 ? 22 : 14
                                height: 14
                                radius: root.chipRadius
                                color: index === 1 ? root.c("signalWell") : "transparent"
                                border.width: root.borderStroke
                                border.color: index === 1 ? root.c("signal") : root.c("rule")

                                Text {
                                    anchors.centerIn: parent
                                    text: parent.index + 1
                                    font.family: root.monoFamily
                                    font.pixelSize: Math.round(9 * root.textScale)
                                    font.weight: root.mediumWeight
                                    color: parent.index === 1 ? root.c("onSignalWell") : root.c("inkMuted")
                                }
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "14:32"
                        font.family: root.monoFamily
                        font.pixelSize: Math.round(12 * root.textScale)
                        font.weight: root.mediumWeight
                        color: root.c("ink")
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: root.pad
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Math.max(4, Math.round(root.gap * 0.75))

                        Repeater {
                            model: [{"r": "phosphor", "t": "NET"}, {"r": "cue", "t": "CPU 23"}, {"r": "alert", "t": "BAT 9%"}]

                            Text {
                                required property var modelData

                                text: modelData.t
                                font.family: root.monoFamily
                                font.pixelSize: Math.round(9 * root.textScale)
                                font.weight: root.regularWeight
                                color: root.c(modelData.r)
                            }
                        }
                    }
                }

                // Popout with a card
                Rectangle {
                    id: popout

                    x: parent.width - width - root.pad - 4
                    y: bar.y + bar.height + root.gap
                    width: Math.min(214, Math.max(180, Math.round(parent.width * 0.42)))
                    height: 148
                    color: root.surface("panel")
                    border.width: root.borderStroke
                    border.color: root.c("ruleStrong")
                    radius: root.surfaceRadius

                    Column {
                        anchors.fill: parent
                        anchors.margins: root.pad
                        spacing: Math.max(4, Math.round(root.gap * 0.75))

                        Text {
                            text: "AUDIO OUTPUT"
                            font.family: root.monoFamily
                            font.pixelSize: Math.round(9 * root.textScale)
                            font.weight: root.mediumWeight
                            font.letterSpacing: 1
                            color: root.c("inkMuted")
                        }

                        Rectangle {
                            width: parent.width
                            height: 54
                            color: root.layerSurface("raised")
                            border.width: root.borderStroke
                            border.color: root.c("rule")
                            radius: root.cardRadius

                            Text {
                                x: root.pad
                                y: 5
                                text: qsTr("Studio speakers")
                                font.family: root.sansFamily
                                font.pixelSize: Math.round(12 * root.textScale)
                                font.weight: root.mediumWeight
                                color: root.c("ink")
                            }

                            Text {
                                x: root.pad
                                y: 22
                                text: qsTr("Connected · 48 kHz")
                                font.family: root.sansFamily
                                font.pixelSize: Math.round(10 * root.textScale)
                                font.weight: root.regularWeight
                                color: root.c("inkMuted")
                            }

                            Rectangle {
                                x: root.pad
                                y: 40
                                width: parent.width - root.pad * 2
                                height: 5
                                radius: root.chipRadius
                                color: root.c("sunken")
                                border.width: 1
                                border.color: root.c("rule")

                                Rectangle {
                                    width: parent.width * 0.62
                                    height: parent.height
                                    radius: root.chipRadius
                                    color: root.c("signal")
                                }
                            }
                        }

                        Row {
                            spacing: Math.max(4, Math.round(root.gap * 0.75))

                            Rectangle {
                                width: 68
                                height: 24
                                radius: root.chipRadius
                                color: root.c("signal")

                                Text {
                                    anchors.centerIn: parent
                                    text: qsTr("Play")
                                    font.family: root.sansFamily
                                    font.pixelSize: Math.round(11 * root.textScale)
                                    font.weight: root.mediumWeight
                                    color: root.c("onSignal")
                                }
                            }

                            Rectangle {
                                width: 60
                                height: 24
                                radius: root.chipRadius
                                color: root.c("cueWell")

                                Text {
                                    anchors.centerIn: parent
                                    text: qsTr("Mixer")
                                    font.family: root.sansFamily
                                    font.pixelSize: Math.round(11 * root.textScale)
                                    font.weight: root.regularWeight
                                    color: root.c("onCueWell")
                                }
                            }

                            Rectangle {
                                width: 34
                                height: 24
                                radius: root.chipRadius
                                color: "transparent"
                                border.width: root.borderStroke
                                border.color: root.c("focus")

                                Text {
                                    anchors.centerIn: parent
                                    text: "⌘"
                                    font.pixelSize: Math.round(11 * root.textScale)
                                    color: root.c("focus")
                                }
                            }
                        }

                        Row {
                            spacing: Math.max(4, Math.round(root.gap * 0.75))

                            Repeater {
                                model: [{"w": "phosphorWell", "o": "onPhosphorWell", "t": "OK"}, {"w": "signalWell", "o": "onSignalWell", "t": "BUSY"}, {"w": "alertWell", "o": "onAlertWell", "t": "FAIL"}]

                                Rectangle {
                                    required property var modelData

                                    width: 44
                                    height: 16
                                    radius: root.chipRadius
                                    color: root.c(modelData.w)

                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.modelData.t
                                        font.family: root.monoFamily
                                        font.pixelSize: Math.round(9 * root.textScale)
                                        font.weight: root.mediumWeight
                                        color: root.c(parent.modelData.o)
                                    }
                                }
                            }
                        }
                    }
                }

                // Launcher
                Rectangle {
                    id: launcher

                    x: root.pad + 4
                    y: bar.y + bar.height + root.gap
                    width: Math.min(230, Math.max(170, popout.x - x - root.gap))
                    height: 108
                    color: root.surface("panel")
                    border.width: root.borderStroke
                    border.color: root.c("ruleStrong")
                    radius: root.surfaceRadius

                    Rectangle {
                        x: root.pad
                        y: root.pad
                        width: parent.width - root.pad * 2
                        height: 22
                        radius: root.chipRadius
                        color: root.c("sunken")
                        border.width: root.borderStroke
                        border.color: root.c("focus")

                        Text {
                            x: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: "fire|"
                            font.family: root.monoFamily
                            font.pixelSize: Math.round(11 * root.textScale)
                            font.weight: root.regularWeight
                            color: root.c("ink")
                        }
                    }

                    Column {
                        x: root.pad
                        y: root.pad + 28
                        width: parent.width - root.pad * 2
                        spacing: 2

                        Repeater {
                            model: [{"t": "Firefox", "s": "Web browser", "sel": true}, {"t": "Files", "s": "File manager", "sel": false}, {"t": "Fish shell", "s": "Terminal", "sel": false}]

                            Rectangle {
                                required property var modelData

                                width: parent.width
                                height: 20
                                color: modelData.sel ? root.c("signalWell") : "transparent"
                                radius: root.chipRadius

                                Text {
                                    x: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: parent.modelData.t
                                    font.family: root.sansFamily
                                    font.pixelSize: Math.round(11 * root.textScale)
                                    font.weight: parent.modelData.sel ? root.mediumWeight : root.regularWeight
                                    color: parent.modelData.sel ? root.c("onSignalWell") : root.c("ink")
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: parent.modelData.s
                                    font.family: root.sansFamily
                                    font.pixelSize: Math.round(9 * root.textScale)
                                    font.weight: root.regularWeight
                                    color: parent.modelData.sel ? root.c("onSignalWell") : root.c("inkMuted")
                                }
                            }
                        }
                    }
                }

                // Notification
                Rectangle {
                    x: launcher.x
                    y: launcher.y + launcher.height + root.gap
                    width: launcher.width
                    height: 44
                    color: root.surface("panel")
                    border.width: root.borderStroke
                    border.color: root.c("ruleStrong")
                    radius: root.surfaceRadius

                    Rectangle {
                        x: root.pad
                        y: 10
                        width: 24
                        height: 24
                        radius: root.chipRadius
                        color: root.c("alertWell")

                        Text {
                            anchors.centerIn: parent
                            text: "!"
                            font.family: root.monoFamily
                            font.pixelSize: Math.round(14 * root.textScale)
                            font.weight: root.strongWeight
                            color: root.c("onAlertWell")
                        }
                    }

                    Text {
                        x: root.pad + 32
                        y: 8
                        text: qsTr("Sign-in failed")
                        font.family: root.sansFamily
                        font.pixelSize: Math.round(11 * root.textScale)
                        font.weight: root.mediumWeight
                        color: root.c("ink")
                    }

                    Text {
                        x: root.pad + 32
                        y: 24
                        width: parent.width - (root.pad + 40)
                        text: qsTr("The server rejected the saved password.")
                        elide: Text.ElideRight
                        font.family: root.sansFamily
                        font.pixelSize: Math.round(10 * root.textScale)
                        font.weight: root.regularWeight
                        color: root.c("inkMuted")
                    }
                }

                // Terminal + telemetry
                Rectangle {
                    id: term

                    x: popout.x
                    y: popout.y + popout.height + root.gap
                    width: popout.width
                    height: Math.max(48, parent.height - y - root.pad)
                    color: root.surface("base")
                    border.width: root.borderStroke
                    border.color: root.c("rule")
                    radius: root.cardRadius

                    Text {
                        x: 6
                        y: 4
                        textFormat: Text.RichText
                        text: "<font color='" + root.c("term2") + "'>user</font><font color='" + root.c("ink") + "'>@hornero </font><font color='" + root.c("term4") + "'>~ </font><font color='" + root.c("term3") + "'>$</font><font color='" + root.c("ink") + "'> ls</font>"
                        font.family: root.monoFamily
                        font.pixelSize: Math.round(10 * root.textScale)
                        font.weight: root.regularWeight
                    }

                    Row {
                        x: 6
                        y: 20
                        spacing: 1

                        Repeater {
                            model: 16

                            Rectangle {
                                required property int index

                                width: 11
                                height: 10
                                color: root.c("term" + index)
                            }
                        }
                    }

                    // Telemetry trace in a sunken well
                    Rectangle {
                        x: 6
                        y: 36
                        width: parent.width - 12
                        height: Math.max(12, parent.height - 40)
                        radius: root.chipRadius
                        color: root.c("sunken")
                        border.width: 1
                        border.color: root.c("rule")

                        Canvas {
                            anchors.fill: parent
                            anchors.margins: 2
                            property color trace: root.c("phosphor")
                            onTraceChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.reset();
                                ctx.strokeStyle = String(trace);
                                ctx.lineWidth = 1.5;
                                ctx.beginPath();
                                for (let i = 0; i <= 40; i++) {
                                    const x = width * i / 40;
                                    const y = height * (0.5 - 0.32 * Math.sin(i / 3.1) * Math.cos(i / 7.3));
                                    if (i === 0)
                                        ctx.moveTo(x, y);
                                    else
                                        ctx.lineTo(x, y);
                                }
                                ctx.stroke();
                            }
                        }
                    }
                }
            }
        }

        // Compact live readout footer reflecting active personality, rounding,
        // density, transparency, and frame state as sliders move.
        Rectangle {
            id: liveReadoutFooter

            Layout.fillWidth: true
            implicitHeight: readoutRow.implicitHeight + Appearance.padding.small * 2
            radius: Appearance.rounding.small
            color: root.c("panel")
            border.width: 1
            border.color: root.c("rule")

            RowLayout {
                id: readoutRow

                anchors.fill: parent
                anchors.leftMargin: Appearance.padding.normal
                anchors.rightMargin: Appearance.padding.normal
                anchors.topMargin: Appearance.padding.small
                anchors.bottomMargin: Appearance.padding.small
                spacing: Appearance.spacing.small

                Text {
                    Layout.fillWidth: true
                    text: qsTr("%1 · Rounding %2× · %3 · %4").arg(root.personalityLabel).arg(Config.appearance.rounding.scale.toFixed(1)).arg(root.densityLabel).arg(root.transparencyLabel)
                    font.family: root.monoFamily
                    font.pointSize: Appearance.font.size.small
                    color: root.c("ink")
                    elide: Text.ElideRight
                }

                Text {
                    text: Config.border.frameEnabled ? qsTr("Frame %1px").arg(Math.round(Config.border.thickness)) : qsTr("Frameless")
                    font.family: root.monoFamily
                    font.pointSize: Appearance.font.size.small
                    color: root.c("inkMuted")
                }
            }
        }
    }
}
