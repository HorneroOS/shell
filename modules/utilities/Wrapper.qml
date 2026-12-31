pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.config
import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

Item {
    id: root

    required property var visibilities
    required property Item sidebar
    required property Item popouts

    readonly property string stateDir: `${Paths.state}/utilities`
    readonly property string statePath: `${stateDir}/quickactions.json`
    property bool _stateLoaded: false
    property bool _persistDirty: false

    signal interacted()

    readonly property PersistentProperties props: PersistentProperties {
        property bool recordingListExpanded: false
        property string recordingConfirmDelete
        property string recordingMode

        // QCK-01 Quick-Actions deck state (persisted to quickactions.json).
        property bool pinned: false
        property bool collapsed: false
        property string activeTab: "controls"

        // Timed Caffeine state (minutes === 0 means infinity).
        property int caffeineMinutes: 0
        property int caffeineRemaining: 0

        // Quick Countdown Timer state (0% idle CPU when timerRunning is false).
        property int timerMinutes: 5
        property int timerRemaining: 300
        property bool timerRunning: false

        reloadableId: "utilities"
    }

    readonly property bool shouldBeActive: (visibilities.sidebar || ((visibilities.utilities || props.pinned) && Config.utilities.enabled && !(visibilities.session && Config.session.enabled))) && !Compositor.hasFullscreenOnFocusedOutput() && !(props.pinned && Experience.gaming)

    function _validTab(tab: string): string {
        return (tab === "controls" || tab === "tools" || tab === "window") ? tab : "controls";
    }

    function setPinned(value: bool): void {
        const next = Boolean(value);
        if (props.pinned === next)
            return;
        props.pinned = next;
        root.interacted();
        _schedulePersist();
    }

    function setCollapsed(value: bool): void {
        const next = Boolean(value);
        if (props.collapsed === next)
            return;
        props.collapsed = next;
        root.interacted();
        _schedulePersist();
    }

    function setActiveTab(tab: string): void {
        const next = _validTab(tab);
        if (props.activeTab === next)
            return;
        props.activeTab = next;
        root.interacted();
        _schedulePersist();
    }

    function _schedulePersist(): void {
        if (!root._stateLoaded)
            return;
        root._persistDirty = true;
        persistTimer.restart();
    }

    function _persistNow(): void {
        if (!root._persistDirty || persistProc.running)
            return;
        root._persistDirty = false;
        persistProc.begin(JSON.stringify({
            pinned: root.props.pinned,
            collapsed: root.props.collapsed,
            activeTab: root._validTab(root.props.activeTab)
        }, null, 2));
    }

    // Plain snapshot of the content height: PropertyChanges binds to this
    // instead of chasing content.implicitHeight directly (dashboard/launcher pattern),
    // preventing an implicitHeight <-> Loader.active <-> root.visible binding loop.
    property real contentHeight: 0

    readonly property bool _sharesSidebarEdge: (Config.utilities.align === "left") === (Config.sidebar.edge === "left")

    visible: height > 0
    implicitHeight: 0
    implicitWidth: (sidebar.visible && root._sharesSidebarEdge) ? sidebar.width : Config.utilities.sizes.width

    onContentHeightChanged: {
        if (state === "visible")
            implicitHeight = Qt.binding(() => root.contentHeight + Appearance.padding.large * 2);
    }

    onStateChanged: {
        if (state === "visible" && timer.running) {
            timer.triggered();
            timer.stop();
        }
    }

    states: State {
        name: "visible"
        when: root.shouldBeActive

        PropertyChanges {
            root.implicitHeight: root.contentHeight + Appearance.padding.large * 2
        }
    }

    transitions: [
        Transition {
            from: ""
            to: "visible"

            Anim {
                target: root
                property: "implicitHeight"
                duration: Appearance.anim.durations.settle
                easing.bezierCurve: Appearance.anim.curves.settle
            }
        },
        Transition {
            from: "visible"
            to: ""

            Anim {
                target: root
                property: "implicitHeight"
                easing.bezierCurve: Appearance.anim.curves.standard
            }
        }
    ]

    Timer {
        id: timer

        running: true
        interval: Appearance.anim.durations.scan
        onTriggered: {
            content.active = Qt.binding(() => root.shouldBeActive || root.visible);
            content.visible = true;
        }
    }

    // Runs ONLY while timed caffeine is active (0% idle CPU otherwise).
    Timer {
        id: caffeineTimer

        interval: 1000
        repeat: true
        running: IdleInhibitor.enabled && root.props.caffeineMinutes > 0 && root.props.caffeineRemaining > 0
        onTriggered: {
            if (root.props.caffeineRemaining > 1) {
                root.props.caffeineRemaining -= 1;
            } else {
                root.props.caffeineRemaining = 0;
                root.props.caffeineMinutes = 0;
                IdleInhibitor.enabled = false;
                Toaster.toast(qsTr("Keep awake ended"), qsTr("Timed caffeine expired; normal power management restored."), "coffee", Toast.Info);
            }
        }
    }

    // Runs ONLY while countdown timer is active (0% idle CPU otherwise).
    Timer {
        id: quickTimer

        interval: 1000
        repeat: true
        running: root.props.timerRunning && root.props.timerRemaining > 0
        onTriggered: {
            if (root.props.timerRemaining > 1) {
                root.props.timerRemaining -= 1;
            } else {
                root.props.timerRemaining = 0;
                root.props.timerRunning = false;
                Toaster.toast(qsTr("Timer finished"), qsTr("%1 minute timer completed.").arg(root.props.timerMinutes), "clock", Toast.Success);
            }
        }
    }

    FileView {
        id: stateFile

        // Optional state file: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.statePath
        watchChanges: false
        onLoaded: {
            root._stateLoaded = true;
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object") {
                    if (typeof parsed.pinned === "boolean")
                        root.props.pinned = parsed.pinned;
                    if (typeof parsed.collapsed === "boolean")
                        root.props.collapsed = parsed.collapsed;
                    if (typeof parsed.activeTab === "string")
                        root.props.activeTab = root._validTab(parsed.activeTab);
                }
            } catch (e) {
                console.warn(`[utilities] ignoring invalid ${root.statePath}: ${e}`);
            }
        }
        onLoadFailed: err => {
            root._stateLoaded = true;
            if (err !== FileViewError.FileNotFound)
                console.warn(`[utilities] could not read ${root.statePath}: ${FileViewError.toString(err)}`);
        }
    }

    Timer {
        id: persistTimer

        interval: 200
        repeat: false
        onTriggered: root._persistNow()
    }

    Process {
        id: persistProc

        property string sending: ""

        function begin(jsonText: string): void {
            persistProc.sending = jsonText;
            persistProc.command = [
                "sh", "-c",
                'mkdir -p "$1" && tmp="$(mktemp "$1/.quickactions.XXXXXX")" && cat > "$tmp" && mv -f "$tmp" "$2"',
                "--",
                root.stateDir,
                root.statePath
            ];
            persistProc.stdinEnabled = true;
            persistProc.running = true;
        }

        running: false
        stdinEnabled: true
        onStarted: {
            persistProc.write(persistProc.sending);
            persistProc.sending = "";
            persistProc.stdinEnabled = false;
        }
        onRunningChanged: {
            if (!persistProc.running && root._persistDirty)
                persistTimer.restart();
        }
    }

    Loader {
        id: content

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Appearance.padding.large

        visible: false
        active: true

        sourceComponent: Content {
            implicitWidth: root.implicitWidth - Appearance.padding.large * 2
            wrapper: root
            props: root.props
            visibilities: root.visibilities
            popouts: root.popouts

            Component.onCompleted: root.contentHeight = Qt.binding(() => implicitHeight)
        }
    }
}
