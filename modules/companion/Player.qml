pragma ComponentBehavior: Bound

import QtQuick

// Reusable frame player: exactly one Timer core advances the frame
// list. Single-frame (or empty) animations never run the timer, so an
// idling companion costs nothing. Emits finished() when a non-looping
// animation plays through; looping animations run until paused,
// stopped, or given new frames.
Item {
    id: root

    // Full file paths (or qrc/source URLs) of the current animation.
    property list<string> frames: []
    // Optional per-frame durations (ms); missing entries use frameMs.
    property list<int> durations: []
    // Shown when frames is empty; never blank.
    property string fallbackFrame: ""
    property int frameMs: 900
    property bool loop: true
    property bool playing: true
    property bool paused: false
    // Reduced motion: hold frame 0 of every reel, never advance.
    property bool holdStill: false
    property int currentIndex: 0
    property bool _oneShotDone: false
    property int _reelSeq: 0

    signal finished()

    readonly property bool advancing: root.playing && !root.paused && !root.holdStill && !root._oneShotDone && root.frames.length > 1
    readonly property string currentFrame: root.frames.length > 0 ? root.frames[root.holdStill ? 0 : Math.min(root.currentIndex, root.frames.length - 1)] : root.fallbackFrame
    readonly property string nextFrame: root.frames.length > 1 ? root.frames[(root.currentIndex + 1) % root.frames.length] : root.currentFrame
    readonly property int currentMs: {
        const d = root.durations[Math.min(root.currentIndex, root.frames.length - 1)];
        return (typeof d === "number" && d >= 80) ? d : root.frameMs;
    }

    function _scheduleStaticCompletion(): void {
        if (root.playing && !root.paused && !root._oneShotDone && !root.loop
            && (root.holdStill || root.frames.length <= 1)) {
            const seq = root._reelSeq;
            Qt.callLater(function() {
                if (seq === root._reelSeq && root.playing && !root.paused && !root._oneShotDone
                    && !root.loop && (root.holdStill || root.frames.length <= 1)) {
                    root._oneShotDone = true;
                    root.finished();
                }
            });
        }
    }

    function restart(): void {
        root._reelSeq += 1;
        root._oneShotDone = false;
        root.currentIndex = 0;
    }

    // Swap animation reels (resets to the first frame). Called by the
    // host whenever skin or animation changes. durations is optional.
    function setReel(frames: list<string>, frameMs: int, loop: bool, durations: list<int>): void {
        root._reelSeq += 1;
        root.frames = frames;
        root.frameMs = (frameMs ?? 0) > 0 ? frameMs : 900;
        root.loop = loop ?? true;
        root.durations = durations ?? [];
        root.restart();
        // Single-frame (or empty) non-looping reels, and any non-looping reel
        // held still under Reduced Motion, never run the timer, so finished()
        // would never fire and a one-shot override would stick forever.
        root._scheduleStaticCompletion();
    }

    Timer {
        id: advanceTimer

        interval: root.currentMs
        repeat: true
        running: root.advancing
        triggeredOnStart: false

        onTriggered: {
            if (root.currentIndex >= root.frames.length - 1) {
                if (root.loop) {
                    root.currentIndex = 0;
                } else {
                    root._oneShotDone = true;
                    root.finished();
                }
            } else {
                root.currentIndex = root.currentIndex + 1;
            }
        }
    }

    onHoldStillChanged: {
        root._reelSeq += 1;
        if (root.holdStill) {
            root.currentIndex = 0;
            root._scheduleStaticCompletion();
        }
    }

    onPlayingChanged: {
        root._reelSeq += 1;
        if (root.playing)
            root._scheduleStaticCompletion();
    }

    onPausedChanged: {
        root._reelSeq += 1;
        if (!root.paused)
            root._scheduleStaticCompletion();
    }

    onFramesChanged: {
        root._oneShotDone = false;
        if (root.currentIndex >= root.frames.length)
            root.currentIndex = 0;
    }

    Component.onCompleted: _scheduleStaticCompletion()
}
