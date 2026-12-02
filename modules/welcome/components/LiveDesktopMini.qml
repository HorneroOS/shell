pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Miniature live desktop preview canvas reflecting active Visual Personality
// (radii, border/bezel, chip style, atmosphere tint), Signal.palette.*,
// Experience Mode, Workspace Face, previewed wallpaper, and bar topology in real time.
StyledRect {
    id: root

    property string wallpaperSource: ""
    property string layoutPreset: "cockpit"
    property string themeName: ""
    property string personalityId: Appearance.personality.id
    property string experienceMode: Experience.mode
    property string workspaceFace: ""

    readonly property string effectivePersonality: ["cozy", "signal", "kawaii", "quiet", "neo", "arcade"].includes(personalityId)
        ? personalityId
        : "cozy"
    readonly property string effectiveMode: ["everyday", "focus", "signal", "studio", "gaming"].includes(experienceMode)
        ? experienceMode
        : "everyday"
    readonly property string effectiveFace: {
        if (workspaceFace !== "")
            return workspaceFace;
        switch (effectivePersonality) {
        case "signal":
            return "plate";
        case "quiet":
            return "minimal";
        case "neo":
            return "trace";
        case "arcade":
            return "cockpit";
        default:
            return "morph";
        }
    }

    readonly property real roundingBias: effectivePersonality === "signal" ? 1.0
        : effectivePersonality === "kawaii" ? 1.6
        : effectivePersonality === "quiet" ? 1.15
        : effectivePersonality === "neo" ? 0.75
        : effectivePersonality === "arcade" ? 0.5
        : 1.25
    readonly property int miniSmallRadius: Math.max(1, Math.round(4 * roundingBias))
    readonly property int miniNormalRadius: Math.max(2, Math.round(7 * roundingBias))
    readonly property int miniLargeRadius: Math.max(3, Math.round(10 * roundingBias))
    readonly property int miniBorderWidth: (effectivePersonality === "arcade" && !Config.appearance.highContrast) ? 2 : 1
    readonly property color miniBorderColor: (Config.appearance.highContrast || effectivePersonality === "neo" || effectivePersonality === "arcade")
        ? Signal.palette.ruleStrong
        : (effectivePersonality === "quiet" ? Qt.alpha(Signal.palette.rule, 0.6) : Signal.palette.rule)
    readonly property string chipStyle: effectivePersonality === Appearance.personality.id
        ? Appearance.personality.chipStyle
        : Appearance.chipStyleFor(effectivePersonality)

    readonly property bool isLeftRail: layoutPreset.indexOf("left") !== -1
    readonly property bool isRightRail: layoutPreset.indexOf("right") !== -1
    readonly property bool isBottomDock: layoutPreset.indexOf("bottom") !== -1 || layoutPreset.indexOf("dock") !== -1
    readonly property bool isIslands: layoutPreset.indexOf("island") !== -1 || layoutPreset.indexOf("floating") !== -1
    readonly property bool isClear: layoutPreset.indexOf("clear") !== -1

    readonly property bool suppressAtmosphere: Config.appearance.highContrast || effectiveMode === "focus" || effectiveMode === "gaming"
    readonly property real lampStrength: {
        if (suppressAtmosphere)
            return 0.0;
        switch (effectivePersonality) {
        case "kawaii":
            return 0.22;
        case "cozy":
            return 0.16;
        case "arcade":
            return 0.18;
        case "neo":
            return 0.14;
        case "signal":
            return 0.10;
        default: // quiet
            return 0.04;
        }
    }
    readonly property bool showScanlines: !Config.appearance.highContrast && !Signal.light && effectiveMode !== "focus" && (
        effectivePersonality === "arcade" || effectivePersonality === "neo" || effectivePersonality === "signal" || effectiveMode === "signal"
    )
    readonly property bool showInstruments: effectiveMode === "signal" || effectiveMode === "studio"

    radius: root.miniLargeRadius
    color: Signal.palette.ground
    border.width: root.miniBorderWidth
    border.color: root.miniBorderColor
    clip: true

    Behavior on radius {
        NumberAnimation { duration: Appearance.anim.durations.short }
    }

    // Wallpaper layer
    Image {
        id: bgImg

        anchors.fill: parent
        source: root.wallpaperSource !== "" ? Qt.resolvedUrl("file://" + root.wallpaperSource) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: status === Image.Ready
        Accessible.ignored: true
    }

    // Fallback subtle surface grid when wallpaper image isn't mounted
    Rectangle {
        anchors.fill: parent
        visible: bgImg.status !== Image.Ready
        gradient: Gradient {
            GradientStop { position: 0.0; color: Signal.palette.ground }
            GradientStop { position: 1.0; color: Signal.palette.base }
        }
    }

    // Personality atmosphere lamp tint
    Rectangle {
        anchors.fill: parent
        visible: root.lampStrength > 0
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop {
                position: 1.0
                color: Qt.alpha(
                    root.effectivePersonality === "kawaii" || root.effectivePersonality === "neo"
                        ? Signal.palette.cue
                        : Signal.palette.signal,
                    root.lampStrength
                )
            }
        }
    }

    // Simulated shell bar topology (attached rail / top bar / bottom dock / islands)
    StyledRect {
        id: miniBar

        readonly property int thickness: root.isBottomDock ? 20 : 18

        visible: !root.isIslands
        x: root.isRightRail ? parent.width - thickness - 6 : (root.isBottomDock ? Math.round((parent.width - width) / 2) : 6)
        y: root.isBottomDock ? parent.height - thickness - 6 : 6
        width: (root.isLeftRail || root.isRightRail) ? thickness : (root.isBottomDock ? Math.round(parent.width * 0.62) : parent.width - 12)
        height: (root.isLeftRail || root.isRightRail) ? parent.height - 12 : thickness
        radius: root.isBottomDock ? Math.round(thickness / 2) : root.miniSmallRadius
        color: root.isClear ? Qt.alpha(Signal.palette.panel, 0.52) : Signal.palette.panel
        border.width: root.isClear ? 0 : root.miniBorderWidth
        border.color: root.miniBorderColor

        Row {
            visible: !root.isLeftRail && !root.isRightRail
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 8
            spacing: 5

            // Workspace face miniature indicators
            Repeater {
                model: 3

                delegate: Item {
                    required property int index
                    readonly property bool activeWs: index === 0

                    width: root.effectiveFace === "morph" && activeWs ? 16 : (root.effectiveFace === "minimal" ? 6 : 10)
                    height: 8

                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width
                        height: root.effectiveFace === "trace" ? 2 : (root.effectiveFace === "minimal" ? 6 : 7)
                        anchors.verticalCenter: root.effectiveFace === "trace" ? undefined : parent.verticalCenter
                        anchors.bottom: root.effectiveFace === "trace" ? parent.bottom : undefined
                        radius: root.effectiveFace === "minimal" ? 3 : (root.effectiveFace === "morph" ? 4 : Math.min(3, root.miniSmallRadius))
                        color: activeWs ? Signal.palette.signal : (index === 1 ? Signal.palette.inkMuted : Signal.palette.ruleStrong)
                        border.width: root.effectiveFace === "cockpit" && activeWs ? 1 : 0
                        border.color: Signal.palette.ink
                    }
                }
            }

            Rectangle { width: 22; height: 5; radius: 2; anchors.verticalCenter: parent.verticalCenter; color: Signal.palette.inkMuted; opacity: 0.7 }
        }

        Column {
            visible: root.isLeftRail || root.isRightRail
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 8
            spacing: 5

            Repeater {
                model: 3

                delegate: Rectangle {
                    required property int index
                    readonly property bool activeWs: index === 0

                    width: root.effectiveFace === "minimal" ? 6 : 9
                    height: root.effectiveFace === "morph" && activeWs ? 14 : (root.effectiveFace === "minimal" ? 6 : 8)
                    radius: root.effectiveFace === "minimal" ? 3 : (root.effectiveFace === "morph" ? 4 : Math.min(3, root.miniSmallRadius))
                    color: activeWs ? Signal.palette.signal : (index === 1 ? Signal.palette.inkMuted : Signal.palette.ruleStrong)
                }
            }
        }
    }

    // Islands bar variant (detached floating pills)
    RowLayout {
        visible: root.isIslands
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 6
        spacing: 6

        StyledRect {
            implicitWidth: 52
            implicitHeight: 18
            radius: Math.max(root.miniSmallRadius, 9)
            color: Signal.palette.panel
            border.width: root.miniBorderWidth
            border.color: root.miniBorderColor

            Row {
                anchors.centerIn: parent
                spacing: 4
                Rectangle { width: 12; height: 6; radius: 3; color: Signal.palette.signal }
                Rectangle { width: 6; height: 6; radius: 3; color: Signal.palette.inkMuted }
                Rectangle { width: 6; height: 6; radius: 3; color: Signal.palette.ruleStrong }
            }
        }

        Item { Layout.fillWidth: true }

        StyledRect {
            implicitWidth: 68
            implicitHeight: 18
            radius: Math.max(root.miniSmallRadius, 9)
            color: Signal.palette.panel
            border.width: root.miniBorderWidth
            border.color: root.miniBorderColor

            Rectangle {
                anchors.centerIn: parent
                width: 44
                height: 5
                radius: Math.max(1, Math.round(root.miniSmallRadius * 0.5))
                color: Signal.palette.inkMuted
            }
        }

        Item { Layout.fillWidth: true }

        StyledRect {
            implicitWidth: 44
            implicitHeight: 18
            radius: Math.max(root.miniSmallRadius, 9)
            color: Signal.palette.panel
            border.width: root.miniBorderWidth
            border.color: root.miniBorderColor

            Row {
                anchors.centerIn: parent
                spacing: 4
                Rectangle { width: 14; height: 5; radius: 2; color: Signal.palette.ink }
                Rectangle { width: 6; height: 6; radius: 3; color: Signal.palette.phosphor }
            }
        }
    }

    // Simulated foreground editorial window using live Signal + Personality tokens
    StyledRect {
        id: miniWindow

        readonly property int insetLeft: root.isLeftRail ? 32 : 18
        readonly property int insetRight: root.isRightRail ? 32 : 18
        readonly property int insetTop: (!root.isLeftRail && !root.isRightRail && !root.isBottomDock) ? 32 : 18
        readonly property int insetBottom: root.isBottomDock ? 32 : 18

        anchors.fill: parent
        anchors.leftMargin: insetLeft
        anchors.rightMargin: insetRight
        anchors.topMargin: insetTop
        anchors.bottomMargin: insetBottom
        radius: root.miniNormalRadius
        color: root.effectiveMode === "gaming" ? Qt.alpha(Signal.palette.base, 0.92) : Signal.palette.base
        border.width: root.miniBorderWidth
        border.color: root.effectivePersonality === "neo" || root.effectivePersonality === "arcade"
            ? Signal.palette.ruleStrong
            : root.miniBorderColor
        clip: true

        // Subtle scanline texture for arcade / neo / signal personalities
        Column {
            anchors.fill: parent
            visible: root.showScanlines
            opacity: root.effectivePersonality === "arcade" ? 0.08 : 0.04
            spacing: 3

            Repeater {
                model: 48

                delegate: Rectangle {
                    width: miniWindow.width
                    height: 1
                    color: Signal.palette.ink
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    width: 8
                    height: 8
                    radius: root.effectivePersonality === "arcade" ? 1 : 4
                    color: Signal.palette.signal
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.themeName !== "" ? root.themeName : qsTr("Signal Canvas")
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    elide: Text.ElideRight
                }

                StyledText {
                    text: qsTr("%1 · %2 · %3")
                        .arg(root.effectivePersonality)
                        .arg(root.effectiveFace)
                        .arg(root.effectiveMode)
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                }
            }

            Hairline {
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Appearance.spacing.small

                StyledRect {
                    visible: root.effectiveMode !== "focus"
                    Layout.preferredWidth: 124
                    Layout.fillHeight: true
                    radius: root.miniSmallRadius
                    color: Signal.palette.panel
                    border.width: root.miniBorderWidth
                    border.color: root.miniBorderColor

                    Column {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        Rectangle { width: parent.width * 0.8; height: 6; radius: root.miniSmallRadius / 2; color: Signal.palette.signal }
                        Rectangle { width: parent.width * 0.65; height: 5; radius: root.miniSmallRadius / 2; color: Signal.palette.inkMuted }
                        Rectangle { width: parent.width * 0.72; height: 5; radius: root.miniSmallRadius / 2; color: Signal.palette.ruleStrong }
                    }
                }

                StyledRect {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: root.miniSmallRadius
                    color: Signal.palette.raised
                    border.width: root.miniBorderWidth
                    border.color: root.miniBorderColor

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        Rectangle { Layout.preferredWidth: 72; Layout.preferredHeight: 8; radius: 2; color: Signal.palette.ink }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 5; radius: 2; color: Signal.palette.inkMuted }
                        Rectangle { Layout.preferredWidth: 96; Layout.preferredHeight: 5; radius: 2; color: Signal.palette.cue }

                        // Mini telemetry scope bars shown in Signal / Studio experience modes
                        Row {
                            visible: root.showInstruments
                            spacing: 3
                            Layout.topMargin: 2

                            Repeater {
                                model: [10, 16, 12, 20, 14, 18, 9, 15]

                                delegate: Rectangle {
                                    required property int modelData
                                    width: 4
                                    height: modelData
                                    anchors.bottom: parent.bottom
                                    radius: root.effectivePersonality === "arcade" ? 0 : 1
                                    color: Signal.palette.phosphor
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        RowLayout {
                            spacing: 6

                            Rectangle {
                                width: root.chipStyle === "kawaii" ? 48 : 42
                                height: 16
                                radius: root.chipStyle === "kawaii" ? 8 : (root.chipStyle === "stepped" ? 1 : root.miniSmallRadius)
                                color: Signal.palette.signal
                                border.width: root.chipStyle === "bezel" || root.chipStyle === "stepped" ? root.miniBorderWidth : 0
                                border.color: Signal.palette.ink

                                Glyph {
                                    visible: root.chipStyle === "kawaii"
                                    anchors.centerIn: parent
                                    name: "heart"
                                    font.pointSize: Appearance.font.size.small * 0.85
                                    color: Signal.palette.onSignal
                                }
                            }

                            Rectangle {
                                width: 34
                                height: 16
                                radius: root.chipStyle === "kawaii" ? 8 : (root.chipStyle === "stepped" ? 1 : root.miniSmallRadius)
                                color: Signal.palette.phosphorWell
                                border.width: root.miniBorderWidth
                                border.color: Signal.palette.phosphor
                            }
                        }
                    }
                }
            }
        }
    }
}
