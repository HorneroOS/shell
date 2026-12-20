.pragma library

// Pure helpers for the Veasel loopback companion bridge (127.0.0.1:4097).
// No I/O, no timers, no side effects — tested directly under node.

var DEFAULT_BASE_URL = "http://127.0.0.1:4097";
var MAX_PROMPT_CHARS = 4000;
var MAX_REPLY_CHARS = 8000;

function isLoopbackUrl(url) {
    if (typeof url !== "string")
        return false;
    var trimmed = url.trim();
    return /^http:\/\/(127\.0\.0\.1|localhost|\[::1\])(:[0-9]{1,5})?(\/.*)?$/i.test(trimmed);
}

function sanitizeToken(raw) {
    if (typeof raw !== "string")
        return "";
    // Strip newlines / control characters; tokens are single-line bearer strings.
    var cleaned = raw.replace(/[\r\n\x00-\x1f\x7f]/g, "").trim();
    return cleaned.length > 0 && cleaned.length <= 512 ? cleaned : "";
}

function parseHealthPayload(text) {
    if (typeof text !== "string" || text.trim() === "")
        return { reachable: false, version: "", auth: "" };
    try {
        var obj = JSON.parse(text);
        if (!obj || typeof obj !== "object")
            return { reachable: false, version: "", auth: "" };
        var ok = obj.healthy === true || obj.ok === true || obj.status === "ok" || obj.status === "healthy";
        return {
            reachable: ok,
            version: typeof obj.version === "string" ? obj.version.slice(0, 64) : "",
            auth: typeof obj.auth === "string" ? obj.auth.slice(0, 32) : ""
        };
    } catch (e) {
        return { reachable: false, version: "", auth: "" };
    }
}

function parseSseLine(line) {
    if (typeof line !== "string")
        return null;
    var trimmed = line.trim();
    if (trimmed === "" || trimmed.indexOf(":") === 0)
        return null;
    if (trimmed.indexOf("data:") !== 0)
        return null;
    var payload = trimmed.slice(5).trim();
    if (payload === "" || payload === "[DONE]")
        return null;
    try {
        var parsed = JSON.parse(payload);
        return parsed && typeof parsed === "object" ? parsed : null;
    } catch (e) {
        return null;
    }
}

// Map a Veasel SSE event payload into Hornero Companion presentation state.
// Returns null for unmapped / heartbeat events so callers stay quiet.
function mapEventToCompanion(eventObj) {
    if (!eventObj || typeof eventObj !== "object")
        return null;
    var type = typeof eventObj.type === "string" ? eventObj.type.trim().toLowerCase() : "";
    if (type === "")
        return null;

    // Approval / attention needed
    if (type === "session.needs_you"
            || type === "cli_approval.requested"
            || type === "approval.requested"
            || type === "edit.proposed"
            || type === "permission.requested"
            || type.indexOf("approval") >= 0 && type.indexOf("requested") >= 0) {
        return {
            status: "approval-needed",
            companionState: "warning",
            reactionKind: "attention",
            bubble: "Veasel needs your approval."
        };
    }

    // Active tool / execution work
    if (type === "tool.started"
            || type === "tool.running"
            || type === "agent.working"
            || type === "operation.running") {
        return {
            status: "working",
            companionState: "acting",
            reactionKind: "",
            bubble: ""
        };
    }

    // Thinking / turn queued or started
    if (type === "session.turn_started"
            || type === "session.turn_queued"
            || type === "agent.thinking"
            || type === "operation.started") {
        return {
            status: "thinking",
            companionState: "thinking",
            reactionKind: "",
            bubble: ""
        };
    }

    // Completed turn / task done
    if (type === "session.turn_completed"
            || type === "session.turn_resolved"
            || type === "operation.completed") {
        return {
            status: "idle",
            companionState: "success",
            reactionKind: "task.done",
            bubble: ""
        };
    }

    // Explicit idle
    if (type === "session.idle" || type === "agent.idle") {
        return {
            status: "idle",
            companionState: "idle",
            reactionKind: "",
            bubble: ""
        };
    }

    // Failure / governance breaker
    if (type === "session.failed"
            || type === "governance.breaker_tripped"
            || type === "operation.failed") {
        return {
            status: "error",
            companionState: "error",
            reactionKind: "build.failed",
            bubble: ""
        };
    }

    return null;
}

function buildQuickPromptBody(prompt) {
    if (typeof prompt !== "string")
        return "";
    var trimmed = prompt.trim();
    if (trimmed === "")
        return "";
    return JSON.stringify({
        content: trimmed.slice(0, MAX_PROMPT_CHARS)
    });
}

function extractSessionId(text) {
    if (typeof text !== "string" || text.trim() === "")
        return "";
    try {
        var obj = JSON.parse(text);
        if (obj && typeof obj.id === "string" && /^[a-zA-Z0-9._-]{1,128}$/.test(obj.id))
            return obj.id;
    } catch (e) {
    }
    return "";
}

function extractReplyText(text) {
    if (typeof text !== "string" || text.trim() === "")
        return "";
    try {
        var obj = JSON.parse(text);
        if (!obj || typeof obj !== "object")
            return "";
        if (Array.isArray(obj.messages)) {
            for (var i = obj.messages.length - 1; i >= 0; i--) {
                var msg = obj.messages[i];
                if (msg && msg.role === "assistant" && typeof msg.content === "string" && msg.content.trim() !== "")
                    return msg.content.trim().slice(0, MAX_REPLY_CHARS);
            }
        }
        if (typeof obj.reply === "string" && obj.reply.trim() !== "")
            return obj.reply.trim().slice(0, MAX_REPLY_CHARS);
        if (typeof obj.content === "string" && obj.content.trim() !== "")
            return obj.content.trim().slice(0, MAX_REPLY_CHARS);
    } catch (e) {
    }
    return "";
}

function buildCurlSseConfig(token) {
    var lines = [
        "header = \"Accept: text/event-stream\""
    ];
    var clean = sanitizeToken(token);
    if (clean !== "")
        lines.push("header = \"Authorization: Bearer " + clean + "\"");
    return lines.join("\n") + "\n";
}
