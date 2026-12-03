pragma ComponentBehavior: Bound

import qs.components.motion
import qs.config
import qs.services
import Quickshell
import Quickshell.Wayland
import QtQuick

// Native host for validated data-only companions. It creates one
// bounded bottom-layer window per generic instance, never a Loader
// for package entrypoints. Javi keeps its dedicated legacy host.
Scope {
    id: root

    CompanionInstancesPersist {}

    // Restrained companion-to-companion beats: when two enabled
    // generic instances share a screen and sit near each other, they
    // greet once in a while. Deterministic local scheduling only —
    // no model calls, no chatter between companions.
    readonly property bool reducedMotion: Appearance.anim.reduced || CompanionStore.reducedMotion
    property var _lastGreet: ({})

    Timer {
        interval: 20000
        repeat: true
        // Generic companions are governed by their own per-instance
        // enabled flag, not by Javi's master switch: turning Javi off
        // must not hide Capi/Bitín (the Control Center switch sits in
        // the Javi pane and reads as Javi-only).
        running: CompanionInstances.enabledGenericIds.length > 1 && CompanionStore.idleAnimEnabled && !CompanionStore.suppressed && !root.reducedMotion && Choreography.spatial
        onTriggered: {
            const actives = CompanionInstances.genericInstances.filter(i => i.enabled);
            for (let a = 0; a < actives.length; a++) {
                for (let b = a + 1; b < actives.length; b++) {
                    const one = actives[a], two = actives[b];
                    if ((one.screenName || "") !== (two.screenName || ""))
                        continue;
                    if (Math.abs(one.posX - two.posX) > 0.18 || Math.abs(one.posY - two.posY) > 0.12)
                        continue;
                    const key = [one.id, two.id].sort().join("+");
                    if (Date.now() - (root._lastGreet[key] || 0) < 600000)
                        continue;
                    const next = Object.assign({}, root._lastGreet);
                    next[key] = Date.now();
                    root._lastGreet = next;
                    CompanionInstances.requestGreet(one.id);
                    CompanionInstances.requestGreet(two.id);
                    return;
                }
            }
        }
    }

    Variants {
        model: CompanionInstances.enabledGenericIds

        Scope {
            id: slot

            required property string modelData

            readonly property var instance: CompanionInstances.instanceById(slot.modelData)
            readonly property var character: slot.instance ? CompanionRegistry.characterByKey(slot.instance.characterId) : null
            readonly property var definition: slot.character ? slot.character.definition : null
            readonly property var habitat: slot.definition ? slot.definition.habitat : null
            readonly property var targetScreen: {
                const wanted = slot.instance ? slot.instance.screenName : "";
                const named = Quickshell.screens.find(s => s.name === wanted);
                if (named)
                    return named;
                const focused = Quickshell.screens.find(s => s.name === Compositor.focusedOutputName);
                return focused || Quickshell.screens[0] || null;
            }

            onTargetScreenChanged: {
                if (!win.dragging)
                    win.placeFromInstance();
                if (!habitatWin.dragging)
                    habitatWin.placeFromInstance();
            }

            PanelWindow {
                id: win

                readonly property int spriteSize: Math.round(128 * (slot.instance ? slot.instance.scale : 1))
                readonly property real canvasRatio: slot.definition ? slot.definition.canvas.height / slot.definition.canvas.width : 1
                readonly property int spriteW: spriteSize
                readonly property int spriteH: Math.max(32, Math.round(spriteSize * canvasRatio))
                readonly property int habitatW: slot.habitat ? Math.round(spriteSize * 1.7 * slot.habitat.defaultScale) : 0
                readonly property int contentW: Math.max(spriteW, bubble.visible ? bubble.implicitWidth : 0)
                readonly property int contentH: spriteH + (bubble.visible ? bubble.implicitHeight + 8 : 0)
                property int px: 0
                property int py: 0
                property bool positioned: false
                property bool dragging: false
                property real dragLastX: 0
                property real dragLastY: 0
                property int dragStartPx: 0
                property int dragStartPy: 0
                property string action: "idle"
                property string bubbleText: ""
                readonly property bool sleeping: CompanionStore.sleepMinutes > 0 && CompanionStore.idleSeconds >= CompanionStore.sleepMinutes * 60

                screen: slot.targetScreen
                visible: !!slot.instance && !!slot.definition && slot.instance.enabled && !CompanionStore.suppressed
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "hornero-companion-instance"
                WlrLayershell.layer: WlrLayer.Bottom
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                anchors.left: true
                anchors.top: true
                margins.left: px
                margins.top: py
                implicitWidth: Math.max(1, contentW)
                implicitHeight: Math.max(1, contentH)
                mask: Region {
                    Region {
                        item: sprite
                    }
                    Region {
                        item: bubble.visible ? bubble : null
                    }
                }

                function placeFromInstance(): void {
                    if (!slot.instance || !slot.targetScreen)
                        return;
                    win.px = Math.max(0, Math.min(slot.targetScreen.width - win.contentW,
                        Math.round(slot.instance.posX * slot.targetScreen.width - win.contentW / 2)));
                    win.py = Math.max(0, Math.min(slot.targetScreen.height - win.contentH,
                        Math.round(slot.instance.posY * slot.targetScreen.height - win.contentH)));
                    win.positioned = true;
                }

                function commitPosition(): void {
                    if (!slot.instance || !slot.targetScreen)
                        return;
                    CompanionInstances.updateInstance(slot.instance.id, {
                        posX: Math.max(0, Math.min(1, (win.px + win.contentW / 2) / Math.max(1, slot.targetScreen.width))),
                        posY: Math.max(0, Math.min(1, (win.py + win.contentH) / Math.max(1, slot.targetScreen.height))),
                        screenName: slot.targetScreen.name
                    });
                }

                function play(nextAction: string, bubble: string): void {
                    if (bubble) {
                        win.bubbleText = bubble;
                        bubbleTimer.restart();
                    }
                    win.action = nextAction;
                    sprite.restart();
                }

                onContentWChanged: if (!dragging)
                    placeFromInstance()
                onContentHChanged: if (!dragging)
                    placeFromInstance()
                Component.onCompleted: placeFromInstance()

                Connections {
                    target: slot.instance ? CompanionInstances : null

                    function onReactionRequested(instanceId: string, animation: string, bubble: string): void {
                        if (instanceId === slot.modelData)
                            win.play(animation, bubble);
                    }
                }

                Connections {
                    target: CompanionInstances

                    function onGreetRequested(instanceId: string): void {
                        if (instanceId === slot.modelData)
                            win.play("greet", "");
                    }
                }

                Timer {
                    id: bubbleTimer

                    interval: 4200
                    onTriggered: win.bubbleText = ""
                }

                Timer {
                    id: idleTimer

                    interval: 18000
                    repeat: true
                    running: win.visible && !win.sleeping && !root.reducedMotion && Choreography.spatial && CompanionStore.idleAnimEnabled
                    onTriggered: {
                        interval = 14000 + Math.floor(Math.random() * 18000);
                        if (win.action !== "idle")
                            return;
                        const candidates = ["blink", "look", "stretch", "greet"].filter(a => {
                            const resolved = sprite.definition;
                            return resolved && sprite.skin && sprite.skin.animations[a];
                        });
                        if (candidates.length)
                            win.play(candidates[Math.floor(Math.random() * candidates.length)], "");
                    }
                }

                Item {
                    id: stage

                    anchors.fill: parent

                    CompanionFramePlayer {
                        id: sprite

                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: win.spriteW
                        height: win.spriteH
                        definition: slot.definition
                        basePath: slot.character ? slot.character.basePath : ""
                        skinId: slot.instance ? slot.instance.skin : "default"
                        action: win.sleeping ? "sleep" : win.action
                        playing: win.visible
                        reducedMotion: root.reducedMotion
                        accessoryIds: slot.instance ? slot.instance.accessories : []
                        mirror: (win.px + win.contentW / 2) > (slot.targetScreen ? slot.targetScreen.width / 2 : 0)
                        Accessible.role: Accessible.Graphic
                        Accessible.name: slot.character ? CompanionRegistry.displayName(slot.character) : ""
                        onFinished: action => {
                            const next = sprite.reel && sprite.reel.next ? sprite.reel.next : "";
                            if (next && next !== action)
                                win.action = next;
                            else if (action !== "idle")
                                win.action = "idle";
                        }
                    }

                    Bubble {
                        id: bubble

                        shown: win.bubbleText !== ""
                        anchors.bottom: sprite.top
                        anchors.bottomMargin: 8
                        anchors.horizontalCenter: sprite.horizontalCenter
                        text: win.bubbleText
                        theme: CompanionStore.bubbleTheme === "auto" ? (Signal.light ? "light" : "dark") : CompanionStore.bubbleTheme
                        flip: (win.px + win.contentW / 2) > (slot.targetScreen ? slot.targetScreen.width / 2 : 0)

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Dismiss companion message")
                            Accessible.description: win.bubbleText
                            onClicked: {
                                bubbleTimer.stop();
                                win.bubbleText = "";
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: sprite
                        acceptedButtons: Qt.LeftButton
                        cursorShape: win.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        onPressed: mouse => {
                            win.dragLastX = mouse.x;
                            win.dragLastY = mouse.y;
                            win.dragStartPx = win.px;
                            win.dragStartPy = win.py;
                            win.dragging = true;
                        }
                        onPositionChanged: mouse => {
                            if (!win.dragging || !slot.targetScreen)
                                return;
                            const dx = Math.round(mouse.x - win.dragLastX);
                            const dy = Math.round(mouse.y - win.dragLastY);
                            win.px = Math.max(0, Math.min(slot.targetScreen.width - win.contentW, win.px + dx));
                            win.py = Math.max(0, Math.min(slot.targetScreen.height - win.contentH, win.py + dy));
                            win.dragLastX = mouse.x;
                            win.dragLastY = mouse.y;
                        }
                        onReleased: mouse => {
                            const moved = Math.abs(win.px - win.dragStartPx) + Math.abs(win.py - win.dragStartPy) > 6;
                            win.dragging = false;
                            win.commitPosition();
                            if (!moved)
                                win.play("greet", "");
                        }
                    }
                }
            }

            // Independent habitat surface: its own bounded window, its
            // own persisted position, dragged separately from the
            // character. Click-through (mask: the habitat image only
            // through its MouseArea-sized window) and purely ambient.
            PanelWindow {
                id: habitatWin

                readonly property int habitatW: slot.habitat ? Math.round(128 * (slot.instance ? slot.instance.scale : 1) * 1.7 * slot.habitat.defaultScale) : 0
                property int px: 0
                property int py: 0
                property bool dragging: false
                property real dragLastX: 0
                property real dragLastY: 0
                property int dragStartPx: 0
                property int dragStartPy: 0

                screen: slot.targetScreen
                visible: win.visible && !!slot.habitat && slot.instance && slot.instance.habitatEnabled
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "hornero-companion-habitat"
                WlrLayershell.layer: WlrLayer.Bottom
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                anchors.left: true
                anchors.top: true
                margins.left: px
                margins.top: py
                implicitWidth: Math.max(1, habitatW)
                implicitHeight: Math.max(1, habitatImg.implicitWidth > 0 ? Math.round(habitatW * habitatImg.implicitHeight / habitatImg.implicitWidth) : habitatW)
                mask: Region {
                    item: habitatImg
                }

                function placeFromInstance(): void {
                    if (!slot.instance || !slot.targetScreen)
                        return;
                    px = Math.max(0, Math.min(slot.targetScreen.width - implicitWidth,
                        Math.round(slot.instance.habitatPosX * slot.targetScreen.width - implicitWidth / 2)));
                    py = Math.max(0, Math.min(slot.targetScreen.height - implicitHeight,
                        Math.round(slot.instance.habitatPosY * slot.targetScreen.height - implicitHeight)));
                }

                Component.onCompleted: placeFromInstance()
                onImplicitWidthChanged: if (!dragging)
                    placeFromInstance()
                onImplicitHeightChanged: if (!dragging)
                    placeFromInstance()

                Image {
                    id: habitatImg

                    anchors.fill: parent
                    asynchronous: true
                    cache: true
                    fillMode: Image.PreserveAspectFit
                    smooth: !(slot.definition?.canvas?.pixelArt === true)
                    source: slot.habitat ? "file://" + slot.character.basePath + "/" + slot.habitat.image : ""
                    Accessible.role: Accessible.Graphic
                    Accessible.name: slot.character ? qsTr("%1 habitat").arg(CompanionRegistry.displayName(slot.character)) : qsTr("Companion habitat")

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        cursorShape: habitatWin.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        onPressed: mouse => {
                            habitatWin.dragLastX = mouse.x;
                            habitatWin.dragLastY = mouse.y;
                            habitatWin.dragStartPx = habitatWin.px;
                            habitatWin.dragStartPy = habitatWin.py;
                            habitatWin.dragging = true;
                        }
                        onPositionChanged: mouse => {
                            if (!habitatWin.dragging || !slot.targetScreen)
                                return;
                            const dx = Math.round(mouse.x - habitatWin.dragLastX);
                            const dy = Math.round(mouse.y - habitatWin.dragLastY);
                            habitatWin.px = Math.max(0, Math.min(slot.targetScreen.width - habitatWin.implicitWidth, habitatWin.px + dx));
                            habitatWin.py = Math.max(0, Math.min(slot.targetScreen.height - habitatWin.implicitHeight, habitatWin.py + dy));
                            habitatWin.dragLastX = mouse.x;
                            habitatWin.dragLastY = mouse.y;
                        }
                        onReleased: {
                            habitatWin.dragging = false;
                            CompanionInstances.updateInstance(slot.instance.id, {
                                habitatPosX: Math.max(0, Math.min(1, (habitatWin.px + habitatWin.implicitWidth / 2) / Math.max(1, slot.targetScreen.width))),
                                habitatPosY: Math.max(0, Math.min(1, (habitatWin.py + habitatWin.implicitHeight) / Math.max(1, slot.targetScreen.height)))
                            });
                        }
                    }
                }
            }
        }
    }
}
