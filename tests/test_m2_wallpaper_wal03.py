"""M2.1 tests: Carousel, Shaders, Transition Hardening, WAL-03 & DiscoverService."""

import json
import re
import shutil
import subprocess
import zlib
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _parse_frag_interface(frag_text: str) -> tuple[list[str], list[str]]:
    ubo_match = re.search(
        r"layout\s*\([^)]*\)\s*uniform\s+\w+\s*\{(?P<body>[^}]+)\}",
        frag_text,
        re.S,
    )
    assert ubo_match, "Expected std140 uniform block in fragment shader"
    uniforms: list[str] = []
    for line in ubo_match.group("body").splitlines():
        stmt = line.split("//", 1)[0].strip().rstrip(";")
        if not stmt:
            continue
        name = stmt.split()[-1]
        if not name.startswith("qt_"):
            uniforms.append(name)

    samplers = re.findall(
        r"layout\s*\([^)]*\)\s*uniform\s+sampler2D\s+(\w+)\s*;",
        frag_text,
    )
    return uniforms, samplers


def _extract_js_function(qml_text: str, fn_name: str) -> str:
    m = re.search(rf"function\s+{re.escape(fn_name)}\s*\((?P<args>[^)]*)\)\s*:\s*\w+\s*\{{", qml_text)
    assert m, f"Missing function {fn_name}"
    start = m.end() - 1
    depth = 0
    idx = start
    while idx < len(qml_text):
        ch = qml_text[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                body = qml_text[start : idx + 1]
                # Strip TypeScript-style param annotations (`foo: string` -> `foo`) for Node execution.
                raw_args = m.group("args")
                clean_args = ", ".join(
                    a.split(":", 1)[0].strip() for a in raw_args.split(",") if a.strip()
                )
                return f"function {fn_name}({clean_args}) {body}"
        idx += 1
    raise AssertionError(f"Unclosed brace for {fn_name}")


@pytest.mark.parametrize(
    ("frag_rel", "qsb_rel", "consumer_rel"),
    [
        (
            "assets/shaders/parallelogrammask.frag",
            "assets/shaders/parallelogrammask.frag.qsb",
            "modules/wallpaper/CarouselCard.qml",
        ),
        (
            "assets/shaders/wallpapertransition.frag",
            "assets/shaders/wallpapertransition.frag.qsb",
            "modules/background/Wallpaper.qml",
        ),
    ],
)
def test_qshader_frag_qsb_reflection_and_consumer_bindings(
    frag_rel: str, qsb_rel: str, consumer_rel: str
):
    frag_text = _read(frag_rel)
    qsb_bytes = (ROOT / qsb_rel).read_bytes()
    consumer = _read(consumer_rel)

    uniforms, samplers = _parse_frag_interface(frag_text)
    assert uniforms and samplers

    assert len(qsb_bytes) > 8, f"{qsb_rel} is unexpectedly empty"
    payload = zlib.decompress(qsb_bytes[4:])

    assert b"#version 300 es" in payload
    assert b"#version 330" in payload
    for member in uniforms + samplers:
        assert member.encode("ascii") in payload, (
            f"{member} missing from compiled QShader {qsb_rel}"
        )
        assert re.search(rf"\bproperty\s+\w+\s+{re.escape(member)}\s*:", consumer), (
            f"{consumer_rel} must expose ShaderEffect property `{member}`"
        )


@pytest.mark.parametrize(
    ("frag_rel", "qsb_rel"),
    [
        (
            "assets/shaders/parallelogrammask.frag",
            "assets/shaders/parallelogrammask.frag.qsb",
        ),
        (
            "assets/shaders/wallpapertransition.frag",
            "assets/shaders/wallpapertransition.frag.qsb",
        ),
    ],
)
def test_qsb_binary_reflection_matches_checked_in_qsb(
    tmp_path: Path, frag_rel: str, qsb_rel: str
):
    qsb = shutil.which("qsb") or (
        "/usr/lib/qt6/bin/qsb" if Path("/usr/lib/qt6/bin/qsb").exists() else None
    )
    if not qsb:
        pytest.skip("Qt6 qsb tool not installed")

    out_qsb = tmp_path / Path(qsb_rel).name
    subprocess.run(
        [
            qsb,
            "--glsl",
            "100 es,300 es,330",
            "--hlsl",
            "50",
            "--msl",
            "12",
            "-o",
            str(out_qsb),
            str(ROOT / frag_rel),
        ],
        check=True,
        capture_output=True,
        text=True,
    )

    compiled_dump = subprocess.run(
        [qsb, "-d", str(out_qsb)], check=True, capture_output=True, text=True
    ).stdout
    checked_dump = subprocess.run(
        [qsb, "-d", str(ROOT / qsb_rel)], check=True, capture_output=True, text=True
    ).stdout

    assert compiled_dump == checked_dump
    assert out_qsb.read_bytes() == (ROOT / qsb_rel).read_bytes()


def test_wallpaper_transition_race_error_guard_and_performance_crossfade():
    wp = _read("modules/background/Wallpaper.qml")

    # Performance profile uses 90ms crossfade instead of heavy reveal shader.
    assert 'Appearance.anim.motionProfile === "performance"' in wp
    assert "Config.background?.wallpaperTransitionMs" in wp
    assert "Config.appearance.anim.durations.scale" in wp

    # Deferred destruction race guard.
    assert "function _finishTransition(expectedFx = undefined): void" in wp
    assert "if (expectedFx !== undefined && root.activeTransition !== expectedFx)" in wp
    assert "oldFx.stopTransition()" in wp
    assert "function stopTransition(): void" in wp

    # Stale thumbnail origin expires after 3000 ms.
    thumb_block = wp.split('if (mode === "thumbnail")', 1)[1].split("// \"cursor\"", 1)[0]
    assert "Wallpapers.transitionOriginSetAt < 3000" in thumb_block

    # Broken images (including truncated GIF89a with 0x0 dimensions) never trigger _beginTransition and blank the active wallpaper.
    assert "function _rejectPendingItem(item: var, reason: string): void" in wp
    assert "else if (item && item.isFailed)" in wp
    assert "readonly property bool isFailed: codecFailed" in wp
    for comp_name in ("animatedImgComp", "imgComp"):
        comp_block = wp.split(f"id: {comp_name}", 1)[1]
        assert "implicitWidth > 0 && implicitHeight > 0" in comp_block
        assert "implicitWidth <= 0 || implicitHeight <= 0" in comp_block
        assert "root._rejectPendingItem(" in comp_block
        status_block = comp_block.split("onStatusChanged:", 1)[1]
        assert "isFailed" in status_block

    # Case-insensitive video extension check.
    assert "Images.isVideo(String(path).toLowerCase())" in wp


def test_wal03_video_hardening_occlusion_and_bounded_retry():
    wp = _read("modules/background/Wallpaper.qml")
    video_section = wp.split("id: videoComp", 1)[1].split("id: animatedImgComp", 1)[0]

    # Inverted !video.enabled bug fixed: disabled video must pause (return true).
    assert re.search(
        r"if\s*\(!Config\.background\.video\.enabled\)\s*\n?\s*return true;",
        video_section,
    )

    # Browser fullscreen exemption removed.
    for browser in ("firefox", "brave", "chromium", "chrome", "vivaldi", "librewolf"):
        assert browser not in video_section

    # Per-screen fullscreen, session lock, and Hyprland+Niri occlusion check.
    assert "Wallpapers.sessionLocked" in video_section
    assert "Compositor.hasFullscreenOnScreen(screen)" in video_section
    assert "Compositor.hasOnlyFloatingWindowsOnScreen(screen)" in video_section

    # Bounded codec retry + fallback message.
    assert "readonly property int maxRetries: 2" in video_section
    assert "vidRoot.retryCount < vidRoot.maxRetries" in video_section
    assert "vidRoot.codecFailed = true" in video_section


def test_wal03_wallpapers_service_persistence_gates_and_contracts():
    svc = _read("services/Wallpapers.qml")

    # Preserved Launcher & test_appearance_consistency invariants.
    assert "list: root._dedupeCatalogueEntries(wallpapers.entries.concat(factoryWallpapers.entries).concat(dataWallpapers.entries).concat(discoveredWallpapers.entries))" in svc
    assert "function _dedupeCatalogueEntries(entries: var): var" in svc
    assert "function refreshDiscovered(): void" in svc
    assert '`${Paths.data}/wallpapers`' in svc
    assert '`${Paths.data}/wallpapers/discovered`' in svc
    assert "path: root.dataWallsdir" in svc
    assert "Signal" not in svc and "ImageAnalyser" not in svc and "IpcHandler" not in svc
    for api in ("colorFilter", "actualCurrent", "function preview(", "function stopPreview("):
        assert api in svc

    # Persisted state under Paths.state + defensive Config.background?.slideshow read.
    assert '`${Paths.state}/wallpaper/slideshow.json`' in svc
    assert '`${Paths.state}/wallpaper/monitors.json`' in svc
    assert "Config.background?.slideshow" in svc

    # Intervals (1m/5m/15m/30m/1h), order, scope, and all 5 auto-pause gates.
    assert "[60000, 300000, 900000, 1800000, 3600000]" in svc
    assert '["sequential", "random"]' in svc
    assert '["all", "favorites"]' in svc
    assert "LogindManager {" in svc
    assert "logindManager.releaseSleepInhibitor()" in svc
    assert "UPowerDeviceState.Discharging" in svc
    assert "Experience.gaming" in svc
    assert "Compositor.hasFullscreenOnScreen(" in svc
    assert "Compositor.hasOnlyFloatingWindowsOnScreen(" in svc
    assert 'return "locked"' in svc and 'return "gaming"' in svc and 'return "battery"' in svc and 'return "fullscreen"' in svc and 'return "occluded"' in svc

    # Multi-monitor pointer/Chromatic sync & bounded video poster queue.
    assert "monitorsSaveTimer.restart()" in svc
    assert "screenName === primaryName || !actualCurrent" in svc
    assert "function ensureVideoPoster(path: string): void" in svc
    assert '`${Paths.imagecache}/video-thumbs`' in svc
    assert "_failedVideoPosters" in svc


def test_discover_service_cli_flags_and_real_envelope_parsing_in_node():
    node = shutil.which("node")
    if not node:
        pytest.skip("node is required to execute DiscoverService.qml parsers")

    svc = _read("modules/wallpaper/DiscoverService.qml")
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")

    # Bug 1: --yes on download ONLY, never on discover.
    discover_line = next(
        line for line in svc.splitlines() if '"wallpaper", "discover"' in line
    )
    download_line = next(
        line for line in svc.splitlines() if '"wallpaper", "download"' in line
    )
    assert '"--yes"' not in discover_line
    assert '"--yes"' in download_line

    # Cancellation on tab leave & destruction.
    tab_block = win.split("onSourceTabChanged:", 1)[1].split("Component.onCompleted:", 1)[0]
    assert "discoverService.cancelSearch()" in tab_block
    destr_block = win.split("Component.onDestruction:", 1)[1].split("function ", 1)[0]
    assert "discoverService.cancelAll()" in destr_block

    helpers_js = _read("modules/wallpaper/discoverhelpers.js").replace(".pragma library", "", 1)
    fn_error = _extract_js_function(svc, "extractCliError")
    fn_disc = _extract_js_function(svc, "parseDiscoverEnvelope")
    fn_dl = _extract_js_function(svc, "parseDownloadEnvelope")

    driver = """
const DiscoverHelpers = { isSafeSourceUrl, accumulateWheelStep };
const qsTr = s => s;
const sampleItems = JSON.stringify([
    {
        id: "wh-123",
        title: "Andes Sunrise",
        image_url: "https://example.org/full.jpg",
        thumb_url: "https://example.org/thumb.jpg",
        source_url: "https://commons.wikimedia.org/wiki/File:Andes.jpg",
        author: "Hornero",
        license: "CC0",
        width: 3840,
        height: 2160,
        source: "wikimedia"
    }
]);
const discEnv = JSON.stringify({ ok: true, data: { results: sampleItems } });
const parsedDisc = parseDiscoverEnvelope(discEnv, "wikimedia");
if (!parsedDisc.ok || parsedDisc.items.length !== 1) throw new Error("discover parse failed");
const item = parsedDisc.items[0];
if (item.url !== "https://example.org/full.jpg") throw new Error("image_url mismatch");
if (item.thumbUrl !== "https://example.org/thumb.jpg") throw new Error("thumb_url mismatch");
if (item.sourceUrl !== "https://commons.wikimedia.org/wiki/File:Andes.jpg") throw new Error("source_url mismatch");
if (item.source !== "wikimedia") throw new Error("source mismatch");

const dlEnv = JSON.stringify({ ok: true, data: { path: "/home/u/.local/share/hornero/wallpapers/discovered/andes.jpg" } });
const parsedDl = parseDownloadEnvelope(dlEnv);
if (!parsedDl.ok || parsedDl.path !== "/home/u/.local/share/hornero/wallpapers/discovered/andes.jpg") {
    throw new Error("download data.path mismatch");
}

const errEnv = JSON.stringify({ ok: false, message: "download requires --yes confirmation" });
const msg = extractCliError(errEnv, "", "fallback");
if (msg !== "download requires --yes confirmation") throw new Error("error extract mismatch: " + msg);
console.log("OK");
"""
    res = subprocess.run(
        [node, "-e", f"{helpers_js}\n{fn_error}\n{fn_disc}\n{fn_dl}\n{driver}"],
        check=True,
        capture_output=True,
        text=True,
    )
    assert res.stdout.strip() == "OK"


def test_gallery_wcag_a11y_niri_focus_and_responsive_toolbar():
    host = _read("modules/wallpaper/WallpaperGalleryHost.qml")
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    card = _read("modules/wallpaper/CarouselCard.qml")
    bar = _read("modules/wallpaper/FloatingToolbar.qml")
    bg_sec = _read("modules/controlcenter/appearance/sections/BackgroundSection.qml")
    grid = _read("modules/controlcenter/components/WallpaperGrid.qml")

    # Niri Exclusive focus.
    assert "Compositor.isNiri ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand" in host

    # WCAG AA contrast on headerPill & inkMuted.
    assert "inkFaint" not in win
    assert "Qt.alpha(Signal.palette.panel, 0.96)" in win
    assert "color: Signal.palette.inkMuted" in win

    # List view alternative, WheelHandler accumulator, All monitors override clear, neighbor select-first.
    assert "active: gallery.viewMode === \"list\"" in win
    assert "property real accum: 0" in win and "DiscoverHelpers.accumulateWheelStep" in win
    assert "Math.abs(nextAccum) >= 120" in _read("modules/wallpaper/discoverhelpers.js")
    assert "Wallpapers.setWallpaperForScreen(path, gallery.targetMonitor)" in win
    assert "onSelectedRequested:" in win and "gallery.selectedIndex = ribbonSlot.index" in win
    assert "keyNavigationEnabled: false" in win
    assert "portraitMode" in win

    # CarouselCard: single Accessible.Button, FocusRing above shader, >= 24x24 Interactive fav + attribution, pooled FBO live, continuous distanceFromFocus, roving Tab.
    assert card.count("Accessible.role: Accessible.Button") == 2  # root card + favBtn; none on cardMouse
    mouse_block = card.split("id: cardMouse", 1)[1].split("Row {", 1)[0]
    assert "Accessible.role" not in mouse_block
    assert "if (card.carouselMode && !card.isSelected)" in mouse_block
    assert "card.forceActiveFocus(Qt.MouseFocusReason)" in mouse_block
    assert "FocusRing {" in card
    assert "activeFocusOnTab: card.isSelected" in card
    assert "!card.carouselMode || card.isSelected" not in card
    assert "stateLayer.focus: false" in card
    assert "disabled: !card.hasSafeSourceUrl" in card
    assert "disabled: card.isRemote" in card
    assert "Math.max(24, favGlyph.implicitWidth" in card
    assert "Math.max(24, favGlyph.implicitHeight" in card
    assert "open source page" in card.lower()
    assert "live: !card._shaderSettled" in card
    assert "repeat: false" in card
    assert "focusProximity" in card
    assert "Images.isVideo(lowerPath)" in card

    # FloatingToolbar: 1-monitor hide, Flow wrapping with divider widths, single implicitWidth anim, FocusRing swatches, slideshow controls, Cancel button.
    assert "visible: Quickshell.screens.length > 1" in bar
    assert "Flow {" in bar
    bezel_block = bar.split("id: bezel", 1)[1].split("Flow {", 1)[0]
    assert "Behavior on implicitWidth" not in bezel_block
    assert "clip: false" in bezel_block
    assert "c.isDivider" not in bar
    assert bar.count("implicitWidth: 1") >= 3
    assert "implicitHeight: 30" in bar
    assert "Math.max(34, colorRow.implicitHeight + 6)" in bar
    assert "Math.max(34, slideshowRow.implicitHeight + 6)" in bar
    assert "activeFocusOnTab: toolbar.colorExpanded" in bar
    assert "slideshowDrawer" in bar
    assert "cancelDiscoverRequested" in bar

    # ControlCenter BackgroundSection & WallpaperGrid.
    assert "Wallpapers.setSlideshowEnabled" in bg_sec
    assert "Wallpapers.clearScreenWallpaper" in bg_sec
    assert "Config.background.video.enabled" in bg_sec
    assert "Images.isVideo(entryPath.toLowerCase())" in grid


def test_is_safe_source_url_strict_https():
    node = shutil.which("node")
    if not node:
        pytest.skip("node is required to execute discoverhelpers.js")

    helpers_js = _read("modules/wallpaper/discoverhelpers.js").replace(".pragma library", "", 1)
    driver = """
const valid = [
    "https://commons.wikimedia.org/wiki/File:Andes.jpg",
    "https://example.org:8443/w?a=1#b",
    "https://wallhaven.cc/w/123abc",
    "https://sub-domain.example.co.uk/path/to/img.png",
];
for (const u of valid) {
    if (!isSafeSourceUrl(u)) throw new Error("Expected valid URL to pass: " + u);
}
const invalid = [
    "", null, undefined, 42,
    "http://insecure.example.com/wall",
    "HTTPS://example.org/upper",
    "javascript:alert(1)",
    "file:///etc/passwd",
    "data:text/html,<script>alert(1)</script>",
    "https://",
    "https:///path",
    "https://.",
    "https://..",
    "https://-bad.org",
    "https://user:pass@example.org",
    "https://good.com@evil.org/img.jpg",
    "https://example.org/foo\\n--arg",
    "https://example.org/foo\\r--arg",
    "https://example.org/foo bar",
    " https://example.org",
    "https://example.org\\\\evil",
    "https://example.org:0",
    "https://example.org:65536",
    "https://example.org:abc",
];
for (const u of invalid) {
    if (isSafeSourceUrl(u)) throw new Error("Expected invalid URL to fail: " + String(u));
}
console.log("OK");
"""
    res = subprocess.run(
        [node, "-e", f"{helpers_js}\n{driver}"],
        check=True,
        capture_output=True,
        text=True,
    )
    assert res.stdout.strip() == "OK"


def test_discover_service_adversarial_envelopes():
    node = shutil.which("node")
    if not node:
        pytest.skip("node is required to execute DiscoverService.qml parsers")

    svc = _read("modules/wallpaper/DiscoverService.qml")
    helpers_js = _read("modules/wallpaper/discoverhelpers.js").replace(".pragma library", "", 1)
    fn_disc = _extract_js_function(svc, "parseDiscoverEnvelope")
    fn_dl = _extract_js_function(svc, "parseDownloadEnvelope")

    driver = """
const DiscoverHelpers = { isSafeSourceUrl, accumulateWheelStep };
const qsTr = s => s;

// 1. Null / primitive / array elements in results do not crash or lose valid sibling items.
const mixedEnv = JSON.stringify({
    ok: true,
    data: {
        results: [
            null,
            undefined,
            "str",
            42,
            ["nested"],
            { id: "2", image_url: "https://ex.org/2.jpg", source_url: "http://evil.org" },
            { id: "3", image_url: "https://ex.org/3.jpg", source_url: "https://commons.wikimedia.org/wiki/File:3.jpg", tags: ["andes", "snow"] },
        ]
    }
});
const mixed = parseDiscoverEnvelope(mixedEnv, "wikimedia");
if (!mixed.ok || mixed.items.length !== 2) throw new Error("mixed results count: " + JSON.stringify(mixed));
if (mixed.items[0].sourceUrl !== "") throw new Error("http source_url must be stripped");
if (mixed.items[1].sourceUrl !== "https://commons.wikimedia.org/wiki/File:3.jpg") throw new Error("valid source_url lost");
if (mixed.items[1].tags !== "andes snow") throw new Error("tags array join failed");

// 2. Bounded double and triple-encoded JSON string results unwrap; quadruple stops cleanly.
const payload = [{ id: "d1", image_url: "https://ex.org/d1.jpg" }];
const doubleEnv = JSON.stringify({ ok: true, data: { results: JSON.stringify(JSON.stringify(payload)) } });
const tripleEnv = JSON.stringify({ ok: true, data: { results: JSON.stringify(JSON.stringify(JSON.stringify(payload))) } });
const quadEnv = JSON.stringify({ ok: true, data: { results: JSON.stringify(JSON.stringify(JSON.stringify(JSON.stringify(payload)))) } });
if (parseDiscoverEnvelope(doubleEnv, "wikimedia").items.length !== 1) throw new Error("double-encoded failed");
if (parseDiscoverEnvelope(tripleEnv, "wikimedia").items.length !== 1) throw new Error("triple-encoded failed");
if (parseDiscoverEnvelope(quadEnv, "wikimedia").items.length !== 0) throw new Error("quadruple-encoded should stop at 3");

// 3. Empty/whitespace string results -> ok:true items:[]; malformed string -> ok:false.
const emptyStr = parseDiscoverEnvelope(JSON.stringify({ ok: true, data: { results: "   " } }), "wikimedia");
if (!emptyStr.ok || emptyStr.items.length !== 0) throw new Error("empty string results failed");
const badStr = parseDiscoverEnvelope(JSON.stringify({ ok: true, data: { results: "{bad" } }), "wikimedia");
if (badStr.ok) throw new Error("malformed string results should fail");

// 4. Adversarial parseDownloadEnvelope inputs never return ok:true with garbage paths.
for (const badDl of ["Error: failed to connect", '"just a string"', "[]", "null", JSON.stringify({ ok: true, data: { path: "   " } })]) {
    const r = parseDownloadEnvelope(badDl);
    if (r.ok || r.path !== "") throw new Error("Expected download failure for " + badDl + ": " + JSON.stringify(r));
}
console.log("OK");
"""
    res = subprocess.run(
        [node, "-e", f"{helpers_js}\n{fn_disc}\n{fn_dl}\n{driver}"],
        check=True,
        capture_output=True,
        text=True,
    )
    assert res.stdout.strip() == "OK"


def test_wheel_pixel_delta_and_phase_reset():
    node = shutil.which("node")
    if not node:
        pytest.skip("node is required to execute discoverhelpers.js")

    helpers_js = _read("modules/wallpaper/discoverhelpers.js").replace(".pragma library", "", 1)
    driver = """
// 1. pixelDelta.y * 2 accumulation & step trigger.
let st = accumulateWheelStep(0, false, 0, 0, 0, -30); // raw = -60
if (st.accum !== -60 || st.steps !== 0) throw new Error("pixelY step 1");
st = accumulateWheelStep(st.accum, false, 0, 0, 0, -30); // raw = -60 -> -120 -> step +1, accum 0
if (st.accum !== 0 || st.steps !== 1) throw new Error("pixelY step 2");

// 2. pixelDelta.x * 2 when angle/pixelY are 0.
st = accumulateWheelStep(0, false, 0, 0, 60, 0); // raw = 120 -> step -1
if (st.steps !== -1 || st.accum !== 0) throw new Error("pixelX step");

// 3. angleDelta takes precedence over pixelDelta.
st = accumulateWheelStep(0, false, 0, 120, 0, -60);
if (st.steps !== -1 || st.accum !== 0) throw new Error("angleY precedence");

// 4. ScrollBegin/ScrollEnd resets prior remainder.
st = accumulateWheelStep(90, true, 0, 30, 0, 0);
if (st.accum !== 30 || st.steps !== 0) throw new Error("resetPhase");

// 5. Sign reversal resets remainder.
st = accumulateWheelStep(90, false, 0, -30, 0, 0);
if (st.accum !== -30 || st.steps !== 0) throw new Error("sign reversal");

// 6. Multi-step burst >= 240.
st = accumulateWheelStep(0, false, 0, -240, 0, 0);
if (st.steps !== 2 || st.accum !== 0) throw new Error("multi-step");
console.log("OK");
"""
    res = subprocess.run(
        [node, "-e", f"{helpers_js}\n{driver}"],
        check=True,
        capture_output=True,
        text=True,
    )
    assert res.stdout.strip() == "OK"


def test_carousel_and_list_use_safe_source_url_helper():
    card = _read("modules/wallpaper/CarouselCard.qml")
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    svc = _read("modules/wallpaper/DiscoverService.qml")

    for src in (card, win, svc):
        assert 'import "discoverhelpers.js" as DiscoverHelpers' in src
        assert 'startsWith("http://")' not in src

    assert "readonly property bool hasSafeSourceUrl: isRemote && DiscoverHelpers.isSafeSourceUrl(" in card
    assert "readonly property bool hasSafeSourceUrl: isRemote && DiscoverHelpers.isSafeSourceUrl(" in win
    assert "if (!DiscoverHelpers.isSafeSourceUrl(url))" in svc


def test_d11_background_config_schema_compatibility():
    svc = _read("services/Wallpapers.qml")
    wp = _read("modules/background/Wallpaper.qml")

    assert 'Config.background?.video && typeof Config.background.video.pauseOnOccluded === "boolean"' in svc
    assert 'Config.background?.slideshow?.scope === "focused"' in svc
    assert "Wallpapers.slideshowLoaded" in wp
    assert "? Wallpapers.videoPauseOnOccluded" in wp


def test_qs_wallpaper_rejects_corrupt_gif89a_and_runtime_occlusion_logind(tmp_path: Path):
    qs = shutil.which("qs")
    if not qs:
        pytest.skip("NOT RUN: quickshell (qs) is not installed")

    import base64
    from chromatic_ui_harness import _strip_panel_windows

    root = tmp_path / "root"
    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for d in ("config/hornero", "state/hornero/signal", "data/hornero/wallpapers", "cache", "home"):
        (xdg / d).mkdir(parents=True, exist_ok=True)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

    # Valid 1x1 PNG + corrupt GIF89a + valid 1x1 APNG
    valid_png = tmp_path / "valid.png"
    valid_png.write_bytes(base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    ))
    corrupt_gif = tmp_path / "corrupt.gif"
    corrupt_gif.write_bytes(b"GIF89a_CORRUPT_DATA")
    valid_apng = tmp_path / "valid.apng"
    valid_apng.write_bytes(valid_png.read_bytes())

    harness_qml = f"""import QtQuick
import Quickshell
import Hornero.Internal
import qs.services
import qs.modules.background

ShellRoot {{
    id: harness

    Item {{
        width: 320
        height: 240

        Wallpaper {{
            id: wp
            anchors.fill: parent
        }}
    }}

    property int lmSleepCount: 0
    property int lmResumeCount: 0
    property int lmLockCount: 0
    property int lmUnlockCount: 0

    LogindManager {{
        id: testLm
        onAboutToSleep: {{
            harness.lmSleepCount++;
            testLm.releaseSleepInhibitor();
        }}
        onResumed: harness.lmResumeCount++
        onLockRequested: harness.lmLockCount++
        onUnlockRequested: harness.lmUnlockCount++
    }}

    Timer {{
        interval: 12000
        running: true
        repeat: false
        onTriggered: {{
            console.log("M21_PROBE_TIMEOUT");
            Qt.quit();
        }}
    }}

    Timer {{
        interval: 500
        running: true
        repeat: false
        onTriggered: {{
            Wallpapers.setWallpaper("{valid_png}");
            step2.start();
        }}
    }}

    Timer {{
        id: step2
        interval: 250
        running: false
        repeat: false
        onTriggered: {{
            const before = wp.current ? wp.current.path : "";
            Wallpapers.setWallpaper("{corrupt_gif}");
            step3.beforePath = before;
            step3.start();
        }}
    }}

    Timer {{
        id: step3
        property string beforePath: ""
        interval: 300
        running: false
        repeat: false
        onTriggered: {{
            const afterCorrupt = wp.current ? wp.current.path : "";
            const corruptOk = (afterCorrupt === beforePath) && (wp.pending === null) && (wp._pendingSource === "") && (wp.activeTransition === null);

            // Also verify valid APNG (frameCount === 0) is accepted!
            Wallpapers.setWallpaper("{valid_apng}");
            step4.corruptOk = corruptOk;
            step4.start();
        }}
    }}

    Timer {{
        id: step4
        property bool corruptOk: false
        interval: 300
        running: false
        repeat: false
        onTriggered: {{
            const apngOk = wp.current && wp.current.path === "{valid_apng}";

            // Niri occlusion: all floating -> true, any tiled -> false.
            const scr = (Quickshell.screens.length > 0 && Quickshell.screens[0].name)
                ? Quickshell.screens[0]
                : ({{ name: "DP-1" }});
            const outName = scr.name;
            Niri.consumeEventLine(JSON.stringify({{ WorkspacesChanged: {{ workspaces: [{{ id: 1, output: outName, is_active: true, is_focused: true }}] }} }}));
            Niri.consumeEventLine(JSON.stringify({{ WindowsChanged: {{ windows: [{{ id: 10, workspace_id: 1, is_floating: true, is_focused: true }}] }} }}));
            const floatOk = Compositor.hasOnlyFloatingWindowsOnScreen(scr) === true;
            Niri.consumeEventLine(JSON.stringify({{ WindowsChanged: {{ windows: [{{ id: 10, workspace_id: 1, is_floating: false, is_focused: true }}] }} }}));
            const tiledOk = Compositor.hasOnlyFloatingWindowsOnScreen(scr) === false;

            // LogindManager signal emission + releaseSleepInhibitor() no-op + Wallpapers gate priority (locked > gaming).
            testLm.aboutToSleep();
            testLm.resumed();
            testLm.lockRequested();
            testLm.unlockRequested();
            const lmSignalsOk = harness.lmSleepCount === 1 && harness.lmResumeCount === 1 && harness.lmLockCount === 1 && harness.lmUnlockCount === 1;

            Wallpapers.setSlideshowEnabled(true);
            Wallpapers.setSessionLocked(true);
            const lockedOk = Wallpapers.slideshowPausedReason === "locked";
            Experience.mode = "gaming";
            const priorityOk = Wallpapers.slideshowPausedReason === "locked";
            Wallpapers.setSessionLocked(false);
            const gamingOk = Wallpapers.slideshowPausedReason === "gaming";
            Experience.mode = "balanced";
            const clearedOk = Wallpapers.slideshowPausedReason === "";
            const logindOk = lmSignalsOk && lockedOk && priorityOk && gamingOk && clearedOk;

            console.log("M21_PROBE_RES " + JSON.stringify({{
                corruptOk: corruptOk,
                apngOk: apngOk,
                floatOk: floatOk,
                tiledOk: tiledOk,
                logindOk: logindOk
            }}));
            Qt.quit();
        }}
    }}
}}
"""
    (root / "shell.qml").write_text(harness_qml)
    import os
    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(tmp_path),
        "HOME": str(xdg / "home"),
        "USER": "operator",
        "LOGNAME": "operator",
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "QSG_RHI_BACKEND": "opengl",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
        "NIRI_SOCKET": str(tmp_path / "dummy-niri.sock"),
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", qs, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=30,
        env=env,
        cwd=tmp_path,
    )
    out = proc.stdout + proc.stderr
    assert "Binding loop detected" not in out, out
    assert "TypeError:" not in out, out
    assert "ReferenceError:" not in out, out
    lines = [ln for ln in out.splitlines() if "M21_PROBE_RES " in ln]
    assert lines, f"qs probe produced no output:\n{out[-2000:]}"
    res = json.loads(lines[-1].split("M21_PROBE_RES ", 1)[1])
    assert res["corruptOk"] is True, res
    assert res["apngOk"] is True, res
    assert res["floatOk"] is True, res
    assert res["tiledOk"] is True, res
    assert res["logindOk"] is True, res


def test_m4_discover_compatibility_surface_and_non_blocking_retry_contract():
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    svc = _read("modules/wallpaper/DiscoverService.qml")

    # M4 E2E harness compatibility properties & methods on WallpaperGalleryWindow.
    for prop in (
        "property alias discoverSource: discoverService.activeSource",
        "readonly property alias discoverResults: discoverService.results",
        "readonly property alias discoverLoading: discoverService.loading",
        "readonly property alias discoverError: discoverService.error",
        "readonly property alias lastDiscoverQuery: discoverService.lastQuery",
        "readonly property alias _discoverSeq: discoverService._discoverSeq",
        "readonly property alias downloadingUrl: discoverService.downloadingUrl",
        "function startRemoteDownload(",
    ):
        assert prop in win, f"Missing M4 compatibility member: {prop}"

    # Writable gridMode synced with viewMode for callers assigning g.gridMode = true.
    assert "property bool gridMode: false" in win
    assert "onViewModeChanged:" in win
    assert "onGridModeChanged:" in win

    # M4 Bug 2 fix: never overwrite activeSeq while Process is running or toggle running=false; running=true in one JS turn.
    assert "if (discoverProc.running)" in svc
    assert "if (downloadProc.running)" in svc
    assert "discoverProc.hasPending" in svc
    assert "downloadProc.hasPending" in svc
    assert "Qt.callLater(" in svc
    assert "const exitedSeq = discoverProc.activeSeq;" in svc
    assert "const exitedSeq = downloadProc.activeSeq;" in svc

    # M4 Bug 1 defensive nested data.error/items/file checks in Node.
    node = shutil.which("node")
    if node:
        helpers_js = _read("modules/wallpaper/discoverhelpers.js").replace(".pragma library", "", 1)
        fn_err = _extract_js_function(svc, "extractCliError")
        fn_disc = _extract_js_function(svc, "parseDiscoverEnvelope")
        fn_dl = _extract_js_function(svc, "parseDownloadEnvelope")
        driver = """
const DiscoverHelpers = { isSafeSourceUrl, accumulateWheelStep };
const qsTr = s => s;
if (extractCliError(JSON.stringify({ ok: false, message: "", data: { error: "rate_limited" } }), "", "fb") !== "rate_limited") {
    throw new Error("extractCliError nested data.error failed");
}
const discNested = parseDiscoverEnvelope(JSON.stringify({ ok: false, data: { error: "offline_nested" } }), "wikimedia");
if (discNested.ok || discNested.error !== "offline_nested") {
    throw new Error("parseDiscoverEnvelope nested data.error failed");
}
const dlNested = parseDownloadEnvelope(JSON.stringify({ ok: false, data: { error: "oversized_nested" } }));
if (dlNested.ok || dlNested.error !== "oversized_nested") {
    throw new Error("parseDownloadEnvelope nested data.error failed");
}
console.log("OK");
"""
        res = subprocess.run(
            [node, "-e", f"{helpers_js}\n{fn_err}\n{fn_disc}\n{fn_dl}\n{driver}"],
            check=True,
            capture_output=True,
            text=True,
        )
        assert res.stdout.strip() == "OK"


def test_qs_m4_rapid_discover_retry_and_data_envelope_no_sigterm_exit_15(tmp_path: Path):
    qs = shutil.which("qs")
    if not qs:
        pytest.skip("NOT RUN: quickshell (qs) is not installed")

    import base64
    import os
    from chromatic_ui_harness import _strip_panel_windows

    root = tmp_path / "root"
    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for d in ("config/hornero", "state/hornero/signal", "data/hornero/wallpapers/discovered", "cache", "home", "bin"):
        (xdg / d).mkdir(parents=True, exist_ok=True)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

    dl_png = xdg / "data/hornero/wallpapers/discovered/retry-ok.png"
    dl_png.write_bytes(base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    ))

    fake_horneroctl = xdg / "bin/horneroctl"
    fake_horneroctl.write_text(f"""#!/usr/bin/env python3
import json, signal, sys, time

signal.signal(signal.SIGTERM, lambda *_: sys.exit(15))
args = sys.argv[1:]
if "discover" in args:
    q = args[args.index("discover") + 1] if len(args) > args.index("discover") + 1 else ""
    if "retry" not in q:
        time.sleep(1.2)
    results = [
        {{
            "id": "wm-1",
            "title": q + " Andes",
            "image_url": "https://example.org/andes.png",
            "thumb_url": "https://example.org/andes-thumb.png",
            "source_url": "https://commons.wikimedia.org/wiki/File:Andes.png",
            "author": "Tester",
            "license": "CC0-1.0",
            "width": 3840,
            "height": 2160,
            "source": "wikimedia"
        }},
        {{
            "id": "wh-2",
            "title": q + " Bezel",
            "image_url": "https://wallhaven.cc/w/bezel.png",
            "thumb_url": "https://wallhaven.cc/w/bezel-thumb.png",
            "source_url": "https://wallhaven.cc/w/bezel",
            "author": "Tester",
            "license": "CC-BY-4.0",
            "width": 1920,
            "height": 1080,
            "source": "wallhaven"
        }}
    ]
    print(json.dumps({{
        "command": "wallpaper discover",
        "ok": True,
        "message": "2 results",
        "data": {{"schemaVersion": "1", "count": "2", "results": json.dumps(results)}}
    }}))
    sys.exit(0)
if "download" in args:
    url = args[-1]
    if "slow" in url:
        time.sleep(1.2)
    print(json.dumps({{
        "command": "wallpaper download",
        "ok": True,
        "message": "downloaded",
        "data": {{"path": "{dl_png}"}}
    }}))
    sys.exit(0)
print(json.dumps({{"ok": True, "data": {{}}}}))
""")
    fake_horneroctl.chmod(0o755)

    harness_qml = """import QtQuick
import Quickshell
import qs.services
import qs.modules.wallpaper

ShellRoot {
    id: harness

    property var report: ({})

    Item {
        width: 1280
        height: 800

        WallpaperGalleryWindow {
            id: gallery
            anchors.fill: parent
        }
    }

    Timer {
        interval: 15000
        running: true
        repeat: false
        onTriggered: {
            console.log("M4_PROBE_TIMEOUT " + JSON.stringify({
                loading: gallery.discoverLoading,
                err: gallery.discoverError,
                q: gallery.lastDiscoverQuery,
                dl: gallery.downloadingUrl,
                report: harness.report
            }));
            Qt.quit();
        }
    }

    // Phase 1: Rapid retry after 150ms while slow search is in flight.
    Timer {
        interval: 200
        running: true
        repeat: false
        onTriggered: {
            gallery.gridMode = true;
            harness.report.gridWriteOk = (gallery.viewMode === "grid" && gallery.gridMode === true);
            gallery.cycleViewMode();
            harness.report.cycleListOk = (gallery.viewMode === "list" && gallery.gridMode === false);

            gallery.sourceTab = "discover";
            gallery.submitDiscover("patagonia");
            harness.report.seq1 = gallery._discoverSeq;
            phase1Retry.start();
        }
    }

    Timer {
        id: phase1Retry
        interval: 150
        running: false
        repeat: false
        onTriggered: {
            gallery.submitDiscover("patagonia retry");
            phase1Wait.start();
        }
    }

    Timer {
        id: phase1Wait
        property int ticks: 0
        interval: 100
        repeat: true
        onTriggered: {
            ticks++;
            if (!gallery.discoverLoading || ticks > 40) {
                stop();
                harness.report.p1 = {
                    err: gallery.discoverError,
                    q: gallery.lastDiscoverQuery,
                    seq2: gallery._discoverSeq,
                    count: gallery.discoverResults.length,
                    firstUrl: gallery.discoverResults.length > 0 ? gallery.discoverResults[0].url : ""
                };
                // Phase 2: 0ms same-turn triple burst.
                gallery.submitDiscover("burst1");
                gallery.submitDiscover("burst2");
                gallery.submitDiscover("burst3 retry");
                phase2Wait.start();
            }
        }
    }

    Timer {
        id: phase2Wait
        property int ticks: 0
        interval: 100
        repeat: true
        onTriggered: {
            ticks++;
            if (!gallery.discoverLoading || ticks > 40) {
                stop();
                harness.report.p2 = {
                    err: gallery.discoverError,
                    q: gallery.lastDiscoverQuery,
                    count: gallery.discoverResults.length
                };
                // Phase 3: cancelSearch + immediate retry in same JS turn.
                phase3Start.start();
            }
        }
    }

    Timer {
        id: phase3Start
        interval: 100
        running: false
        repeat: false
        onTriggered: {
            gallery.submitDiscover("slow-for-cancel");
            gallery.sourceTab = "local";
            gallery.sourceTab = "discover";
            gallery.submitDiscover("cancel retry");
            phase3Wait.start();
        }
    }

    Timer {
        id: phase3Wait
        property int ticks: 0
        interval: 100
        repeat: true
        onTriggered: {
            ticks++;
            if (!gallery.discoverLoading || ticks > 40) {
                stop();
                harness.report.p3 = {
                    err: gallery.discoverError,
                    q: gallery.lastDiscoverQuery,
                    count: gallery.discoverResults.length
                };
                // Phase 4: Rapid download retry without SIGTERM exit 15.
                gallery.startRemoteDownload({ url: "https://example.org/slow.png" }, 0.2, 0.8);
                phase4Retry.start();
            }
        }
    }

    Timer {
        id: phase4Retry
        interval: 100
        running: false
        repeat: false
        onTriggered: {
            gallery.startRemoteDownload({ url: "https://example.org/fast-retry.png" }, 0.7, 0.3);
            phase4Wait.start();
        }
    }

    Timer {
        id: phase4Wait
        property int ticks: 0
        interval: 100
        repeat: true
        onTriggered: {
            ticks++;
            if (gallery.downloadingUrl === "" || ticks > 40) {
                stop();
                harness.report.p4 = {
                    err: gallery.discoverError,
                    dlUrl: gallery.downloadingUrl,
                    current: Wallpapers.actualCurrent,
                    originX: Wallpapers.transitionOriginX,
                    originY: Wallpapers.transitionOriginY
                };
                console.log("M4_PROBE_RES " + JSON.stringify(harness.report));
                Qt.quit();
            }
        }
    }
}
"""
    (root / "shell.qml").write_text(harness_qml)
    env = {
        "PATH": f"{xdg / 'bin'}:{os.environ['PATH']}",
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(tmp_path),
        "HOME": str(xdg / "home"),
        "USER": "operator",
        "LOGNAME": "operator",
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "QSG_RHI_BACKEND": "opengl",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
        "NIRI_SOCKET": str(tmp_path / "dummy-niri.sock"),
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", qs, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=30,
        env=env,
        cwd=tmp_path,
    )
    out = proc.stdout + proc.stderr
    assert "Binding loop detected" not in out, out
    assert "TypeError:" not in out, out
    assert "ReferenceError:" not in out, out
    assert "exit 15" not in out, out
    lines = [ln for ln in out.splitlines() if "M4_PROBE_RES " in ln]
    assert lines, f"M4 qs probe produced no output:\n{out[-2000:]}"
    res = json.loads(lines[-1].split("M4_PROBE_RES ", 1)[1])

    assert res["gridWriteOk"] is True, res
    assert res["cycleListOk"] is True, res

    p1 = res["p1"]
    assert p1["err"] == "", p1
    assert p1["q"] == "patagonia retry", p1
    assert p1["seq2"] > res["seq1"], res
    assert p1["count"] == 2, p1
    assert p1["firstUrl"] == "https://example.org/andes.png", p1

    p2 = res["p2"]
    assert p2["err"] == "", p2
    assert p2["q"] == "burst3 retry", p2
    assert p2["count"] == 2, p2

    p3 = res["p3"]
    assert p3["err"] == "", p3
    assert p3["q"] == "cancel retry", p3
    assert p3["count"] == 2, p3

    p4 = res["p4"]
    assert p4["err"] == "", p4
    assert p4["dlUrl"] == "", p4
    assert p4["current"] == str(dl_png), p4
    assert abs(p4["originX"] - 0.7) < 1e-4, p4
    assert abs(p4["originY"] - 0.3) < 1e-4, p4
