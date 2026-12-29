"""Tests for Veasel Featured App surfaces (AppsWindow + Welcome) and
Javi Companion's `assistantBinding: "veasel"` loopback bridge.
"""
import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = pytest.mark.skipif(shutil.which("node") is None, reason="node not installed")
VEASEL_JS = ROOT / "services" / "veaselbridge.js"


def run_js(body: str):
    src = VEASEL_JS.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    out = subprocess.run(
        ["node", "-e", src + "\n" + body],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert out.returncode == 0, out.stderr
    return json.loads(out.stdout)


# ── 1. Hornero Apps Featured Spotlight ───────────────────────────────────────

def test_apps_window_ai_showcase_uses_canonical_veasel_ids():
    src = (ROOT / "modules" / "apps" / "AppsWindow.qml").read_text(encoding="utf-8")
    m = re.search(r"aiShowcaseIds\s*:\s*\[([^\]]+)\]", src)
    assert m, "AppsWindow.qml must define aiShowcaseIds"
    ids = re.findall(r'"([^"]+)"', m.group(1))
    assert "veasel-desktop" in ids
    assert "veasel-code" in ids
    assert "veasel" not in ids, "broken legacy 'veasel' id must be replaced"
    assert "FeaturedProjectsSpotlight {" in src, "FeaturedProjectsSpotlight must appear in Discover view"
    assert "VeaselSpotlightCard {" in src, "VeaselSpotlightCard must appear in AI view"


def test_veasel_spotlight_card_actions_and_badges():
    src = (ROOT / "modules" / "apps" / "VeaselSpotlightCard.qml").read_text(encoding="utf-8")
    for token in (
        'AppsStore.appById("veasel-desktop")',
        'AppsStore.appById("veasel-code")',
        "AppsStore.launchApp(",
        "AppsStore.installApp(",
        "Featured on HorneroOS",
        "V-native",
        "Local-first",
        "MIT",
        "Zero telemetry",
    ):
        assert token in src, f"missing {token!r} in VeaselSpotlightCard.qml"
    assert "execDetached" not in src
    assert "Process" not in src


# ── 2. Signal Flight Welcome Opt-in Card ─────────────────────────────────────

def test_welcome_workstation_has_opt_in_veasel_card():
    scene = (ROOT / "modules" / "welcome" / "scenes" / "WorkstationScene.qml").read_text(encoding="utf-8")
    assert "property bool veaselOptIn: false" in scene, "Veasel card must default to opt-in (false)"
    assert "FEATURED: VEASEL CODE" in scene
    assert "veasel-desktop-bin" in scene and "veasel-code-bin" in scene
    assert "Actions.installVeaselSuite()" in scene
    assert 'Actions.openApps("veasel-desktop")' in scene

    actions = (ROOT / "modules" / "welcome" / "Actions.qml").read_text(encoding="utf-8")
    assert 'AppsStore.queueAdd(["veasel-desktop", "veasel-code"])' in actions


# ── 3. Veasel Loopback Bridge Pure-JS Contract ───────────────────────────────

@NODE
def test_veasel_loopback_url_validation():
    res = run_js("""
        console.log(JSON.stringify({
            ok1: isLoopbackUrl("http://127.0.0.1:4097"),
            ok2: isLoopbackUrl("http://localhost:4097/v1/health"),
            ok3: isLoopbackUrl("http://[::1]:4097"),
            bad1: isLoopbackUrl("https://example.com/v1/health"),
            bad2: isLoopbackUrl("http://192.168.1.10:4097"),
            bad3: isLoopbackUrl("http://0.0.0.0:4097"),
            bad4: isLoopbackUrl("")
        }));
    """)
    assert res == {
        "ok1": True,
        "ok2": True,
        "ok3": True,
        "bad1": False,
        "bad2": False,
        "bad3": False,
        "bad4": False,
    }


@NODE
def test_veasel_health_and_token_parsing():
    res = run_js("""
        console.log(JSON.stringify({
            tok: sanitizeToken("  abc-123\\r\\n"),
            tokEmpty: sanitizeToken("   \\n"),
            hOk: parseHealthPayload('{"healthy":true,"version":"0.118.1","auth":"bearer"}'),
            hBad: parseHealthPayload("not json"),
            hDown: parseHealthPayload('{"healthy":false}')
        }));
    """)
    assert res["tok"] == "abc-123"
    assert res["tokEmpty"] == ""
    assert res["hOk"] == {"reachable": True, "version": "0.118.1", "auth": "bearer"}
    assert res["hBad"]["reachable"] is False
    assert res["hDown"]["reachable"] is False


@NODE
def test_veasel_sse_event_to_companion_mapping():
    res = run_js("""
        console.log(JSON.stringify({
            thinking: mapEventToCompanion(parseSseLine('data: {"type":"session.turn_started"}')),
            working: mapEventToCompanion(parseSseLine('data: {"type":"tool.running"}')),
            approval: mapEventToCompanion(parseSseLine('data: {"type":"session.needs_you"}')),
            cliApproval: mapEventToCompanion(parseSseLine('data: {"type":"cli_approval.requested"}')),
            done: mapEventToCompanion(parseSseLine('data: {"type":"session.turn_completed"}')),
            idle: mapEventToCompanion(parseSseLine('data: {"type":"session.idle"}')),
            err: mapEventToCompanion(parseSseLine('data: {"type":"session.failed"}')),
            heartbeat: parseSseLine(': keepalive'),
            doneSentinel: parseSseLine('data: [DONE]'),
            unknown: mapEventToCompanion({type: 'session.renamed'})
        }));
    """)
    assert res["thinking"]["companionState"] == "thinking"
    assert res["working"]["companionState"] == "acting"
    assert res["approval"]["companionState"] == "warning"
    assert res["approval"]["reactionKind"] == "attention"
    assert res["cliApproval"]["status"] == "approval-needed"
    assert res["done"]["companionState"] == "success"
    assert res["done"]["reactionKind"] == "task.done"
    assert res["idle"]["companionState"] == "idle"
    assert res["err"]["companionState"] == "error"
    assert res["heartbeat"] is None
    assert res["doneSentinel"] is None
    assert res["unknown"] is None


@NODE
def test_veasel_prompt_and_reply_helpers():
    res = run_js("""
        console.log(JSON.stringify({
            body: buildQuickPromptBody("  hello javi  "),
            emptyBody: buildQuickPromptBody("   "),
            sid: extractSessionId('{"id":"sess_42"}'),
            badSid: extractSessionId('{"id":"../evil"}'),
            replyArr: extractReplyText('{"messages":[{"role":"user","content":"hi"},{"role":"assistant","content":"hola!"}]}'),
            replyDirect: extractReplyText('{"reply":"done"}'),
            cfg: buildCurlSseConfig("secret-tok")
        }));
    """)
    assert json.loads(res["body"]) == {"content": "hello javi"}
    assert res["emptyBody"] == ""
    assert res["sid"] == "sess_42"
    assert res["badSid"] == ""
    assert res["replyArr"] == "hola!"
    assert res["replyDirect"] == "done"
    assert 'Authorization: Bearer secret-tok' in res["cfg"]
    assert 'Accept: text/event-stream' in res["cfg"]


# ── 4. Companion QML Wiring & Security Contracts ─────────────────────────────

def test_veasel_bridge_qml_is_inert_and_keeps_token_off_argv():
    qml = (ROOT / "services" / "VeaselBridge.qml").read_text(encoding="utf-8")
    assert "property bool active: false" in qml
    assert 'Quickshell.env("VEASEL_API_TOKEN")' in qml
    assert "/.local/share/veasel/api-token" in qml
    assert "/v1/health" in qml
    assert '["curl", "-sS", "-N", "--no-buffer", "-K", "-", `${root.baseUrl}/v1/events`]' in qml
    assert "sseProc.write(Veasel.buildCurlSseConfig(root._token))" in qml
    assert "console.log" not in qml
    assert "console.warn" not in qml


def test_companion_wiring_for_veasel_binding():
    store = (ROOT / "modules" / "companion" / "CompanionStore.qml").read_text(encoding="utf-8")
    assert 'property string assistantBinding: "hermes"' in store
    assert "function setAssistantBinding(" in store
    assert '["none", "hermes", "veasel"]' in store

    registry = (ROOT / "modules" / "companion" / "CompanionRegistry.qml").read_text(encoding="utf-8")
    assert '"assistantCompatibility": ["none", "hermes", "veasel"]' in registry

    host = (ROOT / "modules" / "companion" / "CompanionHost.qml").read_text(encoding="utf-8")
    assert "target: VeaselBridge" in host
    assert 'CompanionStore.assistantBinding === "veasel"' in host

    bridge = (ROOT / "services" / "AssistantBridge.qml").read_text(encoding="utf-8")
    assert 'CompanionStore.assistantBinding === "veasel"' in bridge
    assert "VeaselBridge.sendQuickPrompt(prompt)" in bridge

    collection = (ROOT / "modules" / "controlcenter" / "companion" / "CompanionCollectionSection.qml").read_text(encoding="utf-8")
    assert 'instanceCard.modelData.assistantBinding === "veasel"' in collection
    assert "VeaselBridge.reachable" in collection

    pane = (ROOT / "modules" / "controlcenter" / "companion" / "CompanionPane.qml").read_text(encoding="utf-8")
    assert 'CompanionStore.setAssistantBinding(id)' in pane
    assert '"id": "veasel"' in pane
