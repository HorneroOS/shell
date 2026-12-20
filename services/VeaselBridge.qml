pragma Singleton

import "veaselbridge.js" as Veasel
import Quickshell
import Quickshell.Io
import QtQuick

// Lightweight, loopback-only bridge from Hornero Companion (Javi) to
// Veasel's local runtime at http://127.0.0.1:4097.
//
// Strictly inert unless `active === true` (i.e. Javi or an enabled
// companion instance has `assistantBinding === "veasel"`):
// - Reads ~/.local/share/veasel/api-token (or VEASEL_API_TOKEN) only
//   when active, and never logs or passes the token in process argv.
// - Probes GET /v1/health with graceful offline fallback (zero errors
//   or log spam when Veasel is not running).
// - Streams /v1/events via SSE while reachable and emits status/reaction
//   hints (thinking, working, approval-needed, idle, error).
// - Dispatches quick prompts via POST /v1/sessions + /v1/sessions/:id/messages.
Singleton {
    id: root

    // Bound by CompanionHost: true iff Javi or an enabled companion uses "veasel".
    property bool active: false

    readonly property string baseUrl: Veasel.DEFAULT_BASE_URL
    readonly property string tokenPath: {
        const home = Quickshell.env("HOME") || "";
        return home !== "" ? `${home}/.local/share/veasel/api-token` : "";
    }

    property bool reachable: false
    property string version: ""
    property string statusText: "offline"
    property bool busy: false
    property string activeSessionId: ""
    property string lastReply: ""

    // Private bearer token (kept out of logs and argv).
    property string _token: ""
    property bool _healthInFlight: false

    signal statusChanged(string companionState, string reactionKind, string bubble)
    signal promptCompleted(bool ok, string reply, string error)

    onActiveChanged: {
        if (root.active) {
            root._loadToken();
            root.checkHealth();
        } else {
            root._teardown();
        }
    }

    function _loadToken(): void {
        const envTok = Veasel.sanitizeToken(Quickshell.env("VEASEL_API_TOKEN") || "");
        if (envTok !== "") {
            root._token = envTok;
            return;
        }
        if (root.tokenPath !== "") {
            tokenReader.path = root.tokenPath;
            tokenReader.reload();
        }
    }

    function _teardown(): void {
        healthTimer.stop();
        idleSettleTimer.stop();
        if (sseProc.running)
            sseProc.running = false;
        root.reachable = false;
        root.busy = false;
        root.statusText = "offline";
        root._token = "";
    }

    function checkHealth(): void {
        if (!root.active || root._healthInFlight)
            return;
        if (!Veasel.isLoopbackUrl(root.baseUrl))
            return;
        root._healthInFlight = true;
        const xhr = new XMLHttpRequest();
        xhr.open("GET", `${root.baseUrl}/v1/health`);
        xhr.timeout = 2000;
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            root._healthInFlight = false;
            if (!root.active)
                return;
            if (xhr.status === 200) {
                const parsed = Veasel.parseHealthPayload(xhr.responseText);
                if (parsed.reachable) {
                    const wasOffline = !root.reachable;
                    root.reachable = true;
                    root.version = parsed.version;
                    if (wasOffline)
                        root.statusText = "idle";
                    if (root._token === "")
                        root._loadToken();
                    root._ensureEventStream();
                    return;
                }
            }
            // Graceful offline fallback — zero errors or log spam.
            root.reachable = false;
            root.statusText = "offline";
            if (sseProc.running)
                sseProc.running = false;
        };
        xhr.ontimeout = function() {
            root._healthInFlight = false;
            root.reachable = false;
            root.statusText = "offline";
        };
        try {
            xhr.send();
        } catch (e) {
            root._healthInFlight = false;
            root.reachable = false;
            root.statusText = "offline";
        }
    }

    function _ensureEventStream(): void {
        if (!root.active || !root.reachable || sseProc.running)
            return;
        if (!Veasel.isLoopbackUrl(root.baseUrl))
            return;
        // Pass Authorization header via stdin (`-K -`) so the bearer token
        // never appears in /proc/<pid>/cmdline.
        sseProc.stdinEnabled = true;
        sseProc.command = ["curl", "-sS", "-N", "--no-buffer", "-K", "-", `${root.baseUrl}/v1/events`];
        sseProc.running = true;
    }

    function sendQuickPrompt(prompt: string): bool {
        if (!root.active)
            return false;
        const body = Veasel.buildQuickPromptBody(prompt);
        if (body === "")
            return false;
        if (!root.reachable) {
            root.promptCompleted(false, "", qsTr("Veasel is not running locally on 127.0.0.1:4097."));
            return false;
        }
        if (root.busy)
            return false;
        if (root._token === "")
            root._loadToken();

        root.busy = true;
        root.statusText = "thinking";
        root.statusChanged("thinking", "", "");

        if (root.activeSessionId !== "") {
            root._postMessage(root.activeSessionId, body);
        } else {
            root._createSessionAndPost(body);
        }
        return true;
    }

    function _applyAuthHeader(xhr: var): void {
        xhr.setRequestHeader("Content-Type", "application/json");
        if (root._token !== "")
            xhr.setRequestHeader("Authorization", `Bearer ${root._token}`);
    }

    function _createSessionAndPost(messageBody: string): void {
        if (!Veasel.isLoopbackUrl(root.baseUrl)) {
            root._finishPrompt(false, "", qsTr("Invalid Veasel endpoint."));
            return;
        }
        const xhr = new XMLHttpRequest();
        xhr.open("POST", `${root.baseUrl}/v1/sessions`);
        xhr.timeout = 8000;
        root._applyAuthHeader(xhr);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (!root.active) {
                root.busy = false;
                return;
            }
            if (xhr.status >= 200 && xhr.status < 300) {
                const sid = Veasel.extractSessionId(xhr.responseText);
                if (sid !== "") {
                    root.activeSessionId = sid;
                    root._postMessage(sid, messageBody);
                    return;
                }
            }
            root._finishPrompt(false, "", qsTr("Could not open a Veasel session. Check that Veasel is running."));
        };
        xhr.ontimeout = function() {
            root._finishPrompt(false, "", qsTr("Veasel timed out while creating a session."));
        };
        try {
            xhr.send(JSON.stringify({
                "title": "Javi Quick Prompt"
            }));
        } catch (e) {
            root._finishPrompt(false, "", qsTr("Veasel is unreachable."));
        }
    }

    function _postMessage(sessionId: string, messageBody: string): void {
        if (!Veasel.isLoopbackUrl(root.baseUrl)) {
            root._finishPrompt(false, "", qsTr("Invalid Veasel endpoint."));
            return;
        }
        const xhr = new XMLHttpRequest();
        xhr.open("POST", `${root.baseUrl}/v1/sessions/${sessionId}/messages`);
        xhr.timeout = 120000;
        root._applyAuthHeader(xhr);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (!root.active) {
                root.busy = false;
                return;
            }
            if (xhr.status >= 200 && xhr.status < 300) {
                const reply = Veasel.extractReplyText(xhr.responseText);
                root._finishPrompt(true, reply !== "" ? reply : qsTr("Sent to Veasel."), "");
                return;
            }
            if (xhr.status === 404) {
                // Session vanished; reset so next prompt creates a fresh one.
                root.activeSessionId = "";
            }
            root._finishPrompt(false, "", qsTr("Veasel could not complete that request."));
        };
        xhr.ontimeout = function() {
            root._finishPrompt(false, "", qsTr("Veasel took too long to respond."));
        };
        try {
            xhr.send(messageBody);
        } catch (e) {
            root._finishPrompt(false, "", qsTr("Veasel is unreachable."));
        }
    }

    function _finishPrompt(ok: bool, reply: string, error: string): void {
        root.busy = false;
        if (ok) {
            root.lastReply = reply;
            root.statusText = "idle";
            root.statusChanged("success", "", "");
            idleSettleTimer.restart();
        } else {
            root.statusText = root.reachable ? "idle" : "offline";
            root.statusChanged("warning", "", "");
            idleSettleTimer.restart();
        }
        root.promptCompleted(ok, reply, error);
    }

    FileView {
        id: tokenReader

        blockLoading: false
        onLoaded: {
            if (!root.active)
                return;
            root._token = Veasel.sanitizeToken(tokenReader.text());
            if (root.reachable && !sseProc.running)
                root._ensureEventStream();
        }
        onLoadFailed: {
            // Silent when Veasel has not written api-token yet.
        }
    }

    Timer {
        id: healthTimer

        interval: 15000
        repeat: true
        running: root.active
        onTriggered: root.checkHealth()
    }

    Timer {
        id: idleSettleTimer

        interval: 2600
        repeat: false
        onTriggered: {
            if (root.active && !root.busy)
                root.statusChanged("idle", "", "");
        }
    }

    Process {
        id: sseProc

        onStarted: {
            sseProc.write(Veasel.buildCurlSseConfig(root._token));
            sseProc.stdinEnabled = false;
        }

        stdout: SplitParser {
            onRead: line => {
                if (!root.active)
                    return;
                const ev = Veasel.parseSseLine(line);
                if (!ev)
                    return;
                const mapped = Veasel.mapEventToCompanion(ev);
                if (!mapped)
                    return;
                root.statusText = mapped.status;
                const bubble = mapped.status === "approval-needed"
                    ? qsTr("Veasel needs your approval.")
                    : "";
                root.statusChanged(mapped.companionState, mapped.reactionKind, bubble);
                if (mapped.companionState === "success")
                    idleSettleTimer.restart();
            }
        }

        onExited: {
            // Quiet disconnect: healthTimer will reconnect if Veasel returns.
            if (root.active && !root.busy) {
                root.reachable = false;
                root.statusText = "offline";
            }
        }
    }
}
