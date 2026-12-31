import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Dashboard Workspaces tab settings (Config.dashboard.workspaces).
SectionContainer {
    id: root

    Layout.fillWidth: true
    alignTop: true

    Eyebrow {
        label: qsTr("Workspaces tab")
        color: Signal.palette.ink
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Configure live window previews, badges, special workspaces, and window actions in the Dashboard Workspaces tab.")
        font.pointSize: Appearance.font.size.small
        color: Signal.palette.inkMuted
        wrapMode: Text.WordWrap
    }

    SwitchRow {
        label: qsTr("Show live workspace preview")
        checked: Config.dashboard.workspaces.showLivePreview
        onToggled: checked => {
            Config.dashboard.workspaces.showLivePreview = checked;
            Config.save();
        }
    }

    SwitchRow {
        label: qsTr("Show special workspaces")
        checked: Config.dashboard.workspaces.showSpecialWorkspaces
        onToggled: checked => {
            Config.dashboard.workspaces.showSpecialWorkspaces = checked;
            Config.save();
        }
    }

    SwitchRow {
        label: qsTr("Show window badges")
        checked: Config.dashboard.workspaces.showWindowBadges
        onToggled: checked => {
            Config.dashboard.workspaces.showWindowBadges = checked;
            Config.save();
        }
    }

    SwitchRow {
        label: qsTr("Show monitor badge")
        checked: Config.dashboard.workspaces.showMonitorBadge
        onToggled: checked => {
            Config.dashboard.workspaces.showMonitorBadge = checked;
            Config.save();
        }
    }

    SwitchRow {
        label: qsTr("Enable window actions")
        checked: Config.dashboard.workspaces.enableWindowActions
        onToggled: checked => {
            Config.dashboard.workspaces.enableWindowActions = checked;
            Config.save();
        }
    }

    SizeSlider {
        target: Config.dashboard.workspaces
        key: "maxAppIcons"
        label: qsTr("Max app icons per workspace")
        from: 1
        to: 10
        defaultValue: 4
        stepSize: 1
        suffix: ""
    }

    SizeSlider {
        target: Config.dashboard.workspaces
        key: "previewHeight"
        label: qsTr("Preview height")
        from: 100
        to: 400
        defaultValue: 200
        stepSize: 10
        suffix: "px"
    }
}
