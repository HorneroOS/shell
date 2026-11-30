pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.components
import qs.components.controls
import qs.services
import qs.config

StyledRect {
    id: root

    readonly property var colorPalette: [
        { id: "red", name: qsTr("Red"), hex: "#E53935" },
        { id: "orange", name: qsTr("Orange"), hex: "#FB8C00" },
        { id: "yellow", name: qsTr("Yellow"), hex: "#FDD835" },
        { id: "green", name: qsTr("Green"), hex: "#4CAF50" },
        { id: "blue", name: qsTr("Blue"), hex: "#2196F3" },
        { id: "purple", name: qsTr("Purple"), hex: "#9C27B0" },
        { id: "pink", name: qsTr("Pink"), hex: "#EC407A" },
        { id: "white", name: qsTr("White"), hex: "#FFFFFF" },
        { id: "black", name: qsTr("Black"), hex: "#1A1A1A" }
    ]

    readonly property string activeColorName: {
        if (!Wallpapers.colorFilter || Wallpapers.colorFilter === "")
            return qsTr("All");
        for (let i = 0; i < colorPalette.length; i++) {
            if (colorPalette[i].id === Wallpapers.colorFilter)
                return colorPalette[i].name;
        }
        return Wallpapers.colorFilter;
    }

    color: Qt.rgba(Signal.palette.raised.r, Signal.palette.raised.g, Signal.palette.raised.b, 0.9)
    radius: Appearance.rounding.large

    implicitWidth: layoutRow.implicitWidth + Appearance.padding.normal * 2
    implicitHeight: 38

    Row {
        id: layoutRow
        anchors.centerIn: parent
        spacing: Appearance.spacing.normal

        // Active filter badge & reset action
        StyledRect {
            id: labelBadge

            anchors.verticalCenter: parent.verticalCenter
            color: Wallpapers.colorFilter !== "" ? Signal.palette.cueWell : "transparent"
            radius: Appearance.rounding.normal
            implicitWidth: Math.max(26, badgeContent.implicitWidth + (Wallpapers.colorFilter !== "" ? Appearance.padding.normal : Appearance.padding.small))
            implicitHeight: 26

            Row {
                id: badgeContent
                anchors.centerIn: parent

                StyledText {
                    text: root.activeColorName
                    color: Wallpapers.colorFilter !== "" ? Signal.palette.onCueWell : Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }

                Glyph {
                    visible: Wallpapers.colorFilter !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    name: "x"
                    color: Signal.palette.onCueWell
                    font.pointSize: Appearance.font.size.small
                }
            }

            Interactive {
                radius: parent.radius
                disabled: Wallpapers.colorFilter === ""
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Clear color filter")

                function onClicked(): void {
                    Wallpapers.colorFilter = "";
                }
            }
        }

        // Color swatches
        Repeater {
            model: root.colorPalette

            StyledRect {
                id: swatch

                required property var modelData

                anchors.verticalCenter: parent.verticalCenter
                color: modelData.hex
                radius: Appearance.rounding.full
                // 24px meets the WCAG 2.2 AA minimum target size (2.5.8).
                implicitWidth: 24
                implicitHeight: 24
                border.width: Wallpapers.colorFilter === modelData.id ? 3 : 1
                border.color: Wallpapers.colorFilter === modelData.id ? Signal.palette.ink : Signal.palette.ruleStrong

                Interactive {
                    radius: parent.radius
                    Accessible.role: Accessible.Button
                    Accessible.name: swatch.modelData.name
                    Accessible.checked: Wallpapers.colorFilter === swatch.modelData.id

                    function onClicked(): void {
                        Wallpapers.colorFilter = swatch.modelData.id;
                    }
                }

                Behavior on border.width {
                    Anim {}
                }

                Behavior on border.color {
                    CAnim {}
                }
            }
        }
    }
}
