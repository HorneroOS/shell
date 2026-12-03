pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.config
import Hornero
import Quickshell
import QtQuick

Item {
    id: root

    readonly property int spacing: Appearance.spacing.small
    property bool flag

    visible: height > 0
    implicitWidth: Config.utilities.sizes.toastWidth - Appearance.padding.normal * 2
    implicitHeight: {
        let h = -spacing;
        for (let i = 0; i < repeater.count; i++) {
            const item = repeater.itemAt(i) as ToastWrapper;
            if (item && !item.modelData.closed && !item.previewHidden)
                h += item.implicitHeight + spacing;
        }
        return Math.max(0, h);
    }

    Repeater {
        id: repeater

        model: ScriptModel {
            values: {
                const toasts = [];
                let count = 0;
                for (const toast of Toaster.toasts) {
                    toasts.push(toast);
                    if (!toast.closed) {
                        count++;
                        if (count > Config.utilities.maxToasts)
                            break;
                    }
                }
                return toasts;
            }
            onValuesChanged: root.flagChanged()
        }

        ToastWrapper {}
    }

    component ToastWrapper: MouseArea {
        id: toast

        required property int index
        required property Toast modelData

        readonly property bool previewHidden: {
            let extraHidden = 0;
            for (let i = 0; i < index; i++)
                if (Toaster.toasts[i].closed)
                    extraHidden++;
            return index >= Config.utilities.maxToasts + extraHidden;
        }

        onPreviewHiddenChanged: {
            if (initAnim.running && previewHidden)
                initAnim.stop();
        }

        opacity: modelData.closed || previewHidden ? 0 : 1
        scale: (modelData.closed || previewHidden) && Choreography.morph ? 0.7 : 1

        anchors.bottomMargin: {
            root.flag; // Force update
            let y = 0;
            for (let i = 0; i < index; i++) {
                const item = repeater.itemAt(i) as ToastWrapper;
                if (item && !item.modelData.closed && !item.previewHidden)
                    y += item.implicitHeight + root.spacing;
            }
            return y;
        }

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        implicitHeight: toastInner.implicitHeight

        // D6: right-click is ignored, mirroring Notification.qml —
        // toasts dismiss on left/middle only, never on right.
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton

        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Dismiss notification: %1").arg(modelData.title)

        onClicked: modelData.close()

        Component.onCompleted: modelData.lock(this)

        ParallelAnimation {
            id: initAnim

            Component.onCompleted: running = !toast.previewHidden

            FadeAnim {
                target: toast
                from: 0
                to: 1
            }
            Anim {
                target: toast
                property: "scale"
                from: Choreography.morph ? 0.7 : 1
                to: 1
                duration: Choreography.morph ? Choreography.settle : 0
                easing.bezierCurve: Choreography.curves.settle
            }
        }

        ParallelAnimation {
            running: toast.modelData.closed
            onStarted: toast.anchors.bottomMargin = toast.anchors.bottomMargin
            onFinished: toast.modelData.unlock(toast)

            FadeAnim {
                target: toast
                leaving: true
                to: 0
            }
            Anim {
                target: toast
                property: "scale"
                to: Choreography.morph ? 0.7 : 1
                duration: Choreography.morph ? Choreography.quick : 0
                easing.bezierCurve: Choreography.curves.exit
            }
        }

        ToastItem {
            id: toastInner

            modelData: toast.modelData
        }

        Behavior on opacity {
            FadeAnim {}
        }

        Behavior on scale {
            enabled: Choreography.morph
            MotionAnim {
                kind: "standard"
            }
        }

        Behavior on anchors.bottomMargin {
            enabled: Choreography.animated
            MotionAnim {
                kind: "settle"
            }
        }
    }
}
