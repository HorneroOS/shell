import ".."
import qs.components
import qs.components.effects
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property string title
    property string description: ""
    property string summary: ""
    property bool expanded: false
    property bool showBackground: false
    property bool nested: false

    signal toggleRequested

    spacing: Appearance.spacing.small
    Layout.fillWidth: true

    Item {
        id: sectionHeaderItem

        Accessible.role: Accessible.Button
        Accessible.name: root.title
        Accessible.description: root.description !== "" && root.summary !== "" ? `${root.description} (${root.summary})` : (root.description !== "" ? root.description : root.summary)
        Accessible.expanded: root.expanded

        Layout.fillWidth: true
        Layout.preferredHeight: Math.max(titleRow.implicitHeight + Appearance.padding.normal * 2, 48)

        RowLayout {
            id: titleRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Appearance.padding.normal
            anchors.rightMargin: Appearance.padding.normal
            spacing: Appearance.spacing.normal

            Eyebrow {
                label: root.title
                color: Signal.palette.ink
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                visible: root.summary !== ""
                Layout.maximumWidth: Math.max(80, titleRow.width * 0.55)
                text: root.summary
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            Glyph {
                name: "chevron-down"
                rotation: root.expanded ? 180 : 0
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.normal
                Behavior on rotation {
                    Anim {
                        duration: Appearance.anim.durations.short
                        easing.bezierCurve: Appearance.anim.curves.standard
                    }
                }
            }
        }

        Interactive {
            anchors.fill: parent
            color: Signal.palette.ink
            radius: VisualTokens.cardRadius
            showHoverBackground: false
            function onClicked(): void {
                root.toggleRequested();
                root.expanded = !root.expanded;
            }
        }
    }

    default property alias content: contentColumn.data

    Item {
        id: contentWrapper
        Layout.fillWidth: true
        Layout.preferredHeight: root.expanded ? (contentColumn.implicitHeight + Appearance.spacing.small * 2) : 0
        clip: true

        Behavior on Layout.preferredHeight {
            Anim {
                easing.bezierCurve: Appearance.anim.curves.standard
            }
        }

        StyledRect {
            id: backgroundRect
            anchors.fill: parent
            radius: VisualTokens.cardRadius
            border.width: root.showBackground ? VisualTokens.borderWidth : 0
            border.color: VisualTokens.softBorderColor
            color: Signal.transparency.enabled ? Signal.layer(Signal.palette.panel, root.nested ? 3 : 2) : (root.nested ? Signal.palette.raised : Signal.palette.panel)
            opacity: root.showBackground && root.expanded ? 1.0 : 0.0
            visible: root.showBackground

            Behavior on opacity {
                Anim {
                    easing.bezierCurve: Appearance.anim.curves.standard
                }
            }
        }

        ColumnLayout {
            id: contentColumn
            anchors.left: parent.left
            anchors.right: parent.right
            y: Appearance.spacing.small
            anchors.leftMargin: Appearance.padding.normal
            anchors.rightMargin: Appearance.padding.normal
            anchors.bottomMargin: Appearance.spacing.small
            spacing: Appearance.spacing.small
            opacity: root.expanded ? 1.0 : 0.0

            Behavior on opacity {
                Anim {
                    easing.bezierCurve: Appearance.anim.curves.standard
                }
            }

            StyledText {
                id: descriptionText
                Layout.fillWidth: true
                Layout.topMargin: root.description !== "" ? Appearance.spacing.smaller : 0
                Layout.bottomMargin: root.description !== "" ? Appearance.spacing.small : 0
                visible: root.description !== ""
                text: root.description
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                wrapMode: Text.Wrap
            }
        }
    }
}
