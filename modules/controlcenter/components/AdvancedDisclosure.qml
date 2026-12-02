pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Accessible two-tier progressive disclosure card for Control Center panes.
// Primary "Essentials" controls stay visible above; technical/expert knobs
// live inside `AdvancedDisclosure` and auto-expand when targeted via
// `forceExpanded` or `session.requestedSection`.
Rectangle {
    id: root

    property string title: qsTr("Advanced")
    property string summary: ""
    property bool expanded: false
    property bool forceExpanded: false
    property string sectionId: ""
    property var matchSections: []
    property var session: null
    property real contentSpacing: Appearance.spacing.normal
    default property alias content: contentColumn.data

    readonly property bool isExpanded: expanded || forceExpanded

    signal toggled(bool expanded)

    function toggle(): void {
        root.expanded = !root.expanded;
        root.toggled(root.expanded);
    }

    function expand(): void {
        if (!root.expanded) {
            root.expanded = true;
            root.toggled(true);
        }
    }

    function _syncDeepLink(): void {
        if (root.forceExpanded) {
            root.expand();
            return;
        }
        if (!root.session)
            return;
        const req = String(root.session.requestedSection || "");
        if (!req)
            return;
        if ((root.sectionId !== "" && req === root.sectionId) || (Array.isArray(root.matchSections) && root.matchSections.indexOf(req) !== -1))
            root.expand();
    }

    objectName: "advancedDisclosure"
    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight
    radius: Appearance.personality.effectiveRounding.normal
    color: "transparent"
    border.width: 1
    border.color: Signal.palette.rule

    Component.onCompleted: root._syncDeepLink()
    onForceExpandedChanged: root._syncDeepLink()

    Connections {
        target: root.session
        enabled: root.session !== null

        function onRequestedSectionChanged(): void {
            root._syncDeepLink();
        }
        function onActiveChanged(): void {
            root._syncDeepLink();
        }
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 0

        Item {
            id: headerItem

            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(headerRow.implicitHeight + Appearance.padding.normal * 2, 48)

            Interactive {
                id: headerButton

                anchors.fill: parent
                color: Signal.palette.ink
                radius: root.radius
                showHoverBackground: false
                Accessible.role: Accessible.Button
                Accessible.name: root.title
                Accessible.description: root.summary
                Accessible.expanded: root.isExpanded
                Accessible.onPressAction: root.toggle()

                function onClicked(): void {
                    root.toggle();
                }
            }

            RowLayout {
                id: headerRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Appearance.padding.large
                anchors.rightMargin: Appearance.padding.large
                spacing: Appearance.spacing.normal

                Glyph {
                    name: "adjustments"
                    color: root.isExpanded ? Signal.palette.signal : Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                    Accessible.ignored: true
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: root.title
                        color: Signal.palette.ink
                        font.pointSize: Appearance.font.size.normal
                        font.weight: Appearance.font.weight.medium
                        elide: Text.ElideRight
                        Accessible.ignored: true
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.summary !== ""
                        text: root.summary
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        wrapMode: Text.WordWrap
                        Accessible.ignored: true
                    }
                }

                StyledText {
                    text: root.isExpanded ? qsTr("Hide") : qsTr("Show")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.smaller
                    Accessible.ignored: true
                }

                Glyph {
                    name: "chevron-down"
                    rotation: root.isExpanded ? 180 : 0
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                    Accessible.ignored: true

                    Behavior on rotation {
                        MotionAnim {
                            kind: "standard"
                            speed: "quick"
                        }
                    }
                }
            }
        }

        Item {
            id: contentWrapper

            Layout.fillWidth: true
            Layout.preferredHeight: root.isExpanded ? (contentColumn.implicitHeight + Appearance.padding.large) : 0
            clip: true

            Behavior on Layout.preferredHeight {
                MotionAnim {
                    kind: "standard"
                    speed: "short"
                }
            }

            Hairline {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                visible: root.isExpanded
            }

            ColumnLayout {
                id: contentColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Appearance.padding.large
                anchors.rightMargin: Appearance.padding.large
                anchors.topMargin: Appearance.padding.normal
                spacing: root.contentSpacing
                enabled: root.isExpanded
                opacity: root.isExpanded ? 1.0 : 0.0

                Behavior on opacity {
                    FadeAnim {
                        leaving: !root.isExpanded
                    }
                }
            }
        }
    }
}
