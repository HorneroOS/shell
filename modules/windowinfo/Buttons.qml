import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property var client
    property ShellScreen screen: null
    readonly property var info: Compositor.windowDetails(client)
    readonly property var targetScreen: {
        const mon = root.info?.monitorName ?? "";
        if (mon !== "" && mon !== "unknown")
            return { "name": mon };
        if (root.screen)
            return root.screen;
        return { "name": Compositor.focusedOutputName };
    }
    readonly property var niriWorkspaces: Compositor.isNiri ? Compositor.workspacesForScreen(root.targetScreen) : []
    property bool moveToWsExpanded

    anchors.fill: parent
    spacing: Appearance.spacing.small

    RowLayout {
        Layout.topMargin: Appearance.padding.large
        Layout.leftMargin: Appearance.padding.large
        Layout.rightMargin: Appearance.padding.large

        spacing: Appearance.spacing.normal

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Move to workspace")
            elide: Text.ElideRight
        }

        StyledRect {
            color: Signal.palette.signal
            radius: Appearance.rounding.small

            implicitWidth: Math.max(28, moveToWsIcon.implicitWidth + Appearance.padding.small * 2)
            implicitHeight: Math.max(28, moveToWsIcon.implicitHeight + Appearance.padding.small)

            Accessible.role: Accessible.Button
            Accessible.name: root.moveToWsExpanded ? qsTr("Collapse workspace selector") : qsTr("Expand workspace selector")

            Interactive {
                radius: parent.radius
                color: Signal.palette.onSignal

                function onClicked(): void {
                    root.moveToWsExpanded = !root.moveToWsExpanded;
                }
            }

            Glyph {
                id: moveToWsIcon

                anchors.centerIn: parent

                animate: true
                name: root.moveToWsExpanded ? "chevron-down" : "chevron-right"
                color: Signal.palette.onSignal
                font.pointSize: Appearance.font.size.large
            }
        }
    }

    WrapperItem {
        Layout.fillWidth: true
        Layout.leftMargin: Appearance.padding.large * 2
        Layout.rightMargin: Appearance.padding.large * 2

        Layout.preferredHeight: root.moveToWsExpanded ? implicitHeight : 0
        visible: height > 0
        clip: true

        topMargin: Appearance.spacing.normal
        bottomMargin: Appearance.spacing.normal

        GridLayout {
            id: wsGrid

            rowSpacing: Appearance.spacing.smaller
            columnSpacing: Appearance.spacing.normal
            columns: 5

            Repeater {
                model: Compositor.isNiri ? root.niriWorkspaces : 10

                Button {
                    required property int index
                    required property var modelData
                    readonly property int wsId: Compositor.isNiri ? (modelData?.id ?? -1) : Math.floor((Compositor.activeWorkspaceBaseId() - 1) / 10) * 10 + index + 1
                    readonly property string wsLabel: Compositor.isNiri ? Compositor.workspaceLabel(modelData, modelData?.id ?? "") : String(wsId)
                    readonly property bool isCurrent: root.info?.workspaceId === wsId

                    color: isCurrent ? Signal.tPalette.lifted : Signal.palette.phosphorWell
                    onColor: isCurrent ? Signal.palette.ink : Signal.palette.onPhosphorWell
                    text: wsLabel
                    accessibleName: qsTr("Move window to workspace %1").arg(wsLabel)
                    disabled: isCurrent

                    function onClicked(): void {
                        Compositor.moveWindowToWorkspace(root.client, wsId, false);
                    }
                }
            }
        }

        Behavior on Layout.preferredHeight {
            Anim {}
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Appearance.padding.large
        Layout.rightMargin: Appearance.padding.large
        Layout.bottomMargin: Appearance.padding.large

        spacing: root.info?.floating ? Appearance.spacing.normal : Appearance.spacing.small

        Button {
            color: Signal.palette.cueWell
            onColor: Signal.palette.onCueWell
            text: root.info?.floating ? qsTr("Tile") : qsTr("Float")

            function onClicked(): void {
                Compositor.toggleWindowFloating(root.client);
            }
        }

        Loader {
            active: root.info?.floating === true && Compositor.isHyprland
            Layout.fillWidth: active
            Layout.leftMargin: active ? 0 : -parent.spacing
            Layout.rightMargin: active ? 0 : -parent.spacing

            sourceComponent: Button {
                color: Signal.palette.cueWell
                onColor: Signal.palette.onCueWell
                text: root.info?.pinned ? qsTr("Unpin") : qsTr("Pin")

                function onClicked(): void {
                    Compositor.pinWindowFor(root.client);
                }
            }
        }

        Button {
            color: Signal.palette.alertWell
            onColor: Signal.palette.onAlertWell
            text: qsTr("Kill")

            function onClicked(): void {
                Compositor.closeWindowFor(root.client);
            }
        }
    }

    component Button: StyledRect {
        property color onColor: Signal.palette.ink
        property alias disabled: stateLayer.disabled
        property alias text: label.text
        property string accessibleName: ""

        Accessible.role: Accessible.Button
        Accessible.name: accessibleName || label.text

        function onClicked(): void {
        }

        radius: Appearance.rounding.small

        Layout.fillWidth: true
        implicitHeight: Math.max(28, label.implicitHeight + Appearance.padding.small * 2)

        Interactive {
            id: stateLayer

            radius: parent.radius
            color: parent.onColor

            function onClicked(): void {
                parent.onClicked();
            }
        }

        StyledText {
            id: label

            anchors.centerIn: parent

            animate: true
            color: parent.onColor
            font.pointSize: Appearance.font.size.normal
        }
    }
}
