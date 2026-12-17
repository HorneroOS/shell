import qs.config
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import QtQuick

Scope {
    id: root

    required property WlSessionLock lock

    readonly property alias passwd: passwd
    readonly property alias fprint: fprint
    property string lockMessage
    property string state
    property string fprintState
    property string buffer
    property int maxTriesCooldownSec: 0

    signal flashMsg
    signal authenticationSucceeded

    function completeAuthentication(): void {
        root.buffer = "";
        root.state = "";
        root.fprintState = "";
        root.lockMessage = "";
        root.maxTriesCooldownSec = 0;
        errorRetry.stop();
        stateReset.stop();
        maxCooldownTimer.stop();
        fprintStateReset.stop();
        fprint.abort();
        authenticationSucceeded();
    }

    function handleKey(event: KeyEvent): void {
        if (passwd.active || (state === "max" && maxTriesCooldownSec > 0))
            return;

        if (state === "max" && maxTriesCooldownSec <= 0) {
            state = "";
            lockMessage = "";
        }

        if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
            passwd.start();
        } else if (event.key === Qt.Key_Backspace) {
            if (event.modifiers & Qt.ControlModifier) {
                buffer = "";
            } else {
                buffer = buffer.slice(0, -1);
            }
        } else if (event.text.length > 0 && !/[\x00-\x1f\x7f-\x9f]/.test(event.text)) {
            buffer += event.text;
        }
    }

    PamContext {
        id: passwd

        config: "passwd"
        configDirectory: Quickshell.shellDir + "/assets/pam.d"

        onMessageChanged: {
            if (message.startsWith("The account is locked"))
                root.lockMessage = message;
            else if (root.lockMessage && message.endsWith(" left to unlock)"))
                root.lockMessage += "\n" + message;
        }

        onResponseRequiredChanged: {
            if (!responseRequired)
                return;

            respond(root.buffer);
            root.buffer = "";
        }

        onCompleted: res => {
            if (res === PamResult.Success)
                return root.completeAuthentication();

            if (res === PamResult.Error)
                root.state = "error";
            else if (res === PamResult.MaxTries) {
                root.state = "max";
                root.maxTriesCooldownSec = 10;
                maxCooldownTimer.restart();
            } else if (res === PamResult.Failed)
                root.state = "fail";

            root.flashMsg();
            stateReset.restart();
        }
    }

    PamContext {
        id: fprint

        property bool available
        property int tries
        property int errorTries

        function checkAvail(): void {
            if (!available || !Config.lock.enableFprint || !root.lock.secure) {
                abort();
                return;
            }

            tries = 0;
            errorTries = 0;
            start();
        }

        config: "fprint"
        configDirectory: Quickshell.shellDir + "/assets/pam.d"

        onCompleted: res => {
            if (!available)
                return;

            if (res === PamResult.Success)
                return root.completeAuthentication();

            if (res === PamResult.Error) {
                root.fprintState = "error";
                errorTries++;
                if (errorTries < 5) {
                    abort();
                    errorRetry.restart();
                }
            } else if (res === PamResult.MaxTries) {
                // Isn't actually the real max tries as pam only reports completed
                // when max tries is reached.
                tries++;
                if (tries < Config.lock.maxFprintTries) {
                    // Restart if not actually real max tries
                    root.fprintState = "fail";
                    start();
                } else {
                    root.fprintState = "max";
                    abort();
                }
            }

            root.flashMsg();
            fprintStateReset.start();
        }
    }

    Process {
        id: availProc

        command: ["fprintd-list", Quickshell.env("USER")]
        onExited: code => {
            fprint.available = code === 0;
            fprint.checkAvail();
        }
    }

    Timer {
        id: errorRetry

        interval: 800
        onTriggered: {
            if (root.lock.secure)
                fprint.start();
        }
    }

    Timer {
        id: stateReset

        interval: 4000
        onTriggered: {
            if (root.state !== "max")
                root.state = "";
        }
    }

    Timer {
        id: maxCooldownTimer

        interval: 1000
        repeat: true
        onTriggered: {
            if (root.maxTriesCooldownSec > 1) {
                root.maxTriesCooldownSec -= 1;
            } else {
                root.maxTriesCooldownSec = 0;
                stop();
                if (root.state === "max") {
                    root.state = "";
                    root.lockMessage = "";
                }
            }
        }
    }

    Timer {
        id: fprintStateReset

        interval: 4000
        onTriggered: {
            root.fprintState = "";
            fprint.errorTries = 0;
        }
    }

    Connections {
        target: root.lock

        function onSecureChanged(): void {
            if (root.lock.secure) {
                availProc.running = true;
                root.buffer = "";
                root.state = "";
                root.fprintState = "";
                root.lockMessage = "";
                root.maxTriesCooldownSec = 0;
                maxCooldownTimer.stop();
            }
        }
    }

    Connections {
        target: Config.lock

        function onEnableFprintChanged(): void {
            fprint.checkAvail();
        }
    }
}
