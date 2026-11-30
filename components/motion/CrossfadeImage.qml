pragma ComponentBehavior: Bound

import QtQuick

// Double-buffered asynchronous image crossfade: preloads the incoming image
// before fading over the previous frame, then releases the outgoing buffer.
Item {
    id: root

    property url source: ""
    property size sourceSize: Qt.size(0, 0)
    property int fillMode: Image.PreserveAspectCrop
    property int duration: Choreography.animated ? Choreography.brief : Choreography.fade
    property bool smooth: true
    property bool cache: true

    readonly property int status: root._useA ? slotA.status : slotB.status

    property bool _useA: true
    property url _pendingUrl: ""

    function _loadInto(incoming: Image, outgoing: Image, url: url): void {
        fadeAnim.stop();
        if (!url || String(url) === "") {
            root._pendingUrl = "";
            slotA.source = "";
            slotB.source = "";
            slotA.opacity = 0;
            slotB.opacity = 0;
            return;
        }
        root._pendingUrl = url;
        incoming.opacity = 0;
        incoming.z = 1;
        outgoing.z = 0;
        if (outgoing.source && String(outgoing.source) !== "")
            outgoing.opacity = 1;
        incoming.source = "";
        incoming.source = url;
        if (incoming.status === Image.Ready)
            root._beginFade(incoming, outgoing);
    }

    function _beginFade(incoming: Image, outgoing: Image): void {
        if (incoming.source !== root._pendingUrl)
            return;
        root._useA = (incoming === slotA);
        if (root.duration <= 0) {
            incoming.opacity = 1;
            outgoing.opacity = 0;
            outgoing.source = "";
            return;
        }
        fadeAnim.target = incoming;
        fadeAnim.from = 0;
        fadeAnim.to = 1;
        fadeAnim.start();
    }

    onSourceChanged: {
        const incoming = root._useA ? slotB : slotA;
        const outgoing = root._useA ? slotA : slotB;
        root._loadInto(incoming, outgoing, root.source);
    }

    NumberAnimation {
        id: fadeAnim

        property: "opacity"
        duration: Math.max(0, root.duration)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Choreography.curves.enter
        onFinished: {
            const outgoing = root._useA ? slotB : slotA;
            if (outgoing !== fadeAnim.target) {
                outgoing.opacity = 0;
                outgoing.source = "";
            }
        }
    }

    Image {
        id: slotA

        anchors.fill: parent
        asynchronous: true
        fillMode: root.fillMode
        sourceSize: root.sourceSize
        smooth: root.smooth
        cache: root.cache
        opacity: 0
        onStatusChanged: {
            if (status === Image.Ready && source === root._pendingUrl && !root._useA)
                root._beginFade(slotA, slotB);
            else if (status === Image.Error && source === root._pendingUrl && !root._useA)
                source = "";
        }
    }

    Image {
        id: slotB

        anchors.fill: parent
        asynchronous: true
        fillMode: root.fillMode
        sourceSize: root.sourceSize
        smooth: root.smooth
        cache: root.cache
        opacity: 0
        onStatusChanged: {
            if (status === Image.Ready && source === root._pendingUrl && root._useA)
                root._beginFade(slotB, slotA);
            else if (status === Image.Error && source === root._pendingUrl && root._useA)
                source = "";
        }
    }
}
