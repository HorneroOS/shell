pragma ComponentBehavior: Bound

import "../components"
import qs.components
import qs.components.controls
import qs.components.motion
import qs.config
import qs.modules.companion
import qs.services
import Quickshell
import QtQuick
import QtQuick.Layouts

// Control Center > Companions: registered characters and the user's
// independent instances. Javi remains a legacy built-in whose detailed
// preferences live in the sections below; validated data-only
// characters are added here without running package QML.
ChannelPanel {
    id: root

    title: qsTr("Companions")

    ColumnLayout {
        Layout.fillWidth: true
        Layout.margins: Appearance.padding.large
        spacing: Appearance.spacing.normal

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Characters installed on this system. Add an independent companion to the desktop, or manage the ones already out.")
            font.pointSize: Appearance.font.size.smaller
            color: Signal.palette.inkMuted
            wrapMode: Text.Wrap
        }

        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            Repeater {
                model: CompanionRegistry.characters

                StyledRect {
                    id: characterCard

                    required property var modelData

                    readonly property int activeCount: modelData.legacy
                        ? (CompanionStore.enabled ? 1 : 0)
                        : CompanionInstances.genericInstances.filter(i => i.characterId === characterCard.modelData.key).length
                    readonly property bool isActive: activeCount > 0
                    readonly property bool isPixelArt: modelData.legacy || modelData.definition?.canvas?.pixelArt === true
                    readonly property bool canAdd: !modelData.legacy && CompanionInstances.genericInstances.length < CompanionInstances.maxGenericInstances

                    implicitWidth: 186
                    implicitHeight: Math.max(236, cardContent.implicitHeight + Appearance.padding.normal * 2)
                    radius: Appearance.rounding.small
                    color: Signal.palette.panel
                    border.width: 1
                    border.color: cardHover.hovered
                        ? (characterCard.isActive ? Signal.palette.signal : Signal.palette.ruleStrong)
                        : (characterCard.isActive ? Qt.alpha(Signal.palette.signal, 0.55) : Signal.palette.rule)

                    Behavior on border.color {
                        ColorAnimation {
                            duration: Choreography.quick
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Choreography.curves.standard
                        }
                    }

                    HoverHandler {
                        id: cardHover
                    }

                    TactileLayer {
                        id: cardTactile

                        anchors.fill: parent
                        hovered: cardHover.hovered
                        pressed: addButton.stateLayer.pressed
                        pressScale: 0.985
                        hoverScale: 1.0

                        ColumnLayout {
                            id: cardContent

                            anchors.fill: parent
                            anchors.margins: Appearance.padding.normal
                            spacing: Appearance.spacing.small

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                StyledRect {
                                    implicitWidth: sourceLabel.implicitWidth + Appearance.padding.small * 2
                                    implicitHeight: sourceLabel.implicitHeight + 4
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.raised
                                    border.width: 1
                                    border.color: Signal.palette.rule

                                    StyledText {
                                        id: sourceLabel

                                        anchors.centerIn: parent
                                        text: characterCard.modelData.legacy
                                            ? qsTr("Built in")
                                            : (characterCard.modelData.pluginName || characterCard.modelData.pluginId)
                                        font.pointSize: Appearance.font.size.smaller
                                        color: Signal.palette.inkMuted
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                StyledRect {
                                    visible: characterCard.isActive
                                    implicitWidth: activeLabel.implicitWidth + Appearance.padding.small * 2
                                    implicitHeight: activeLabel.implicitHeight + 4
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.phosphorWell
                                    border.width: 1
                                    border.color: Qt.alpha(Signal.palette.phosphor, 0.45)

                                    StyledText {
                                        id: activeLabel

                                        anchors.centerIn: parent
                                        text: qsTr("%1 active").arg(characterCard.activeCount)
                                        font.pointSize: Appearance.font.size.smaller
                                        font.weight: Appearance.font.weight.medium
                                        color: Signal.palette.onPhosphorWell
                                    }
                                }
                            }

                            StyledRect {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 108
                                Layout.preferredHeight: 108
                                radius: Appearance.rounding.small
                                color: Signal.palette.sunken
                                border.width: 1
                                border.color: Signal.palette.rule

                                Image {
                                    anchors.fill: parent
                                    anchors.margins: Appearance.padding.small
                                    asynchronous: true
                                    cache: true
                                    fillMode: Image.PreserveAspectFit
                                    sourceSize.width: 96
                                    sourceSize.height: 96
                                    smooth: !characterCard.isPixelArt
                                    source: characterCard.modelData.previewUrl
                                    Accessible.ignored: true
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: CompanionRegistry.displayName(characterCard.modelData)
                                font.weight: Appearance.font.weight.medium
                                color: Signal.palette.ink
                                elide: Text.ElideRight
                            }

                            Item {
                                Layout.fillHeight: true
                            }

                            StyledRect {
                                visible: characterCard.modelData.legacy
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: legacyBadgeText.implicitWidth + Appearance.padding.normal * 2
                                implicitHeight: legacyBadgeText.implicitHeight + Appearance.padding.smaller * 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.cueWell
                                border.width: 1
                                border.color: Qt.alpha(Signal.palette.cue, 0.45)

                                StyledText {
                                    id: legacyBadgeText

                                    anchors.centerIn: parent
                                    text: qsTr("Configured below")
                                    font.pointSize: Appearance.font.size.smaller
                                    font.weight: Appearance.font.weight.medium
                                    color: Signal.palette.onCueWell
                                }
                            }

                            TextButton {
                                id: addButton

                                visible: !characterCard.modelData.legacy
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillWidth: true
                                text: qsTr("Add to desktop")
                                type: TextButton.Filled
                                disabled: !characterCard.canAdd
                                enabled: characterCard.canAdd
                                onClicked: CompanionInstances.addInstance(characterCard.modelData.key)
                            }
                        }
                    }
                }
            }
        }

        StyledText {
            visible: CompanionRegistry.diagnostics.length > 0
            Layout.fillWidth: true
            text: qsTr("Some character definitions could not be loaded: %1").arg(CompanionRegistry.diagnostics.join("; "))
            font.pointSize: Appearance.font.size.smaller
            color: Signal.palette.alert
            wrapMode: Text.Wrap
        }

        StyledText {
            Layout.topMargin: Appearance.spacing.small
            text: qsTr("On the desktop")
            font.pointSize: Appearance.font.size.smaller
            font.weight: Appearance.font.weight.medium
            color: Signal.palette.inkMuted
        }

        StyledText {
            visible: CompanionInstances.genericInstances.length === 0
            Layout.fillWidth: true
            text: qsTr("No additional companions are out yet.")
            font.pointSize: Appearance.font.size.smaller
            color: Signal.palette.inkMuted
            wrapMode: Text.Wrap
        }

        Repeater {
            model: CompanionInstances.genericInstances

            StyledRect {
                id: instanceCard

                required property var modelData

                readonly property var character: CompanionRegistry.characterByKey(modelData.characterId)
                readonly property var definition: character ? character.definition : null
                readonly property bool canDuplicate: !!character && CompanionInstances.genericInstances.length < CompanionInstances.maxGenericInstances

                Layout.fillWidth: true
                implicitHeight: instanceCol.implicitHeight + Appearance.padding.large * 2
                radius: Appearance.rounding.small
                color: Signal.palette.panel
                border.width: 1
                border.color: modelData.enabled ? Signal.palette.ruleStrong : Signal.palette.rule

                ColumnLayout {
                    id: instanceCol

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.large
                    spacing: Appearance.spacing.normal

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.normal

                        StyledRect {
                            Layout.preferredWidth: 56
                            Layout.preferredHeight: 56
                            radius: Appearance.rounding.small
                            color: Signal.palette.sunken
                            border.width: 1
                            border.color: Signal.palette.rule

                            Image {
                                anchors.fill: parent
                                anchors.margins: 4
                                asynchronous: true
                                cache: true
                                fillMode: Image.PreserveAspectFit
                                sourceSize.width: 48
                                sourceSize.height: 48
                                smooth: !(instanceCard.definition?.canvas?.pixelArt === true)
                                source: instanceCard.character ? instanceCard.character.previewUrl : ""
                                Accessible.ignored: true
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            StyledText {
                                Layout.fillWidth: true
                                text: instanceCard.character ? CompanionRegistry.displayName(instanceCard.character) : qsTr("Unavailable character")
                                font.weight: Appearance.font.weight.medium
                                color: Signal.palette.ink
                                elide: Text.ElideRight
                            }

                            StyledRect {
                                visible: !!instanceCard.character
                                implicitWidth: idBadge.implicitWidth + Appearance.padding.small * 2
                                implicitHeight: idBadge.implicitHeight + 4
                                radius: Appearance.rounding.small
                                color: Signal.palette.raised
                                border.width: 1
                                border.color: Signal.palette.rule

                                StyledText {
                                    id: idBadge

                                    anchors.centerIn: parent
                                    text: instanceCard.modelData.id
                                    font.family: Appearance.font.family.mono
                                    font.pointSize: Appearance.font.size.smaller
                                    color: Signal.palette.inkMuted
                                }
                            }

                            StyledText {
                                visible: !instanceCard.character
                                Layout.fillWidth: true
                                text: qsTr("Its package is not loaded; this instance and its settings are kept.")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.alert
                                wrapMode: Text.Wrap
                            }
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignVCenter
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: qsTr("Duplicate")
                                type: TextButton.Tonal
                                disabled: !instanceCard.canDuplicate
                                enabled: instanceCard.canDuplicate
                                onClicked: CompanionInstances.duplicateInstance(instanceCard.modelData.id)
                            }

                            TextButton {
                                text: qsTr("Remove")
                                type: TextButton.Tonal
                                inactiveColour: removeHover.hovered ? Signal.palette.alertWell : "transparent"
                                inactiveOnColour: removeHover.hovered ? Signal.palette.onAlertWell : Signal.palette.alert
                                border.width: 1
                                border.color: removeHover.hovered ? Signal.palette.alert : Qt.alpha(Signal.palette.alert, 0.4)
                                onClicked: CompanionInstances.removeInstance(instanceCard.modelData.id)

                                HoverHandler {
                                    id: removeHover
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: Signal.palette.rule
                    }

                    SwitchRow {
                        label: qsTr("Enabled")
                        checked: instanceCard.modelData.enabled
                        onToggled: checked => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "enabled": checked
                        })
                    }

                    PrefPick {
                        visible: !!instanceCard.definition
                        label: qsTr("Skin")
                        current: instanceCard.modelData.skin
                        defaultValue: instanceCard.definition ? instanceCard.definition.defaultSkin : "default"
                        options: instanceCard.definition ? Object.keys(instanceCard.definition.skins).map(id => ({
                                    "id": id,
                                    "label": CompanionRegistry.displayName({
                                        "names": instanceCard.definition.skins[id].names
                                    })
                                })) : []
                        onPicked: id => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "skin": id
                        })
                    }

                    PrefPick {
                        // Only personalities the character actually offers;
                        // a single-option character needs no picker.
                        visible: !!instanceCard.definition && !!instanceCard.definition.personality && instanceCard.definition.personality.options.length > 1
                        label: qsTr("Personality")
                        current: instanceCard.modelData.personalityId
                        defaultValue: instanceCard.definition && instanceCard.definition.personality ? instanceCard.definition.personality.default : ""
                        options: instanceCard.definition && instanceCard.definition.personality ? instanceCard.definition.personality.options.map(option => ({
                                    "id": option.id,
                                    "label": CompanionRegistry.displayName({
                                        "names": option.names
                                    })
                                })) : []
                        onPicked: id => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "personalityId": id
                        })
                    }

                    PrefPick {
                        label: qsTr("Monitor")
                        current: instanceCard.modelData.screenName
                        defaultValue: ""
                        options: [{
                                "id": "",
                                "label": qsTr("Focused monitor")
                            }].concat(Quickshell.screens.map(s => ({
                                    "id": s.name,
                                    "label": s.name
                                })))
                        onPicked: id => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "screenName": id
                        })
                    }

                    PrefSlider {
                        label: qsTr("Size")
                        value: instanceCard.modelData.scale
                        from: 0.5
                        to: 2.0
                        stepSize: 0.05
                        decimals: 2
                        defaultValue: 1.0
                        suffix: "×"
                        onChanged: v => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "scale": v
                        })
                    }

                    SwitchRow {
                        visible: !!instanceCard.definition && !!instanceCard.definition.habitat
                        label: qsTr("Habitat")
                        checked: instanceCard.modelData.habitatEnabled
                        onToggled: checked => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "habitatEnabled": checked
                        })
                    }

                    // One switch per accessory of the current skin. The
                    // renderer and sanitizer already supported these; only
                    // the control was missing, so defaultAccessories were
                    // effectively read-only for users.
                    Repeater {
                        model: {
                            const skin = instanceCard.definition ? instanceCard.definition.skins[instanceCard.modelData.skin] : null;
                            return skin ? skin.accessories : [];
                        }

                        SwitchRow {
                            required property var modelData

                            label: CompanionRegistry.displayName({
                                "names": modelData.names
                            })
                            checked: (instanceCard.modelData.accessories || []).includes(modelData.id)
                            onToggled: checked => {
                                const current = (instanceCard.modelData.accessories || []).slice();
                                const at = current.indexOf(modelData.id);
                                if (checked && at < 0)
                                    current.push(modelData.id);
                                else if (!checked && at >= 0)
                                    current.splice(at, 1);
                                CompanionInstances.updateInstance(instanceCard.modelData.id, {
                                    "accessories": current
                                });
                            }
                        }
                    }

                    SwitchRow {
                        label: qsTr("May react to events")
                        checked: instanceCard.modelData.reactions
                        onToggled: checked => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "reactions": checked
                        })
                    }

                    PrefPick {
                        label: qsTr("Assistant")
                        current: instanceCard.modelData.assistantBinding
                        defaultValue: "none"
                        // Only offer what the character declares compatible
                        // (assistantCompatibility in its definition): a
                        // character that declares only "none" must not
                        // present Hermes/Veasel as if they could take effect.
                        options: {
                            const compatible = (instanceCard.definition && instanceCard.definition.assistantCompatibility) || ["none"];
                            const all = [
                                {
                                    "id": "none",
                                    "label": qsTr("None (decorative)")
                                },
                                {
                                    "id": "hermes",
                                    "label": qsTr("Hermes")
                                },
                                {
                                    "id": "veasel",
                                    "label": qsTr("Veasel")
                                }
                            ];
                            return all.filter(option => compatible.includes(option.id));
                        }
                        help: qsTr("Decorative companions use no inference. A binding only takes effect through the trusted assistant contracts; the character package itself gains no tools or permissions.")
                        onPicked: id => CompanionInstances.updateInstance(instanceCard.modelData.id, {
                            "assistantBinding": id
                        })
                    }

                    StyledText {
                        visible: instanceCard.modelData.assistantBinding === "veasel"
                        Layout.fillWidth: true
                        text: VeaselBridge.reachable
                            ? qsTr("Veasel local runtime connected (127.0.0.1:4097).")
                            : qsTr("Veasel offline — Javi connects automatically over loopback when Veasel runs locally.")
                        font.pointSize: Appearance.font.size.smaller
                        color: VeaselBridge.reachable ? Signal.palette.phosphor : Signal.palette.inkMuted
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Appearance.spacing.small

                        Item {
                            Layout.fillWidth: true
                        }

                        TextButton {
                            text: qsTr("Reset position")
                            type: TextButton.Tonal
                            onClicked: CompanionInstances.updateInstance(instanceCard.modelData.id, {
                                "posX": 0.82,
                                "posY": 0.9
                            })
                        }
                    }
                }
            }
        }

        PrefPick {
            label: qsTr("Reaction goes to")
            current: CompanionInstances.reactionTarget
            defaultValue: "primary"
            options: [
                {
                    "id": "primary",
                    "label": qsTr("Javi")
                },
                {
                    "id": "none",
                    "label": qsTr("No companion")
                }
            ].concat(CompanionInstances.genericInstances.map(instance => {
                const character = CompanionRegistry.characterByKey(instance.characterId);
                return {
                    "id": instance.id,
                    "label": character ? CompanionRegistry.displayName(character) : instance.id
                };
            }))
            help: qsTr("One companion at a time. The existing kind, mode, quiet-hours and rate-limit rules still decide first.")
            onPicked: id => CompanionInstances.setReactionTarget(id)
        }
    }
}
