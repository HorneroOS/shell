pragma Singleton

import qs.services as Services
import QtQuick

// Audio state from the shell's PipeWire service (provider domain
// "audio", event-driven). Volume/mute controls are user-initiated only:
// call them from an interaction handler, never on load.
//
// `spectrum` is the shared visualiser analysis of the default output
// (provider domain "spectrum"): one value per band, 0–1, real PipeWire
// data. It runs only while some surface holds a "spectrum" lease, and is
// all zeros when nothing is playing.
QtObject {
    function _mapNodes(nodes: var): var {
        if (!nodes)
            return [];
        const out = [];
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i];
            if (!n)
                continue;
            out.push({
                "id": n.id,
                "name": n.description || n.nickname || n.name || ""
            });
        }
        return out;
    }

    function _findNode(nodes: var, nodeId: int): var {
        if (!nodes)
            return null;
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i];
            if (n && n.id === nodeId)
                return n;
        }
        return null;
    }

    readonly property real volume: Services.Audio.volume
    readonly property bool muted: Services.Audio.muted
    readonly property real sourceVolume: Services.Audio.sourceVolume
    readonly property bool sourceMuted: Services.Audio.sourceMuted
    readonly property bool hasSink: Services.Audio.sink !== null && Services.Audio.sink !== undefined
    readonly property bool hasSource: Services.Audio.source !== null && Services.Audio.source !== undefined
    readonly property string outputName: Services.Audio.sink?.description || Services.Audio.sink?.name || ""
    readonly property string inputName: Services.Audio.source?.description || Services.Audio.source?.name || ""
    readonly property var sinks: _mapNodes(Services.Audio.sinks)
    readonly property var sources: _mapNodes(Services.Audio.sources)
    readonly property int defaultSinkId: Services.Audio.sink?.id ?? -1
    readonly property int defaultSourceId: Services.Audio.source?.id ?? -1
    // Application playback/record streams currently known to PipeWire.
    readonly property int streamCount: Services.Audio.streams.length
    readonly property var spectrum: Services.Audio.cava.values

    function setVolume(v: real): void {
        Services.Audio.setVolume(v);
    }

    function incrementVolume(): void {
        Services.Audio.incrementVolume(0);
    }

    function decrementVolume(): void {
        Services.Audio.decrementVolume(0);
    }

    function setSourceVolume(v: real): void {
        Services.Audio.setSourceVolume(v);
    }

    function incrementSourceVolume(): void {
        Services.Audio.incrementSourceVolume(0);
    }

    function decrementSourceVolume(): void {
        Services.Audio.decrementSourceVolume(0);
    }

    function setOutputDevice(nodeId: int): bool {
        const node = _findNode(Services.Audio.sinks, nodeId);
        if (!node)
            return false;
        Services.Audio.setAudioSink(node);
        return true;
    }

    function setInputDevice(nodeId: int): bool {
        const node = _findNode(Services.Audio.sources, nodeId);
        if (!node)
            return false;
        Services.Audio.setAudioSource(node);
        return true;
    }

    function toggleMute(): void {
        if (Services.Audio.sink && Services.Audio.sink.audio)
            Services.Audio.sink.audio.muted = !Services.Audio.muted;
    }

    function toggleSourceMute(): void {
        if (Services.Audio.source && Services.Audio.source.audio)
            Services.Audio.source.audio.muted = !Services.Audio.sourceMuted;
    }
}
