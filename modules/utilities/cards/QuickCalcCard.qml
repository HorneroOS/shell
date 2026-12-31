pragma ComponentBehavior: Bound

import "../../launcher/services/calcparser.js" as CalcParser
import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

StyledRect {
    id: root

    property bool compact: false
    readonly property string expr: inputField.text.trim()
    readonly property var result: expr.length > 0 ? CalcParser.evaluate(expr) : ({ ok: false, error: "empty" })
    property bool copied: false

    function copyResult(): void {
        if (!root.result.ok)
            return;
        const txt = String(root.result.text ?? "");
        if (txt.length === 0)
            return;
        Clipboard.copyText(txt);
        Quickshell.clipboardText = txt;
        root.copied = true;
        copyFeedbackTimer.restart();
    }

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + (root.compact ? Appearance.padding.normal : Appearance.padding.large) * 2

    radius: Appearance.rounding.small
    color: Signal.palette.panel
    border.width: 1
    border.color: Signal.palette.rule

    Timer {
        id: copyFeedbackTimer

        interval: 1500
        repeat: false
        onTriggered: root.copied = false
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: root.compact ? Appearance.padding.normal : Appearance.padding.large
        spacing: root.compact ? Appearance.spacing.smaller : Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Glyph {
                name: "calculator"
                color: Signal.palette.signal
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Quick calc & units")
                font.family: Appearance.font.family.mono
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }
        }

        StyledRect {
            id: inputWell

            Layout.fillWidth: true
            implicitHeight: inputField.implicitHeight + Appearance.padding.small * 2

            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: inputField.activeFocus ? Signal.palette.focus : Signal.palette.ruleStrong

            StyledTextField {
                id: inputField

                anchors.fill: parent
                anchors.leftMargin: Appearance.padding.normal
                anchors.rightMargin: Appearance.padding.normal

                placeholderText: qsTr("e.g. 24px to rem, 1280*0.75, 5km to mi")
                Accessible.role: Accessible.EditableText
                Accessible.name: qsTr("Quick calculator expression")
                font.family: Appearance.font.family.mono
                onAccepted: root.copyResult()
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: Math.max(32, resultRow.implicitHeight + Appearance.padding.smaller * 2)

            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            RowLayout {
                id: resultRow

                anchors.fill: parent
                anchors.leftMargin: Appearance.padding.normal
                anchors.rightMargin: Appearance.padding.smaller
                spacing: Appearance.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (root.expr.length === 0)
                            return qsTr("Enter math or unit conversion");
                        if (root.result.ok)
                            return `= ${root.result.text}`;
                        if (root.result.error === "fx_offline")
                            return root.result.text;
                        return qsTr("Invalid expression");
                    }
                    color: root.result.ok ? Signal.palette.ink : (root.expr.length > 0 && root.result.error === "fx_offline" ? Signal.palette.signal : Signal.palette.inkMuted)
                    mono: true
                    tabular: true
                    font.pointSize: Appearance.font.size.normal
                    elide: Text.ElideRight
                }

                IconButton {
                    icon: root.copied ? "check" : "copy"
                    accessibleName: qsTr("Copy calculation result")
                    disabled: !root.result.ok
                    type: IconButton.Text
                    implicitWidth: Math.max(24, implicitHeight)
                    implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                    onClicked: root.copyResult()
                }
            }
        }
    }
}
