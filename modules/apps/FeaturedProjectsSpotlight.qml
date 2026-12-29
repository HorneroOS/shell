import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Editorial "Featured projects" spotlight showcasing Veasel and Witty Terminal.
// Uses AppsStore exclusively for install/launch/detail actions (single-writer horneroctl).
StyledRect {
    id: root

    readonly property var desktopApp: AppsStore.appById("veasel-desktop")
    readonly property var codeApp: AppsStore.appById("veasel-code")
    readonly property var wittyApp: AppsStore.appById("witty")
    readonly property bool desktopInstalled: root._isInstalled("veasel-desktop", root.desktopApp)
    readonly property bool codeInstalled: root._isInstalled("veasel-code", root.codeApp)
    readonly property bool wittyInstalled: root._isInstalled("witty", root.wittyApp)

    function _isInstalled(appId: string, appObj: var): bool {
        if (appObj && appObj.installed === true)
            return true;
        const list = AppsStore.installedApps || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id === appId)
                return true;
        }
        return false;
    }

    function _installOrLaunch(appId: string, appObj: var, fallbackName: string, installed: bool): void {
        if (installed) {
            AppsStore.launchApp(appObj || {
                "id": appId,
                "name": fallbackName
            });
            return;
        }
        const preferredSource = appObj && appObj.preferredSource ? String(appObj.preferredSource) : "";
        AppsStore.installApp(appId, preferredSource, false, true);
    }

    Layout.fillWidth: true
    implicitHeight: spotlightContent.implicitHeight + Appearance.padding.large * 2
    radius: Appearance.rounding.small
    color: Signal.palette.panel
    border.width: 1
    border.color: Signal.palette.signal

    OnAirBar {
        edge: "left"
    }

    ColumnLayout {
        id: spotlightContent

        anchors.fill: parent
        anchors.margins: Appearance.padding.large
        spacing: Appearance.spacing.normal

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Eyebrow {
                Layout.fillWidth: true
                label: qsTr("Featured projects")
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("V-native, MIT-licensed ecosystem tools built to pair natively with HorneroOS")
                color: Signal.palette.inkMuted
                wrapMode: Text.WordWrap
            }
        }

        GridLayout {
            id: cardsGrid

            Layout.fillWidth: true
            columns: root.width >= 820 ? 2 : 1
            columnSpacing: Appearance.spacing.normal
            rowSpacing: Appearance.spacing.normal

            // ── Veasel ───────────────────────────────────────────────────────
            StyledRect {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                Layout.minimumWidth: 0
                implicitHeight: veaselCardCol.implicitHeight + Appearance.padding.normal * 2
                radius: Appearance.rounding.small
                color: Signal.palette.sunken
                border.width: 1
                border.color: Signal.palette.rule

                ColumnLayout {
                    id: veaselCardCol

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.small

                    Flow {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        ProvenancePill {
                            text: qsTr("V-native")
                            tone: "signal"
                        }

                        ProvenancePill {
                            text: qsTr("Local-first")
                            tone: "cue"
                        }

                        ProvenancePill {
                            text: qsTr("MIT")
                            tone: "phosphor"
                        }

                        ProvenancePill {
                            text: qsTr("Zero telemetry")
                            tone: "phosphor"
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Veasel Code & Veasel Desktop")
                        font.family: Appearance.font.family.display
                        font.pointSize: Appearance.font.size.large
                        font.weight: Appearance.font.weight.strong
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Fast, V-native AI coding workspace and terminal agent built for local-first workflows. Pairs directly with Javi Companion over loopback with zero cloud telemetry.")
                        color: Signal.palette.inkMuted
                        wrapMode: Text.WordWrap
                    }

                    Item {
                        Layout.fillHeight: true
                    }

                    Flow {
                        Layout.fillWidth: true
                        Layout.topMargin: Appearance.spacing.smaller
                        spacing: Appearance.spacing.small

                        IconTextButton {
                            icon: root.desktopInstalled ? "player-play" : "download"
                            text: root.desktopInstalled ? qsTr("Launch Veasel Desktop") : qsTr("Install Veasel Desktop")
                            type: IconTextButton.Filled
                            disabled: AppsStore.busy
                            onClicked: root._installOrLaunch("veasel-desktop", root.desktopApp, "Veasel Desktop", root.desktopInstalled)
                        }

                        IconTextButton {
                            icon: root.codeInstalled ? "terminal-2" : "download"
                            text: root.codeInstalled ? qsTr("Launch Veasel Code (TUI)") : qsTr("Install Veasel Code (TUI)")
                            type: IconTextButton.Tonal
                            disabled: AppsStore.busy
                            onClicked: root._installOrLaunch("veasel-code", root.codeApp, "Veasel Code", root.codeInstalled)
                        }

                        TextButton {
                            visible: root.desktopApp !== null || root.codeApp !== null
                            text: qsTr("View details")
                            type: TextButton.Text
                            onClicked: AppsStore.selectApp(root.desktopApp ? "veasel-desktop" : "veasel-code")
                        }

                        IconTextButton {
                            icon: "world"
                            text: "veasel.dev"
                            type: IconTextButton.Text
                            onClicked: Qt.openUrlExternally("https://veasel.dev")
                        }
                    }
                }
            }

            // ── Witty Terminal ───────────────────────────────────────────────
            StyledRect {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                Layout.minimumWidth: 0
                implicitHeight: wittyCardCol.implicitHeight + Appearance.padding.normal * 2
                radius: Appearance.rounding.small
                color: Signal.palette.sunken
                border.width: 1
                border.color: Signal.palette.rule

                ColumnLayout {
                    id: wittyCardCol

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.small

                    Flow {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        ProvenancePill {
                            text: qsTr("Default terminal")
                            tone: "signal"
                        }

                        ProvenancePill {
                            text: qsTr("V-native")
                            tone: "cue"
                        }

                        ProvenancePill {
                            text: qsTr("MIT")
                            tone: "phosphor"
                        }

                        ProvenancePill {
                            text: qsTr("GPU-accelerated")
                            tone: "phosphor"
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Witty Terminal")
                        font.family: Appearance.font.family.display
                        font.pointSize: Appearance.font.size.large
                        font.weight: Appearance.font.weight.strong
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Fast, V-native GPU-accelerated terminal with SIMD VT parsing, Hornero Dynamic live theming, and Kitty graphics protocol support.")
                        color: Signal.palette.inkMuted
                        wrapMode: Text.WordWrap
                    }

                    Item {
                        Layout.fillHeight: true
                    }

                    Flow {
                        Layout.fillWidth: true
                        Layout.topMargin: Appearance.spacing.smaller
                        spacing: Appearance.spacing.small

                        IconTextButton {
                            icon: root.wittyInstalled ? "terminal-2" : "download"
                            text: root.wittyInstalled ? qsTr("Launch Witty") : qsTr("Install Witty")
                            type: IconTextButton.Filled
                            disabled: AppsStore.busy
                            onClicked: root._installOrLaunch("witty", root.wittyApp, "Witty Terminal", root.wittyInstalled)
                        }

                        TextButton {
                            visible: root.wittyApp !== null
                            text: qsTr("View details")
                            type: TextButton.Text
                            onClicked: AppsStore.selectApp("witty")
                        }

                        IconTextButton {
                            icon: "world"
                            text: "witty-terminal.github.io"
                            type: IconTextButton.Text
                            onClicked: Qt.openUrlExternally("https://witty-terminal.github.io")
                        }
                    }
                }
            }
        }
    }
}
