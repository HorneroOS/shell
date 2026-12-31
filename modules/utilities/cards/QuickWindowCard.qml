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
    readonly property var activeWin: Compositor.activeWindow
    readonly property var winInfo: Compositor.windowDetails(activeWin)
    readonly property bool hasWindow: winInfo !== null
    readonly property var targetScreen: ({
        name: (winInfo?.monitorName && winInfo.monitorName !== "unknown")
            ? winInfo.monitorName
            : Compositor.focusedOutputName
    })
    readonly property var workspaces: Compositor.workspacesForScreen(targetScreen)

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
        spacing: root.compact ? Appearance.spacing.smaller : Appearance.spacing.normal

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Glyph {
                name: "app-window"
                color: root.hasWindow ? Signal.palette.signal : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Focused window")
                font.family: Appearance.font.family.mono
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                visible: root.hasWindow
                text: root.winInfo?.workspaceName ? qsTr("WS %1").arg(root.winInfo.workspaceName) : ""
                mono: true
                tabular: true
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }
        }

        // Honest empty state when no window is focused
        StyledRect {
            Layout.fillWidth: true
            visible: !root.hasWindow
            implicitHeight: emptyLabel.implicitHeight + Appearance.padding.large * 2

            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            StyledText {
                id: emptyLabel

                anchors.centerIn: parent
                text: qsTr("No focused window")
                color: Signal.palette.inkMuted
                mono: true
                font.pointSize: Appearance.font.size.small
            }
        }

        // Focused window details + capability-gated actions
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasWindow
            spacing: Appearance.spacing.normal

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.winInfo?.title || qsTr("Untitled window")
                    font.pointSize: Appearance.font.size.normal
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.winInfo?.appClass || qsTr("Unknown application")
                    color: Signal.palette.inkMuted
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    elide: Text.ElideRight
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                rowSpacing: Appearance.spacing.small
                columnSpacing: Appearance.spacing.small

                IconTextButton {
                    Layout.fillWidth: true
                    visible: Compositor.supports("windowFloatingToggle")
                    implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                    type: IconTextButton.Tonal
                    toggle: true
                    checked: root.winInfo?.floating === true
                    inactiveColour: Signal.palette.lifted
                    inactiveOnColour: Signal.palette.ink
                    icon: "picture-in-picture"
                    text: root.winInfo?.floating ? qsTr("Tile") : qsTr("Float")
                    font.pointSize: Appearance.font.size.small
                    onClicked: Compositor.toggleWindowFloating(root.activeWin)
                }

                IconTextButton {
                    Layout.fillWidth: true
                    visible: Compositor.supports("fullscreen")
                    implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                    type: IconTextButton.Tonal
                    toggle: true
                    checked: (root.winInfo?.fullscreen ?? 0) > 0
                    inactiveColour: Signal.palette.lifted
                    inactiveOnColour: Signal.palette.ink
                    icon: "arrows-maximize"
                    text: qsTr("Fullscreen")
                    font.pointSize: Appearance.font.size.small
                    onClicked: Compositor.toggleFullscreen()
                }

                IconTextButton {
                    Layout.fillWidth: true
                    visible: Compositor.isHyprland
                    implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                    type: IconTextButton.Tonal
                    toggle: true
                    checked: root.winInfo?.pinned === true
                    inactiveColour: Signal.palette.lifted
                    inactiveOnColour: Signal.palette.ink
                    icon: root.winInfo?.pinned ? "pinned" : "pin"
                    text: root.winInfo?.pinned ? qsTr("Unpin") : qsTr("Pin")
                    font.pointSize: Appearance.font.size.small
                    onClicked: Compositor.pinWindowFor(root.activeWin)
                }

                IconTextButton {
                    Layout.fillWidth: true
                    visible: Compositor.supports("windowClose")
                    implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                    type: IconTextButton.Tonal
                    inactiveColour: Signal.palette.alertWell
                    inactiveOnColour: Signal.palette.onAlertWell
                    icon: "x"
                    text: qsTr("Close")
                    font.pointSize: Appearance.font.size.small
                    onClicked: Compositor.closeWindowFor(root.activeWin)
                }
            }

            // Workspace selector via Compositor.workspacesForScreen
            ColumnLayout {
                Layout.fillWidth: true
                visible: Compositor.supports("windowFocus") && root.workspaces.length > 0
                spacing: Appearance.spacing.small / 2

                StyledText {
                    text: qsTr("Move to workspace")
                    font.family: Appearance.font.family.mono
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Appearance.font.size.small * 0.08
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small / 2

                    Repeater {
                        model: root.workspaces

                        delegate: TextButton {
                            required property var modelData
                            readonly property var wsId: modelData?.id ?? -1
                            readonly property string wsLabel: Compositor.workspaceLabel(modelData, wsId)
                            readonly property bool isCurrent: root.winInfo?.workspaceId === wsId

                            implicitWidth: Math.max(32, label.implicitWidth + horizontalPadding * 2)
                            implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                            type: TextButton.Tonal
                            inactiveColour: isCurrent ? Signal.palette.signalWell : Signal.palette.lifted
                            inactiveOnColour: isCurrent ? Signal.palette.onSignalWell : Signal.palette.ink
                            disabled: isCurrent
                            text: wsLabel
                            Accessible.name: qsTr("Move window to workspace %1").arg(wsLabel)
                            horizontalPadding: Appearance.padding.small
                            verticalPadding: Appearance.padding.smaller / 2
                            font.family: Appearance.font.family.mono
                            font.pointSize: Appearance.font.size.small
                            onClicked: Compositor.moveWindowToWorkspace(root.activeWin, wsId, false)
                        }
                    }
                }
            }
        }
    }
}
