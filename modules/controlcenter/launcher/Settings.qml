pragma ComponentBehavior: Bound

import ".."
import "../components"
import "../../launcher/services"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    height: implicitHeight

    required property Session session

    spacing: Appearance.spacing.normal

    SettingsHeader {
        icon: "apps"
        title: qsTr("Launcher Settings")
    }

    SectionHeader {
        Layout.topMargin: Appearance.spacing.large
        title: qsTr("General")
        description: qsTr("General launcher settings")
    }

    SectionContainer {
        ToggleRow {
            label: qsTr("Enabled")
            checked: Config.launcher.enabled
            toggle.onToggled: {
                Config.launcher.enabled = checked;
                Config.save();
            }
        }

        ToggleRow {
            label: qsTr("Show on hover")
            checked: Config.launcher.showOnHover
            toggle.onToggled: {
                Config.launcher.showOnHover = checked;
                Config.save();
            }
        }

        ToggleRow {
            label: qsTr("Vim keybinds")
            checked: Config.launcher.vimKeybinds
            toggle.onToggled: {
                Config.launcher.vimKeybinds = checked;
                Config.save();
            }
        }
    }

    SectionHeader {
        Layout.topMargin: Appearance.spacing.large
        title: qsTr("Placement")
        description: qsTr("Where the launcher opens along the bottom edge")
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        ChoiceRow {
            target: Config.launcher
            key: "align"
            label: qsTr("Launcher position")
            defaultValue: "center"
            options: [
                {
                    id: "left",
                    label: qsTr("Left")
                },
                {
                    id: "center",
                    label: qsTr("Centre")
                },
                {
                    id: "right",
                    label: qsTr("Right")
                }
            ]
        }
    }

    SectionHeader {
        Layout.topMargin: Appearance.spacing.large
        title: qsTr("Display")
        description: qsTr("Display and appearance settings")
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small / 2

        SizeSlider {
            target: Config.launcher
            key: "maxShown"
            label: qsTr("Max shown items")
            from: 3
            to: 16
            defaultValue: 8
            stepSize: 1
            suffix: ""
        }
    }

    SectionHeader {
        Layout.topMargin: Appearance.spacing.large
        title: qsTr("Calculator currency (FX)")
        description: qsTr("Optional daily currency rates for launcher calculations")
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        ToggleRow {
            label: qsTr("Online currency exchange rates")
            checked: Calc.fxOnlineEnabled
            toggle.onToggled: Calc.setFxEnabled(checked)
        }

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Disabled by default. When enabled, fetches daily USD reference rates and caches them locally.")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            wrapMode: Text.WordWrap
        }
    }

    AdvancedDisclosure {
        Layout.topMargin: Appearance.spacing.large
        Layout.fillWidth: true
        session: root.session
        sectionId: "launcher-advanced"
        title: qsTr("Advanced")
        summary: qsTr("Dangerous actions, drag threshold, prefixes, fuzzy search, item dimensions, hidden apps, and FX cache.")

        ToggleRow {
            label: qsTr("Enable dangerous actions")
            checked: Config.launcher.enableDangerousActions
            toggle.onToggled: {
                Config.launcher.enableDangerousActions = checked;
                Config.save();
            }
        }

        SizeSlider {
            target: Config.launcher
            key: "dragThreshold"
            label: qsTr("Drag threshold")
            from: 10
            to: 200
            defaultValue: 50
            stepSize: 5
        }

        SectionHeader {
            title: qsTr("Prefixes")
            description: qsTr("Command prefix settings")
        }

        SectionContainer {
            Layout.fillWidth: true
            contentSpacing: Appearance.spacing.small / 2

            PropertyRow {
                label: qsTr("Special prefix")
                value: Config.launcher.specialPrefix || qsTr("None")
            }

            PropertyRow {
                showTopMargin: true
                label: qsTr("Action prefix")
                value: Config.launcher.actionPrefix || qsTr("None")
            }
        }

        SectionHeader {
            title: qsTr("Fuzzy search")
            description: qsTr("Fuzzy search settings")
        }

        SectionContainer {
            Layout.fillWidth: true

            ToggleRow {
                label: qsTr("Apps")
                checked: Config.launcher.useFuzzy.apps
                toggle.onToggled: {
                    Config.launcher.useFuzzy.apps = checked;
                    Config.save();
                }
            }

            ToggleRow {
                label: qsTr("Actions")
                checked: Config.launcher.useFuzzy.actions
                toggle.onToggled: {
                    Config.launcher.useFuzzy.actions = checked;
                    Config.save();
                }
            }
        }

        SectionHeader {
            title: qsTr("Sizes")
            description: qsTr("Size of launcher items; each has a Reset to the factory value")
        }

        SectionContainer {
            Layout.fillWidth: true
            contentSpacing: Appearance.spacing.small

            SizeSlider {
                target: Config.launcher.sizes
                key: "itemWidth"
                label: qsTr("Item width")
                from: 400
                to: 1000
                defaultValue: 640
                stepSize: 10
            }
            SizeSlider {
                target: Config.launcher.sizes
                key: "itemHeight"
                label: qsTr("Item height")
                from: 32
                to: 80
                defaultValue: 44
                stepSize: 2
            }
        }

        SectionHeader {
            title: qsTr("Hidden apps")
            description: qsTr("Applications hidden from launcher")
        }

        SectionContainer {
            Layout.fillWidth: true
            contentSpacing: Appearance.spacing.small / 2

            PropertyRow {
                label: qsTr("Total hidden")
                value: qsTr("%1").arg(Config.launcher.hiddenApps ? Config.launcher.hiddenApps.length : 0)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            StyledText {
                Layout.fillWidth: true
                text: Calc.fxLoading
                    ? qsTr("Refreshing FX rates…")
                    : (Calc.fxFetchedAt > 0
                        ? qsTr("FX cache active (updated %1)").arg(new Date(Calc.fxFetchedAt).toLocaleString())
                        : (Calc.fxStatus === "error" ? qsTr("FX refresh failed (offline)") : qsTr("Offline (FX rates uncached)")))
                font.pointSize: Appearance.font.size.small
                color: Calc.fxStatus === "error" ? Signal.palette.alert : Signal.palette.inkMuted
                wrapMode: Text.WordWrap
            }

            TextButton {
                text: qsTr("Refresh FX rates")
                type: TextButton.Tonal
                disabled: !Calc.fxOnlineEnabled || Calc.fxLoading
                onClicked: Calc.refreshFxRates()
            }
        }
    }
}
