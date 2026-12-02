pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.config
import qs.services
import Quickshell
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// Unified Temporal Clock + Orbital Hourly Weather (Living Desktop):
// Crisp central IBM Plex Mono clock surrounded by interactive orbital hourly
// forecast nodes from Weather.hourlyForecast. Respects Config.dashboard.orbitalWeather
// and Choreography.reducedMotion (Appearance.anim.reduced), falling back to an
// accessible linear strip with an explicit toggle. Zero idle timers or infinite
// animations when closed or idle.
Item {
    id: root

    property bool compact: false
    property bool showClock: true
    property bool showSecondsArc: true
    property bool showMetrics: true
    property bool showCityHeader: true
    property bool userLinearOverride: false
    property int selectedIndex: -1
    property int hoveredIndex: -1

    property real _sweepAngle: (Time.seconds / 60.0) * Math.PI * 2
    readonly property bool live: Weather.ready
    readonly property var hours: (root.live && Weather.hourlyForecast) ? Weather.hourlyForecast.slice(0, 12) : []
    readonly property int activeIndex: root.hoveredIndex >= 0 ? root.hoveredIndex : root.selectedIndex
    readonly property var activeEntry: (root.activeIndex >= 0 && root.activeIndex < root.hours.length) ? root.hours[root.activeIndex] : null
    readonly property bool inspectingHour: root.activeEntry !== null
    readonly property bool canOrbit: Config.dashboard.orbitalWeather && !Choreography.reducedMotion
    readonly property bool orbitalActive: root.canOrbit && !root.userLinearOverride && root.hours.length > 0
    readonly property bool secondsArcShaderActive: root.visible && root.showSecondsArc && root.orbitalActive && !Appearance.anim.reduced && GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null && secondsArcShader.status !== ShaderEffect.Error

    readonly property real ringDiameter: root.compact ? 228 : 268
    readonly property real orbitRadius: root.compact ? 96 : 102
    readonly property real secondsArcRadius: root.orbitRadius * 0.73

    readonly property string activeTempText: {
        if (root.activeEntry) {
            const t = Config.services.useFahrenheit ? root.activeEntry.tempF : root.activeEntry.tempC;
            return t !== undefined ? `${Math.round(t)}°` : "--";
        }
        return root.live ? Weather.temp : "\u2014";
    }

    readonly property real activeTempNum: {
        if (root.activeEntry) {
            const t = Config.services.useFahrenheit ? root.activeEntry.tempF : root.activeEntry.tempC;
            return t !== undefined ? Number(t) : 0;
        }
        if (root.live && Weather.cc)
            return Config.services.useFahrenheit ? Number(Weather.cc.tempF) : Number(Weather.cc.tempC);
        return 0;
    }

    readonly property string activeIcon: root.activeEntry ? (root.activeEntry.icon ?? "cloud") : Weather.icon

    readonly property string activeCondition: {
        if (root.activeEntry)
            return Weather.getWeatherCondition(root.activeEntry.weatherCode);
        if (root.live)
            return Weather.description;
        return Weather.lastError ? qsTr("Weather unavailable") : qsTr("Set a location in Settings");
    }

    readonly property string activeWindText: {
        if (root.activeEntry && root.activeEntry.windSpeed !== undefined && root.activeEntry.windSpeed !== null)
            return Weather.formatWind(Number(root.activeEntry.windSpeed));
        if (!root.activeEntry && root.live && Weather.windSpeed > 0)
            return Weather.formatWind(Weather.windSpeed);
        return "";
    }

    readonly property string activePrecipText: {
        if (root.activeEntry && root.activeEntry.precipProb !== undefined && root.activeEntry.precipProb !== null)
            return `${Math.round(Number(root.activeEntry.precipProb))}%`;
        return "";
    }

    function formatHour(entry: var, index: int): string {
        if (!entry)
            return "";
        if (index === 0 && !root.inspectingHour)
            return qsTr("Now");
        const h = Number(entry.hour ?? 0);
        if (Config.services.useTwelveHourClock)
            return h === 0 ? "12a" : h < 12 ? `${h}a` : h === 12 ? "12p" : `${h - 12}p`;
        return String(h).padStart(2, "0") + ":00";
    }

    function resetSelection(): void {
        root.selectedIndex = -1;
        root.hoveredIndex = -1;
    }

    function stepSelection(delta: int): void {
        const len = root.hours.length;
        if (len <= 0)
            return;
        const base = root.selectedIndex >= 0 ? root.selectedIndex : 0;
        const next = (base + delta + len) % len;
        root.selectedIndex = next;
        const rep = root.orbitalActive ? orbitRepeater : stripRepeater;
        const item = rep.itemAt(next);
        if (item && item.interactiveItem)
            item.interactiveItem.forceActiveFocus(Qt.TabFocusReason);
    }

    implicitWidth: root.orbitalActive ? Math.max(root.ringDiameter + 36, bodyCol.implicitWidth) : bodyCol.implicitWidth
    implicitHeight: bodyCol.implicitHeight

    Accessible.role: Accessible.Grouping
    Accessible.name: qsTr("Temporal clock and hourly weather")

    function _syncSecondsSweep(): void {
        const targetMod = (Time.seconds / 60.0) * Math.PI * 2;
        if (!root.secondsArcShaderActive || !Choreography.animated) {
            secondSweepAnim.stop();
            root._sweepAngle = targetMod;
            return;
        }
        let delta = targetMod - (root._sweepAngle % (Math.PI * 2));
        if (delta < 0)
            delta += Math.PI * 2;
        if (delta > Math.PI * 1.5 || delta < 0.001) {
            secondSweepAnim.stop();
            root._sweepAngle = targetMod;
            return;
        }
        secondSweepAnim.stop();
        secondSweepAnim.from = root._sweepAngle;
        secondSweepAnim.to = root._sweepAngle + delta;
        secondSweepAnim.start();
    }

    // Resync whenever any gate enabling the seconds arc shader changes.
    onSecondsArcShaderActiveChanged: {
        secondSweepAnim.stop();
        root._sweepAngle = (Time.seconds / 60.0) * Math.PI * 2;
    }

    Connections {
        target: Time
        enabled: root.visible && root.showSecondsArc && root.orbitalActive && !Appearance.anim.reduced

        function onSecondsChanged(): void {
            root._syncSecondsSweep();
        }
    }

    NumberAnimation {
        id: secondSweepAnim

        target: root
        property: "_sweepAngle"
        duration: Choreography.effectiveDuration(220)
        easing.type: Easing.OutCubic
    }

    ColumnLayout {
        id: bodyCol

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Appearance.spacing.small

        // Header bar: mode badge + offline badge + Orbital/Strip toggle + Reset when inspecting
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            StyledText {
                visible: root.showCityHeader
                mono: true
                text: root.live ? (Weather.city || qsTr("Forecast")) : qsTr("Local Time")
                font.pointSize: Appearance.font.size.small
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.inkMuted
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Item {
                visible: !root.showCityHeader
                Layout.fillWidth: true
            }

            StyledRect {
                visible: Weather.cachedOffline && root.live
                implicitWidth: offlineBadgeRow.implicitWidth + Appearance.padding.small * 2
                implicitHeight: offlineBadgeRow.implicitHeight + 4
                radius: VisualTokens.cornerRadius
                color: Signal.palette.alertWell
                border.width: VisualTokens.borderWidth
                border.color: Signal.palette.alert

                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Cached · offline")

                Row {
                    id: offlineBadgeRow

                    anchors.centerIn: parent
                    spacing: 4

                    Glyph {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "cloud-off"
                        font.pointSize: Math.max(8, Appearance.font.size.small - 1)
                        color: Signal.palette.onAlertWell
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        mono: true
                        text: qsTr("Cached · offline")
                        font.pointSize: Math.max(8, Appearance.font.size.small - 1)
                        color: Signal.palette.onAlertWell
                    }
                }
            }

            TextButton {
                visible: root.selectedIndex >= 0
                type: TextButton.Text
                text: qsTr("Now")
                horizontalPadding: Appearance.padding.small
                verticalPadding: 2
                Accessible.name: qsTr("Reset to current weather")
                onClicked: root.resetSelection()
            }

            TextButton {
                visible: root.canOrbit && root.hours.length > 0
                type: TextButton.Tonal
                text: root.orbitalActive ? qsTr("List") : qsTr("Orbit")
                horizontalPadding: Appearance.padding.small
                verticalPadding: 2
                Accessible.name: root.orbitalActive ? qsTr("Switch to linear hourly list") : qsTr("Switch to orbital weather clock")
                onClicked: {
                    root.resetSelection();
                    root.userLinearOverride = !root.userLinearOverride;
                }
            }
        }

        // ── Orbital View (when enabled & reducedMotion off) ───────────────
        Item {
            id: orbitHost

            visible: root.orbitalActive
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: root.ringDiameter + 28
            Layout.preferredHeight: root.ringDiameter + 28

            readonly property real cx: width / 2
            readonly property real cy: height / 2

            // Concentric Signal orbital ring & active-hour arc indicator
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                asynchronous: true

                ShapePath {
                    strokeWidth: 1
                    strokeColor: Signal.palette.rule
                    fillColor: "transparent"

                    PathAngleArc {
                        centerX: orbitHost.cx
                        centerY: orbitHost.cy
                        radiusX: root.orbitRadius
                        radiusY: root.orbitRadius
                        startAngle: 0
                        sweepAngle: 360
                    }
                }

                ShapePath {
                    strokeWidth: 1
                    strokeColor: Qt.alpha(Signal.palette.rule, 0.55)
                    fillColor: "transparent"

                    PathAngleArc {
                        centerX: orbitHost.cx
                        centerY: orbitHost.cy
                        radiusX: root.orbitRadius * 0.58
                        radiusY: root.orbitRadius * 0.58
                        startAngle: 0
                        sweepAngle: 360
                    }
                }

                ShapePath {
                    strokeWidth: VisualTokens.strokeWidth
                    strokeColor: root.activeIndex >= 0 ? Signal.palette.signal : "transparent"
                    fillColor: "transparent"
                    capStyle: VisualTokens.trackStyle === "stepped" ? ShapePath.SquareCap : ShapePath.RoundCap

                    PathAngleArc {
                        centerX: orbitHost.cx
                        centerY: orbitHost.cy
                        radiusX: root.orbitRadius
                        radiusY: root.orbitRadius
                        startAngle: -90
                        sweepAngle: root.activeIndex >= 0 && root.hours.length > 0 ? ((root.activeIndex / root.hours.length) * 360) : 0
                    }
                }
            }

            // Software / reduced-motion fallback seconds arc, isolated in its own
            // visibility-gated Shape so Time.seconds never evaluates while the shader is active.
            Shape {
                id: secondsArcFallbackShape

                anchors.fill: parent
                visible: root.visible && root.showSecondsArc && root.orbitalActive && !root.secondsArcShaderActive
                preferredRendererType: Shape.CurveRenderer
                asynchronous: true

                ShapePath {
                    strokeWidth: Math.max(1.2, VisualTokens.strokeWidth * 0.75)
                    strokeColor: Qt.alpha(Signal.palette.signal, Math.max(0.55, 0.72 * VisualTokens.crestContrast))
                    fillColor: "transparent"
                    capStyle: VisualTokens.trackStyle === "stepped" ? ShapePath.SquareCap : ShapePath.RoundCap

                    PathAngleArc {
                        centerX: orbitHost.cx
                        centerY: orbitHost.cy
                        radiusX: root.secondsArcRadius
                        radiusY: root.secondsArcRadius
                        startAngle: secondsArcFallbackShape.visible ? ((Time.seconds * 6) - 90 - 30) : -90
                        sweepAngle: 30
                    }
                }
            }

            // Signal radial seconds sweep arc with trailing phosphor glow.
            ShaderEffect {
                id: secondsArcShader

                anchors.fill: parent
                visible: root.secondsArcShaderActive
                fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/clocksecondarc.frag.qsb`)

                property color arcColor: Signal.palette.signal
                property color glowColor: Qt.alpha(Signal.palette.glow, VisualTokens.glowWeight)
                property size size: Qt.size(width, height)
                property real radius: root.secondsArcRadius
                property real strokeWidth: VisualTokens.strokeWidth
                property real headAngle: root._sweepAngle
                property real trailSpan: Math.PI * 0.25
            }

            // Central IBM Plex Mono clock + smoothly transitioning readout
            Column {
                id: centerReadout

                anchors.centerIn: parent
                width: root.compact ? root.orbitRadius * 1.16 : root.orbitRadius * 1.12
                spacing: 2

                Row {
                    visible: root.showClock
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 1

                    StyledText {
                        mono: true
                        text: `${Time.hourStr}:${Time.minuteStr}`
                        font.pointSize: root.compact ? Appearance.font.size.larger : Appearance.font.size.extraLarge
                        font.weight: Appearance.font.weight.strong
                        tabular: true
                        color: Signal.palette.ink
                    }

                    StyledText {
                        visible: Config.services.useTwelveHourClock && Time.amPmStr !== ""
                        anchors.baseline: parent.children[0].baseline
                        mono: true
                        text: Time.amPmStr
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                    }
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    mono: true
                    text: root.inspectingHour
                        ? root.formatHour(root.activeEntry, root.activeIndex)
                        : Time.format("ddd d MMM").toUpperCase()
                    font.pointSize: Appearance.font.size.small
                    color: root.inspectingHour ? Signal.palette.signal : Signal.palette.inkMuted
                    elide: Text.ElideRight

                    Behavior on opacity {
                        MotionAnim {
                            kind: "enter"
                            speed: "quick"
                        }
                    }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Appearance.spacing.small

                    Glyph {
                        anchors.verticalCenter: parent.verticalCenter
                        name: root.activeIcon
                        color: root.live ? Signal.palette.cue : Signal.palette.inkMuted
                        font.pointSize: root.compact ? Appearance.font.size.normal : Appearance.font.size.large
                    }

                    AnimatedNumber {
                        visible: root.live
                        anchors.verticalCenter: parent.verticalCenter
                        value: root.activeTempNum
                        suffix: Config.services.useFahrenheit ? "°F" : "°C"
                        mono: true
                        tabular: true
                        pointSize: root.compact ? Appearance.font.size.normal : Appearance.font.size.larger
                        fontWeight: Appearance.font.weight.strong
                        color: Signal.palette.ink
                    }

                    StyledText {
                        visible: !root.live
                        anchors.verticalCenter: parent.verticalCenter
                        mono: true
                        text: "\u2014"
                        color: Signal.palette.inkMuted
                    }
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.activeCondition
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    elide: Text.ElideRight

                    Behavior on opacity {
                        MotionAnim {
                            kind: "enter"
                            speed: "quick"
                        }
                    }
                }

                Row {
                    visible: (root.showMetrics || root.inspectingHour) && (root.activeWindText !== "" || root.activePrecipText !== "")
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Appearance.spacing.small

                    StyledText {
                        visible: root.activeWindText !== ""
                        mono: true
                        text: root.activeWindText
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                    }

                    StyledText {
                        visible: root.activePrecipText !== ""
                        mono: true
                        text: root.activePrecipText
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.cue
                    }
                }
            }

            // Orbital hourly weather nodes positioned radially
            Repeater {
                id: orbitRepeater

                model: root.hours

                Item {
                    id: orbNode

                    required property int index
                    required property var modelData

                    readonly property real angleRad: ((index / Math.max(1, root.hours.length)) * 360 - 90) * Math.PI / 180
                    readonly property bool selected: root.activeIndex === index
                    readonly property real nodeTemp: Config.services.useFahrenheit ? (modelData.tempF ?? 0) : (modelData.tempC ?? 0)
                    property alias interactiveItem: orbInteractive

                    width: root.compact ? 34 : 42
                    height: root.compact ? 34 : 42
                    x: orbitHost.cx + Math.cos(angleRad) * root.orbitRadius - width / 2
                    y: orbitHost.cy + Math.sin(angleRad) * root.orbitRadius - height / 2
                    z: selected || orbInteractive.activeFocus ? 2 : 1

                    StyledRect {
                        anchors.fill: parent
                        radius: VisualTokens.cornerRadius
                        color: orbNode.selected ? Signal.palette.signalWell : Signal.palette.sunken
                        border.width: VisualTokens.borderWidth
                        border.color: orbNode.selected ? Signal.palette.signal : VisualTokens.borderColor

                        Interactive {
                            id: orbInteractive

                            radius: VisualTokens.cornerRadius
                            color: orbNode.selected ? Signal.palette.onSignalWell : Signal.palette.ink

                            Accessible.role: Accessible.Button
                            Accessible.name: `${root.formatHour(orbNode.modelData, orbNode.index)} ${Math.round(orbNode.nodeTemp)}° ${Weather.getWeatherCondition(orbNode.modelData.weatherCode)}`
                            Accessible.checkable: true
                            Accessible.checked: root.selectedIndex === orbNode.index

                            onContainsMouseChanged: {
                                if (containsMouse)
                                    root.hoveredIndex = orbNode.index;
                                else if (root.hoveredIndex === orbNode.index)
                                    root.hoveredIndex = -1;
                            }

                            function onClicked(): void {
                                root.selectedIndex = (root.selectedIndex === orbNode.index) ? -1 : orbNode.index;
                            }

                            Keys.onLeftPressed: event => {
                                root.stepSelection(-1);
                                event.accepted = true;
                            }
                            Keys.onRightPressed: event => {
                                root.stepSelection(1);
                                event.accepted = true;
                            }
                            Keys.onUpPressed: event => {
                                root.stepSelection(-1);
                                event.accepted = true;
                            }
                            Keys.onDownPressed: event => {
                                root.stepSelection(1);
                                event.accepted = true;
                            }
                            Keys.onEscapePressed: event => {
                                if (root.selectedIndex >= 0 || root.hoveredIndex >= 0) {
                                    root.resetSelection();
                                    event.accepted = true;
                                } else {
                                    event.accepted = false;
                                }
                            }
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 0

                            Glyph {
                                anchors.horizontalCenter: parent.horizontalCenter
                                name: orbNode.modelData.icon ?? "cloud"
                                font.pointSize: root.compact ? Appearance.font.size.small : Appearance.font.size.normal
                                color: orbNode.selected ? Signal.palette.onSignalWell : Signal.palette.cue
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                mono: true
                                tabular: true
                                text: `${Math.round(orbNode.nodeTemp)}°`
                                font.pointSize: Math.max(8, Appearance.font.size.small - 1)
                                font.weight: orbNode.selected ? Appearance.font.weight.strong : Appearance.font.weight.regular
                                color: orbNode.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                            }
                        }
                    }
                }
            }
        }

        // ── Accessible Linear Strip Fallback (Reduced Motion / Orbital Off / Toggled) ──
        ColumnLayout {
            visible: !root.orbitalActive
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.normal

                ColumnLayout {
                    visible: root.showClock
                    spacing: 2

                    Row {
                        spacing: 2

                        StyledText {
                            mono: true
                            tabular: true
                            text: `${Time.hourStr}:${Time.minuteStr}`
                            font.pointSize: root.compact ? Appearance.font.size.larger : Appearance.font.size.extraLarge
                            font.weight: Appearance.font.weight.strong
                            color: Signal.palette.ink
                        }

                        StyledText {
                            visible: Config.services.useTwelveHourClock && Time.amPmStr !== ""
                            anchors.baseline: parent.children[0].baseline
                            mono: true
                            text: Time.amPmStr
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                        }
                    }

                    StyledText {
                        mono: true
                        text: root.inspectingHour ? root.formatHour(root.activeEntry, root.activeIndex) : Time.format("ddd d MMM").toUpperCase()
                        font.pointSize: Appearance.font.size.small
                        color: root.inspectingHour ? Signal.palette.signal : Signal.palette.inkMuted
                    }
                }

                Item {
                    visible: root.showClock
                    Layout.fillWidth: true
                }

                Glyph {
                    name: root.activeIcon
                    color: root.live ? Signal.palette.cue : Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.extraLarge
                }

                ColumnLayout {
                    spacing: 0

                    AnimatedNumber {
                        visible: root.live
                        value: root.activeTempNum
                        suffix: Config.services.useFahrenheit ? "°F" : "°C"
                        mono: true
                        tabular: true
                        pointSize: Appearance.font.size.larger
                        fontWeight: Appearance.font.weight.strong
                        color: Signal.palette.ink
                    }

                    StyledText {
                        visible: !root.live
                        mono: true
                        text: "\u2014"
                        color: Signal.palette.inkMuted
                    }

                    StyledText {
                        text: root.activeCondition
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                        elide: Text.ElideRight
                        Layout.maximumWidth: 160
                    }
                }
            }

            Flickable {
                visible: root.hours.length > 0
                Layout.fillWidth: true
                implicitHeight: stripRow.implicitHeight
                contentWidth: stripRow.implicitWidth
                contentHeight: stripRow.implicitHeight
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Row {
                    id: stripRow

                    spacing: Appearance.spacing.small

                    Repeater {
                        id: stripRepeater

                        model: root.hours

                        StyledRect {
                            id: stripNode

                            required property int index
                            required property var modelData

                            readonly property bool selected: root.activeIndex === index
                            readonly property real nodeTemp: Config.services.useFahrenheit ? (modelData.tempF ?? 0) : (modelData.tempC ?? 0)
                            property alias interactiveItem: stripInteractive

                            implicitWidth: Math.max(24, stripInner.implicitWidth + Appearance.padding.small * 2)
                            implicitHeight: Math.max(24, stripInner.implicitHeight + Appearance.padding.small * 2)
                            radius: VisualTokens.cornerRadius
                            color: stripNode.selected ? Signal.palette.signalWell : Signal.palette.sunken
                            border.width: VisualTokens.borderWidth
                            border.color: stripNode.selected ? Signal.palette.signal : VisualTokens.borderColor

                            Interactive {
                                id: stripInteractive

                                radius: VisualTokens.cornerRadius
                                color: stripNode.selected ? Signal.palette.onSignalWell : Signal.palette.ink

                                Accessible.role: Accessible.Button
                                Accessible.name: `${root.formatHour(stripNode.modelData, stripNode.index)} ${Math.round(stripNode.nodeTemp)}° ${Weather.getWeatherCondition(stripNode.modelData.weatherCode)}`
                                Accessible.checkable: true
                                Accessible.checked: root.selectedIndex === stripNode.index

                                onContainsMouseChanged: {
                                    if (containsMouse)
                                        root.hoveredIndex = stripNode.index;
                                    else if (root.hoveredIndex === stripNode.index)
                                        root.hoveredIndex = -1;
                                }

                                function onClicked(): void {
                                    root.selectedIndex = (root.selectedIndex === stripNode.index) ? -1 : stripNode.index;
                                }

                                Keys.onLeftPressed: event => {
                                    root.stepSelection(-1);
                                    event.accepted = true;
                                }
                                Keys.onRightPressed: event => {
                                    root.stepSelection(1);
                                    event.accepted = true;
                                }
                                Keys.onUpPressed: event => {
                                    root.stepSelection(-1);
                                    event.accepted = true;
                                }
                                Keys.onDownPressed: event => {
                                    root.stepSelection(1);
                                    event.accepted = true;
                                }
                                Keys.onEscapePressed: event => {
                                    if (root.selectedIndex >= 0 || root.hoveredIndex >= 0) {
                                        root.resetSelection();
                                        event.accepted = true;
                                    } else {
                                        event.accepted = false;
                                    }
                                }
                            }

                            Column {
                                id: stripInner

                                anchors.centerIn: parent
                                spacing: 2

                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    mono: true
                                    text: root.formatHour(stripNode.modelData, stripNode.index)
                                    font.pointSize: Appearance.font.size.small
                                    color: stripNode.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                }

                                Glyph {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: stripNode.modelData.icon ?? "cloud"
                                    font.pointSize: Appearance.font.size.normal
                                    color: stripNode.selected ? Signal.palette.onSignalWell : Signal.palette.cue
                                }

                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    mono: true
                                    tabular: true
                                    text: `${Math.round(stripNode.nodeTemp)}°`
                                    font.pointSize: Appearance.font.size.small
                                    font.weight: Appearance.font.weight.medium
                                    color: stripNode.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Real Weather Metrics Footer (sunrise / sunset / humidity / wind) ──
        RowLayout {
            visible: root.showMetrics && root.live
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            MetricPill {
                Layout.fillWidth: true
                glyph: "droplet"
                text: `${Weather.humidity}%`
                accessibleName: qsTr("Humidity %1 percent").arg(Weather.humidity)
            }

            MetricPill {
                Layout.fillWidth: true
                glyph: "wind"
                text: Weather.windSpeed ? Weather.formatWind(Weather.windSpeed) : "\u2014"
                accessibleName: Weather.windSpeed ? qsTr("Wind %1").arg(Weather.formatWind(Weather.windSpeed)) : qsTr("Wind unavailable")
            }

            MetricPill {
                Layout.fillWidth: true
                glyph: "sun"
                text: Weather.sunrise
                accessibleName: qsTr("Sunrise %1").arg(Weather.sunrise)
            }

            MetricPill {
                Layout.fillWidth: true
                glyph: "sunset"
                text: Weather.sunset
                accessibleName: qsTr("Sunset %1").arg(Weather.sunset)
            }
        }
    }

    component MetricPill: StyledRect {
        id: pill

        required property string glyph
        required property string text
        property string accessibleName: ""

        implicitWidth: pillRow.implicitWidth + Appearance.padding.small * 2
        implicitHeight: pillRow.implicitHeight + 6
        radius: VisualTokens.cornerRadius
        color: Signal.palette.sunken
        border.width: VisualTokens.borderWidth
        border.color: VisualTokens.borderColor

        Accessible.role: Accessible.StaticText
        Accessible.name: pill.accessibleName || pill.text

        Row {
            id: pillRow

            anchors.centerIn: parent
            spacing: 4

            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                name: pill.glyph
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                mono: true
                tabular: true
                text: pill.text
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.ink
            }
        }
    }
}
