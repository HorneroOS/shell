pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

StyledRect {
    id: root

    property bool compact: false
    readonly property var _nl: typeof NightLight !== "undefined" ? NightLight : null
    readonly property bool nlAvailable: Boolean(root._nl && (root._nl.available === true || (typeof root._nl.available === "string" && root._nl.available !== "")))
    readonly property bool nlActive: root._nl?.active === true
    readonly property int nlTemperature: root._nl?.temperature ?? 4500
    readonly property string nlMode: root._nl?.mode ? String(root._nl.mode) : "manual"
    readonly property string nlSunriseStr: root._nl?.sunriseStr ?? ""
    readonly property string nlSunsetStr: root._nl?.sunsetStr ?? ""
    readonly property string nlSchedule: root._nl?.schedule ?? ""
    readonly property bool nlStudioWarning: root._nl?.studioWarning === true

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + (root.compact ? Appearance.padding.normal : Appearance.padding.large) * 2

    radius: Appearance.rounding.small
    color: Signal.palette.panel
    border.width: 1
    border.color: Signal.palette.rule

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: root.compact ? Appearance.padding.normal : Appearance.padding.large
        spacing: root.compact ? Appearance.spacing.smaller : Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            StyledRect {
                implicitWidth: implicitHeight
                implicitHeight: icon.implicitHeight + Appearance.padding.smaller * 2

                radius: Appearance.rounding.small
                color: root.nlActive ? Signal.palette.signalWell : Signal.palette.sunken
                border.width: 1
                border.color: root.nlActive ? Signal.palette.signal : Signal.palette.rule

                Glyph {
                    id: icon

                    anchors.centerIn: parent
                    name: root.nlActive ? "moon-stars" : "moon"
                    color: root.nlActive ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.large
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Night light")
                    font.pointSize: Appearance.font.size.normal
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!root.nlAvailable)
                            return qsTr("Backend unavailable");
                        const modeTag = root.nlMode;
                        if (root.nlActive)
                            return qsTr("%1 K · %2").arg(root.nlTemperature).arg(modeTag);
                        if (modeTag === "solar" && root.nlSunriseStr && root.nlSunsetStr)
                            return qsTr("Solar · %1–%2").arg(root.nlSunsetStr).arg(root.nlSunriseStr);
                        if (modeTag === "fixed" && root.nlSchedule)
                            return qsTr("Scheduled · %1").arg(root.nlSchedule);
                        return qsTr("Off");
                    }
                    color: Signal.palette.inkMuted
                    tabular: true
                    font.pointSize: Appearance.font.size.small
                    elide: Text.ElideRight
                }
            }

            StyledSwitch {
                Accessible.name: qsTr("Toggle Night Light")
                enabled: root.nlAvailable
                checked: root.nlActive
                onToggled: root._nl?.toggle()
            }
        }

        // Kelvin color temperature slider (1000..6500K)
        RowLayout {
            Layout.fillWidth: true
            visible: root.nlAvailable
            spacing: Appearance.spacing.small

            StyledSlider {
                id: kelvinSlider

                Layout.fillWidth: true
                implicitHeight: 24
                from: 1000
                to: 6500
                stepSize: 100
                value: root.nlTemperature
                accessibleName: qsTr("Night Light color temperature")
                onMoved: root._nl?.setTemperature(Math.round(value))
            }

            StyledText {
                text: `${Math.round(kelvinSlider.value)} K`
                mono: true
                tabular: true
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }
        }

        // Studio mode color-accuracy warning + one-click pause
        StyledRect {
            Layout.fillWidth: true
            visible: root.nlStudioWarning
            implicitHeight: studioRow.implicitHeight + Appearance.padding.small * 2

            radius: Appearance.rounding.small
            color: Signal.palette.cueWell
            border.width: 1
            border.color: Signal.palette.cue

            RowLayout {
                id: studioRow

                anchors.fill: parent
                anchors.margins: Appearance.padding.small
                spacing: Appearance.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Color tint active in Studio mode")
                    color: Signal.palette.onCueWell
                    font.pointSize: Appearance.font.size.small
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }

                TextButton {
                    text: qsTr("Pause for Studio")
                    type: TextButton.Tonal
                    horizontalPadding: Appearance.padding.small
                    verticalPadding: Appearance.padding.smaller / 2
                    font.pointSize: Appearance.font.size.small
                    onClicked: root._nl?.pauseForStudio()
                }
            }
        }
    }
}
