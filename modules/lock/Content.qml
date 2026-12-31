import qs.components
import qs.components.atmosphere
import qs.services
import qs.config
import qs.modules.instruments as Instruments
import QtQuick
import QtQuick.Layouts

// Lock composition (Signal Bezel, brand surface): supports 5 curated Signal
// layouts while keeping privacy-first defaults (`hideNotifs: true`) and a single
// non-deletable password unlock module. Telemetry and private content stay hidden
// unless explicitly enabled by the owner.
Item {
    id: root

    required property var lock

    readonly property var validLayouts: ["signal-classic", "editorial-left", "minimal-center", "cinema-bottom", "split-studio"]
    readonly property string activeLayout: validLayouts.includes(Config.lock.layout) ? Config.lock.layout : "signal-classic"
    readonly property real edgeMargin: Appearance.padding.large * 2
    readonly property real sideCardWidth: Math.min(360, Math.max(240, root.width * 0.24))
    readonly property real studioRailWidth: Math.min(360, Math.max(260, root.width * 0.25))

    AtmosphereTexture {}

    // Optional 45° diagonal hairline (Control Center › Lock screen). Off by
    // default: drawn from the screen corner and cut by a clip edge it read
    // as a stray rendering line on real outputs (host report, 1.3.0). When
    // on it is a finite segment in the strip left of the centre column —
    // so it can never cross the clock or the sign-in module — that fades
    // out at both ends instead of touching the corner or stopping mid-air.
    Loader {
        id: ornament

        readonly property real strip: Math.max(0, (root.width - center.implicitWidth) / 2 - Appearance.padding.large * 2)

        anchors.fill: parent
        active: Config.lock.diagonalRule && strip > 120 && (root.activeLayout === "signal-classic" || root.activeLayout === "minimal-center")

        sourceComponent: Item {
            id: rule

            // Segment from 20 % to 95 % of the strip along x + y = height.
            readonly property real x0: ornament.strip * 0.2
            readonly property real x1: ornament.strip * 0.95
            readonly property real mid: (x0 + x1) / 2

            Rectangle {
                width: (rule.x1 - rule.x0) * Math.SQRT2
                height: 1
                x: rule.mid - width / 2
                y: root.height - rule.mid - height / 2
                transformOrigin: Item.Center
                rotation: -45
                antialiasing: true
                opacity: Config.appearance.highContrast ? 0.8 : 0.45

                gradient: Gradient {
                    orientation: Gradient.Horizontal

                    GradientStop {
                        position: 0
                        color: Qt.alpha(Signal.palette.ruleStrong, 0)
                    }
                    GradientStop {
                        position: 0.3
                        color: Signal.palette.ruleStrong
                    }
                    GradientStop {
                        position: 0.7
                        color: Signal.palette.ruleStrong
                    }
                    GradientStop {
                        position: 1
                        color: Qt.alpha(Signal.palette.ruleStrong, 0)
                    }
                }
            }
        }
    }

    // Subtle vertical studio divider for split-studio layout.
    Rectangle {
        visible: root.activeLayout === "split-studio"
        x: Math.round(root.edgeMargin + root.studioRailWidth + Appearance.padding.large * 0.75)
        y: root.edgeMargin
        width: 1
        height: Math.max(0, root.height - root.edgeMargin * 2)
        color: Signal.palette.rule
    }

    Center {
        id: center

        activeLayout: root.activeLayout
        clockScale: Math.max(0.75, Math.min(1.5, Config.lock.clockScale ?? 1.0))
        x: {
            if (root.activeLayout === "split-studio")
                return root.edgeMargin + root.studioRailWidth + Appearance.padding.large;
            if (root.activeLayout === "signal-classic" || root.activeLayout === "minimal-center")
                return Math.round((root.width - width) / 2);
            return 0;
        }
        width: {
            if (root.activeLayout === "split-studio")
                return Math.max(420, root.width - root.edgeMargin - root.studioRailWidth - Appearance.padding.large);
            if (root.activeLayout === "signal-classic" || root.activeLayout === "minimal-center")
                return center.implicitWidth;
            return root.width;
        }
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        lock: root.lock
    }

    SystemBadges {
        id: systemBadges

        width: root.activeLayout === "split-studio" ? root.studioRailWidth : Math.min(480, root.width * 0.45)
        x: root.activeLayout === "split-studio" ? root.edgeMargin : Math.max(root.edgeMargin, root.width - implicitWidth - root.edgeMargin)
        y: root.edgeMargin
    }

    ColumnLayout {
        id: weatherMediaCol

        readonly property bool showAny: weatherFrame.visible || mediaFrame.visible

        visible: showAny
        width: root.activeLayout === "split-studio" ? root.studioRailWidth : root.sideCardWidth
        x: root.edgeMargin
        y: {
            if (root.activeLayout === "cinema-bottom")
                return root.edgeMargin;
            if (root.activeLayout === "split-studio")
                return root.edgeMargin + (systemBadges.visible ? systemBadges.height + Appearance.spacing.normal : 0);
            return Math.max(root.edgeMargin, root.height - height - root.edgeMargin);
        }
        spacing: Appearance.spacing.small

        Item {
            Layout.fillWidth: true
            implicitHeight: weatherFrame.implicitHeight
            visible: Config.lock.showWeather && Weather.ready

            Instruments.Frame {
                id: weatherFrame

                anchors.left: parent.left
                anchors.right: parent.right
                implicitHeight: weather.implicitHeight + 24
                padding: 12
                visible: Weather.ready

                WeatherInfo {
                    id: weather

                    anchors.left: parent.left
                    anchors.right: parent.right
                }
            }
        }

        Instruments.Frame {
            id: mediaFrame

            Layout.fillWidth: true
            implicitHeight: media.implicitHeight + 24
            padding: 12
            visible: Config.lock.showMediaCard && media.active

            Media {
                id: media

                anchors.left: parent.left
                anchors.right: parent.right
                lock: root.lock
            }
        }
    }

    Instruments.Frame {
        id: notifFrame

        readonly property real baseH: Config.lock.hideNotifs || Notifs.list.length === 0 ? 128 : Math.min(root.height * 0.5, 420)

        width: root.activeLayout === "split-studio" ? root.studioRailWidth : root.sideCardWidth
        height: {
            if (root.activeLayout === "editorial-left" || root.activeLayout === "cinema-bottom")
                return Math.min(baseH, Math.max(120, root.height * 0.28));
            if (root.activeLayout === "split-studio")
                return Math.max(128, root.height - y - root.edgeMargin);
            return baseH;
        }
        x: {
            if (root.activeLayout === "split-studio")
                return root.edgeMargin;
            return Math.max(root.edgeMargin, root.width - width - root.edgeMargin);
        }
        y: {
            if (root.activeLayout === "cinema-bottom")
                return root.edgeMargin + (systemBadges.visible ? systemBadges.height + Appearance.spacing.small : 0);
            if (root.activeLayout === "split-studio") {
                const topUsed = root.edgeMargin + (systemBadges.visible ? systemBadges.height + Appearance.spacing.normal : 0);
                return weatherMediaCol.visible ? (weatherMediaCol.y + weatherMediaCol.height + Appearance.spacing.normal) : topUsed;
            }
            return Math.max(root.edgeMargin, root.height - height - root.edgeMargin);
        }
        channel: "02"
        title: qsTr("Notifications")

        NotifDock {
            anchors.fill: parent
            lock: root.lock
        }
    }

    AtmosphereLayer {
        lampOrigin: "bottomLeft"
        lampReach: 1.1
    }
}
