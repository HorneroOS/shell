"""Deterministic shims, UNIX sockets, fixture assets, and Pillow verifiers for E2E tests.

All shims live strictly inside pytest tmp_path and never touch host binaries,
user XDG directories, or live quickshell sessions.
"""
from __future__ import annotations

import json
import socket
import stat
import threading
from pathlib import Path

# Pillow is imported lazily inside the image helpers below so that
# pytest can collect this module on runners without Pillow installed
# (the ubuntu `tests` CI job); image assertions then fail loudly at
# call time instead of breaking collection for every E2E test.


# ---------------------------------------------------------------------------
# Fixture Image & Companion Sprite Generators
# ---------------------------------------------------------------------------


def generate_wallpaper_png(
    path: Path,
    width: int = 320,
    height: int = 180,
    top_rgb: tuple[int, int, int] = (20, 32, 54),
    bottom_rgb: tuple[int, int, int] = (92, 62, 42),
    accent_rgb: tuple[int, int, int] = (242, 172, 82),
) -> Path:
    """Generate a valid deterministic PNG wallpaper with distinct gradient + accent bar."""
    from PIL import Image, ImageDraw

    path.parent.mkdir(parents=True, exist_ok=True)
    im = Image.new("RGB", (width, height), top_rgb)
    draw = ImageDraw.Draw(im)
    for y in range(height):
        t = y / max(1, height - 1)
        r = int(top_rgb[0] * (1 - t) + bottom_rgb[0] * t)
        g = int(top_rgb[1] * (1 - t) + bottom_rgb[1] * t)
        b = int(top_rgb[2] * (1 - t) + bottom_rgb[2] * t)
        draw.line([(0, y), (width - 1, y)], fill=(r, g, b))
    draw.rectangle(
        [width // 6, height // 3, width // 2, (height * 2) // 3],
        fill=accent_rgb,
    )
    im.save(path, format="PNG")
    return path


def generate_pixel_art_sprite(
    path: Path,
    grid_w: int = 8,
    grid_h: int = 8,
    scale: int = 4,
    fg: tuple[int, int, int, int] = (242, 172, 82, 255),
    bg: tuple[int, int, int, int] = (27, 36, 48, 255),
) -> Path:
    """Generate a sharp checkerboard/step sprite PNG for pixelArt crispness tests."""
    from PIL import Image, ImageDraw

    path.parent.mkdir(parents=True, exist_ok=True)
    im = Image.new("RGBA", (grid_w * scale, grid_h * scale), bg)
    draw = ImageDraw.Draw(im)
    for gy in range(grid_h):
        for gx in range(grid_w):
            if (gx + gy) % 2 == 0:
                draw.rectangle(
                    [gx * scale, gy * scale, (gx + 1) * scale - 1, (gy + 1) * scale - 1],
                    fill=fg,
                )
    im.save(path, format="PNG")
    return path


def write_wallpaper_corpus(walls_dir: Path) -> dict[str, Path]:
    """Create a curated set of local wallpapers with resolution-tagged filenames."""
    walls_dir.mkdir(parents=True, exist_ok=True)
    return {
        "night_1080": generate_wallpaper_png(
            walls_dir / "patagonia-night-blue_1920x1080.png",
            320, 180, (12, 16, 22), (36, 48, 61), (242, 172, 82),
        ),
        "day_4k": generate_wallpaper_png(
            walls_dir / "glaciar-day-white_3840x2160.png",
            320, 180, (232, 237, 244), (245, 248, 252), (20, 93, 134),
        ),
        "olive_1080": generate_wallpaper_png(
            walls_dir / "pampa-olive-green_1920x1080.png",
            320, 180, (78, 82, 46), (110, 114, 62), (186, 172, 92),
        ),
        "crimson_4k": generate_wallpaper_png(
            walls_dir / "ceibo-red_3840x2160.png",
            320, 180, (44, 16, 20), (140, 42, 54), (255, 132, 148),
        ),
    }


# ---------------------------------------------------------------------------
# Pillow Image Verification Helpers
# ---------------------------------------------------------------------------


def assert_image_non_blank(png_path: Path, min_stddev: float = 2.0):
    """Verify PNG exists, has non-zero dimensions, and is not a solid blank frame."""
    from PIL import Image, ImageStat

    assert png_path.is_file() and png_path.stat().st_size > 0, f"missing/empty PNG: {png_path}"
    im = Image.open(png_path).convert("RGB")
    assert im.width >= 32 and im.height >= 32, f"unexpectedly tiny PNG {im.size}"
    stat_obj = ImageStat.Stat(im)
    max_std = max(stat_obj.stddev)
    assert max_std >= min_stddev, f"{png_path}: image appears flat/blank (stddev={stat_obj.stddev})"
    return im


def measure_luminance_stats(png_path: Path) -> dict[str, float]:
    """Compute mean/min/max/stddev relative luminance (0..255) on an offscreen PNG."""
    from PIL import Image, ImageStat

    im = Image.open(png_path).convert("L")
    st = ImageStat.Stat(im)
    return {
        "mean": round(float(st.mean[0]), 2),
        "stddev": round(float(st.stddev[0]), 2),
        "min": float(st.extrema[0][0]),
        "max": float(st.extrema[0][1]),
    }


def assert_frame_delta(png_a: Path, png_b: Path, min_diff_ratio: float = 0.002) -> float:
    """Assert two rendered PNG frames differ meaningfully (proves visual state update)."""
    from PIL import Image, ImageChops

    im_a = Image.open(png_a).convert("RGB")
    im_b = Image.open(png_b).convert("RGB")
    assert im_a.size == im_b.size, f"frame size mismatch: {im_a.size} vs {im_b.size}"
    diff = ImageChops.difference(im_a, im_b)
    hist = diff.convert("L").histogram()
    total = im_a.width * im_a.height
    unchanged = sum(hist[:6])
    changed_ratio = (total - unchanged) / max(1, total)
    assert changed_ratio >= min_diff_ratio, (
        f"frames {png_a.name} and {png_b.name} too similar (changed_ratio={changed_ratio:.5f})"
    )
    return changed_ratio


def assert_pixel_art_crisp(png_path: Path, bg_rgb: tuple[int, int, int], fg_rgb: tuple[int, int, int]) -> None:
    """Assert an upscaled pixel-art render stays crisp without intermediate blurred transition bands."""
    from PIL import Image

    im = Image.open(png_path).convert("RGB")
    pixels = list(im.get_flattened_data()) if hasattr(im, "get_flattened_data") else list(im.getdata())
    # Count pixels that match either pure background, pure foreground, or a tight +/-12 quantization
    # vs pixels smeared into the mid-tone average between bg and fg.
    mid = tuple((bg_rgb[i] + fg_rgb[i]) // 2 for i in range(3))

    def dist(a: tuple[int, int, int], b: tuple[int, int, int]) -> int:
        return abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])

    sharp = sum(1 for p in pixels if dist(p, bg_rgb) <= 24 or dist(p, fg_rgb) <= 24)
    blurry_mid = sum(1 for p in pixels if dist(p, mid) <= 36 and dist(p, bg_rgb) > 40 and dist(p, fg_rgb) > 40)
    sharp_ratio = sharp / max(1, len(pixels))
    blurry_ratio = blurry_mid / max(1, len(pixels))
    assert sharp_ratio >= 0.70, f"expected >=70% crisp pixel-art regions, got {sharp_ratio:.2%}"
    assert blurry_ratio <= 0.10, f"detected anti-aliased/bilinear blur bands ({blurry_ratio:.2%})"


# ---------------------------------------------------------------------------
# Executable PATH Shims (horneroctl, hyprctl, niri, pactl, tesseract)
# ---------------------------------------------------------------------------


def _write_exec(path: Path, body: str) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return path


def write_horneroctl_shim(
    bindir: Path,
    *,
    discover_mode: str = "ok",
    download_mode: str = "ok",
    plugin_entries: list[dict] | None = None,
    eq_status: dict | None = None,
    ocr_text: str = "HORNERO SIGNAL 1994",
    color_hex: str = "#F2AC52",
) -> Path:
    """Write a deterministic Python horneroctl shim that logs all calls and obeys scenarios."""
    cfg = {
        "discover_mode": discover_mode,
        "download_mode": download_mode,
        "plugin_entries": plugin_entries if plugin_entries is not None else [],
        "eq_status": eq_status or {
            "backend": "pipewire",
            "preset": "Flat",
            "studio_bypass": False,
            "bands": [0.0] * 10,
            "balance": 0.0,
            "mono": False,
        },
        "ocr_text": ocr_text,
        "color_hex": color_hex,
    }
    bindir.mkdir(parents=True, exist_ok=True)
    cfg_path = bindir / "horneroctl_shim_cfg.json"
    cfg_path.write_text(json.dumps(cfg), encoding="utf-8")
    script = f"""#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path

cfg = json.loads(Path({json.dumps(str(cfg_path))}).read_text(encoding="utf-8"))
argv = sys.argv[1:]
log_path = os.environ.get("HORNERO_SHIM_LOG", "")
if log_path:
    with open(log_path, "a", encoding="utf-8") as fh:
        fh.write(json.dumps({{"bin": "horneroctl", "argv": argv}}) + "\\n")

as_json = "--json" in argv
clean = [a for a in argv if a != "--json"]

def emit(ok, message, data=None, rc=0):
    if as_json:
        print(json.dumps({{"command": " ".join(clean[:3]), "ok": ok, "message": message, "data": data or {{}}}}))
    else:
        print(message)
    sys.exit(rc)

if clean[:2] == ["wallpaper", "current"]:
    ptr = Path(os.environ.get("XDG_STATE_HOME", "")) / "hornero" / "wallpaper" / "path"
    if ptr.is_file() and ptr.read_text(encoding="utf-8").strip():
        print(ptr.read_text(encoding="utf-8").strip())
        sys.exit(0)
    sys.exit(1)

if clean[:2] == ["wallpaper", "discover"]:
    mode = os.environ.get("HORNERO_SHIM_DISCOVER_MODE", cfg["discover_mode"])
    if mode == "slow":
        time.sleep(1.2)
    if mode == "offline":
        sys.stderr.write("network unreachable (offline)\\n")
        emit(False, "offline: remote discovery unavailable", {{"error": "offline"}}, rc=1)
    if mode == "429":
        sys.stderr.write("HTTP 429 rate limited\\n")
        emit(False, "rate limited (429)", {{"error": "rate_limited"}}, rc=1)
    if mode == "empty":
        emit(True, "0 results", {{"results": json.dumps([])}}, rc=0)
    walls_dir = Path(os.environ.get("HORNERO_WALLPAPERS_DIR", ""))
    local_thumbs = sorted(walls_dir.glob("*.png")) if walls_dir.is_dir() else []
    thumb_a = local_thumbs[0].as_uri() if len(local_thumbs) > 0 else "https://upload.wikimedia.org/patagonia-dawn-thumb.png"
    thumb_b = local_thumbs[1].as_uri() if len(local_thumbs) > 1 else thumb_a
    results = [
        {{
            "id": "wm-patagonia-1",
            "title": "Patagonia Dawn",
            "name": "Patagonia Dawn",
            "source": "wikimedia",
            "url": "https://upload.wikimedia.org/patagonia-dawn.png",
            "thumb_url": thumb_a,
            "width": 3840,
            "height": 2160,
            "author": "Test Author",
            "license": "CC0-1.0",
            "attribution": "Test Author (CC0-1.0)",
            "source_url": "https://commons.wikimedia.org/wiki/File:Patagonia_Dawn.png",
            "tags": "mountain dawn blue"
        }},
        {{
            "id": "wh-bezel-2",
            "title": "Signal Bezel Night",
            "name": "Signal Bezel Night",
            "source": "wallhaven",
            "url": "https://wallhaven.cc/w/test2.png",
            "thumb_url": thumb_b,
            "width": 1920,
            "height": 1080,
            "author": "Hornero Lab",
            "license": "CC-BY-4.0",
            "attribution": "Hornero Lab (CC-BY-4.0)",
            "source_url": "https://wallhaven.cc/w/test2",
            "tags": "retrofuturism dark orange"
        }}
    ]
    if as_json:
        print(json.dumps({{
            "command": "wallpaper discover",
            "ok": True,
            "message": "2 results",
            "results": results,
            "data": {{"schemaVersion": "1", "count": "2", "results": json.dumps(results)}},
        }}))
        sys.exit(0)
    emit(True, "2 results", {{"results": json.dumps(results)}}, rc=0)

if clean[:2] == ["wallpaper", "download"]:
    dmode = os.environ.get("HORNERO_SHIM_DOWNLOAD_MODE", cfg["download_mode"])
    if dmode == "oversized":
        sys.stderr.write("download exceeds 25 MiB limit\\n")
        emit(False, "file exceeds 25 MiB cap", {{"error": "oversized"}}, rc=1)
    if dmode == "bad_mime":
        sys.stderr.write("unexpected content-type text/html\\n")
        emit(False, "rejected non-image MIME text/html", {{"error": "bad_mime"}}, rc=1)
    out_dir = Path(os.environ.get("HORNERO_WALLPAPERS_DIR") or (Path(os.environ.get("HOME", "/tmp")) / "Pictures" / "Wallpapers"))
    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / "downloaded_3840x2160.png"
    # Copy an existing PNG or write a minimal 1x1 PNG
    existing = list(out_dir.glob("*.png"))
    if existing:
        target.write_bytes(existing[0].read_bytes())
    else:
        target.write_bytes(
            b"\\x89PNG\\r\\n\\x1a\\n\\x00\\x00\\x00\\rIHDR\\x00\\x00\\x00\\x01\\x00\\x00\\x00\\x01"
            b"\\x08\\x02\\x00\\x00\\x00\\x90wS\\xde\\x00\\x00\\x00\\x0cIDATx\\x9cc``\\x00\\x00\\x00\\x04\\x00\\x01"
            b"\\x27\\x34\\x27\\x0a\\x00\\x00\\x00\\x00IEND\\xaeB`\\x82"
        )
    if as_json:
        print(json.dumps({{"command": "wallpaper download", "ok": True, "message": "downloaded", "path": str(target), "data": {{"path": str(target)}}}}))
        sys.exit(0)
    emit(True, "downloaded", {{"path": str(target)}}, rc=0)

if clean[:2] == ["plugin", "list"]:
    emit(True, "plugins listed", {{"plugins": json.dumps(cfg["plugin_entries"])}}, rc=0)

if clean[:2] == ["plugin", "composition"]:
    emit(True, "composition ok", {{"schemaVersion": "1", "rootCount": "2"}}, rc=0)

if clean[:2] == ["audio", "eq"]:
    if "status" in clean:
        emit(True, "eq status", {{k: json.dumps(v) if isinstance(v, (list, bool)) else str(v) for k, v in cfg["eq_status"].items()}}, rc=0)
    if "--studio-bypass" in clean or cfg["eq_status"].get("studio_bypass"):
        if "--force" not in clean:
            emit(False, "studio bypass active; pass --force to override", {{"error": "studio-bypass"}}, rc=1)
    emit(True, "eq applied", {{"preset": "Custom"}}, rc=0)

if clean[:2] == ["capture", "ocr-langs"]:
    emit(True, "eng, spa", {{"langs": "eng,spa"}}, rc=0)

if clean[:2] == ["capture", "ocr"]:
    emit(True, cfg["ocr_text"], {{"text": cfg["ocr_text"], "lang": "eng"}}, rc=0)

if clean[:2] == ["capture", "color"]:
    emit(True, cfg["color_hex"], {{"hex": cfg["color_hex"]}}, rc=0)

if clean[:3] == ["hypr", "monitors", "list"]:
    monitors = [
        {{
            "name": "eDP-1",
            "description": "Hornero Virtual Panel",
            "width": 1920,
            "height": 1080,
            "refreshRate": 60.0,
            "x": 0,
            "y": 0,
            "scale": 1.0,
            "transform": 0,
            "disabled": False,
            "focused": True,
            "availableModes": ["1920x1080@60.00Hz", "1280x720@60.00Hz"]
        }}
    ]
    print(json.dumps(monitors))
    sys.exit(0)

if clean[:3] == ["hardware", "brightness", "status"]:
    emit(True, "brightness ok", {{"percent": "75", "available": "true"}}, rc=0)

if clean[:2] == ["capture", "status"]:
    emit(True, "Capture ready", {{
        "screenshot_backend_name": "grim",
        "screenshot_backend": "grim",
        "screenshot_backend_present": "true",
        "recorder_backend": "wl-screenrec",
        "recorder_backend_present": "false",
        "recorder_running": "false",
        "recorder_paused": "false",
        "recorder_current_file": "",
        "pictures_dir": "",
        "recordings_dir": "",
        "clipboard_copyq_present": "false",
        "clipboard_cliphist_present": "false",
        "clipboard_wl_paste_present": "true",
    }}, rc=0)

if clean[:3] == ["studio", "routing", "status"]:
    emit(True, "routing status", {{"available": "false", "streams": "[]", "sinks": "[]"}}, rc=0)

if clean[:3] == ["appearance", "theme", "list"]:
    print("[]")
    sys.exit(0)

if clean[:3] == ["appearance", "theme", "apply"]:
    emit(True, "theme applied", {{"id": clean[3] if len(clean) > 3 else "hornero-signal-night"}}, rc=0)

if clean[:2] == ["appearance", "status"]:
    emit(True, "appearance ok", {{"theme": "hornero-signal-night", "mode": "dark"}}, rc=0)

emit(True, "shim ok", {{"args": " ".join(clean)}}, rc=0)
"""
    return _write_exec(bindir / "horneroctl", script)


def write_hyprctl_shim(bindir: Path, monitors: list[dict] | None = None) -> Path:
    """Write a fake hyprctl executable recording batch/dispatch commands."""
    mon_data = monitors or [
        {"id": 0, "name": "eDP-1", "width": 1920, "height": 1080, "refreshRate": 60.0, "x": 0, "y": 0, "scale": 1.0, "transform": 0, "focused": True, "disabled": False}
    ]
    script = f"""#!/usr/bin/env python3
import json, os, sys
argv = sys.argv[1:]
log_path = os.environ.get("HORNERO_SHIM_LOG", "")
if log_path:
    with open(log_path, "a", encoding="utf-8") as fh:
        fh.write(json.dumps({{"bin": "hyprctl", "argv": argv}}) + "\\n")
if argv == ["-j", "clients"]:
    print(json.dumps([{{"address": "0xdeadbeef", "class": "org.hornero.Settings", "title": "Hornero Settings"}}]))
elif argv == ["binds", "-j"]:
    print(json.dumps([{{"modmask": 64, "key": "Space", "dispatcher": "exec", "arg": "qs ipc call drawers toggle launcher"}}]))
elif argv == ["-j", "monitors"]:
    print(json.dumps({json.dumps(mon_data)}))
else:
    print("ok")
"""
    return _write_exec(bindir / "hyprctl", script)


def write_niri_shim(
    bindir: Path,
    *,
    outputs: dict | None = None,
    workspaces: list[dict] | None = None,
    windows: list[dict] | None = None,
    casts: list[dict] | None = None,
) -> Path:
    """Write a deterministic `niri` CLI shim supporting `msg --json event-stream` and `outputs`."""
    out_data = outputs if outputs is not None else {
        "DP-1": {
            "name": "DP-1",
            "modes": [{"width": 1920, "height": 1080, "refresh_rate": 60000}],
            "current_mode": 0,
            "logical": {"x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1.0},
        }
    }
    ws_data = workspaces or [
        {"id": 10, "idx": 1, "name": "term", "output": "DP-1", "is_active": True, "is_focused": True},
        {"id": 11, "idx": 2, "name": "web", "output": "DP-1", "is_active": False, "is_focused": False},
    ]
    win_data = windows or [
        {"id": 101, "title": "kitty", "app_id": "kitty", "workspace_id": 10, "is_focused": True, "is_floating": False}
    ]
    cast_data = casts if casts is not None else [{"stream_id": 1, "is_active": True}]
    cfg_path = bindir / "niri_shim_cfg.json"
    cfg_path.write_text(json.dumps({
        "outputs": out_data,
        "workspaces": ws_data,
        "windows": win_data,
        "casts": cast_data,
    }), encoding="utf-8")
    script = f"""#!/usr/bin/env python3
import json, os, signal, sys, time
from pathlib import Path

cfg = json.loads(Path({json.dumps(str(cfg_path))}).read_text(encoding="utf-8"))
argv = sys.argv[1:]
log_path = os.environ.get("HORNERO_SHIM_LOG", "")
if log_path:
    with open(log_path, "a", encoding="utf-8") as fh:
        fh.write(json.dumps({{"bin": "niri", "argv": argv}}) + "\\n")

if argv[:3] == ["msg", "--json", "outputs"]:
    print(json.dumps(cfg["outputs"]))
    sys.exit(0)

if argv[:3] == ["msg", "--json", "event-stream"]:
    print(json.dumps({{"WorkspacesChanged": {{"workspaces": cfg["workspaces"]}}}}), flush=True)
    print(json.dumps({{"WindowsChanged": {{"windows": cfg["windows"]}}}}), flush=True)
    print(json.dumps({{"CastsChanged": {{"casts": cfg["casts"]}}}}), flush=True)
    print(json.dumps({{"KeyboardLayoutsChanged": {{"keyboard_layouts": {{"names": ["English (US)", "Spanish (Latin American)"], "current_idx": 0}}}}}}), flush=True)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    while True:
        time.sleep(0.5)

print(json.dumps({{"Ok": "Handled"}}))
"""
    return _write_exec(bindir / "niri", script)


def write_tesseract_and_pactl_shims(bindir: Path) -> None:
    """Write deterministic tesseract & pactl/wpctl shims for offline E2E runs."""
    write_tesseract = """#!/usr/bin/env python3
import sys
if "--list-langs" in sys.argv:
    print("List of available languages in (/usr/share/tessdata/) (2):")
    print("eng")
    print("spa")
else:
    print("HORNERO SIGNAL 1994")
"""
    _write_exec(bindir / "tesseract", write_tesseract)
    _write_exec(bindir / "pactl", "#!/usr/bin/env bash\necho 'Sink #0'\n")
    _write_exec(bindir / "wpctl", "#!/usr/bin/env bash\necho 'Volume: 0.65'\n")


class MockNiriSocketServer:
    """Fake UNIX domain socket server mimicking Niri's JSON IPC reply channel."""

    def __init__(self, socket_path: Path | None = None, reply: dict | None = None) -> None:
        import uuid

        if socket_path is None or len(str(socket_path)) > 95:
            rt_base = Path.home() / ".cache" / "h_e2e_rt"
            rt_base.mkdir(parents=True, exist_ok=True)
            self.socket_path = rt_base / f"ns-{uuid.uuid4().hex[:8]}.sock"
        else:
            self.socket_path = socket_path
        self.reply = reply or {"Ok": "Handled"}
        self.requests: list[str] = []
        self._sock: socket.socket | None = None
        self._thread: threading.Thread | None = None
        self._stop = threading.Event()

    def __enter__(self) -> "MockNiriSocketServer":
        self.socket_path.parent.mkdir(parents=True, exist_ok=True)
        if self.socket_path.exists():
            self.socket_path.unlink()
        self._sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self._sock.bind(str(self.socket_path))
        self._sock.listen(8)
        self._sock.settimeout(0.1)
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()
        return self

    def _serve(self) -> None:
        assert self._sock is not None
        while not self._stop.is_set():
            try:
                conn, _ = self._sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            with conn:
                data = conn.recv(4096).decode("utf-8", errors="replace").strip()
                if data:
                    self.requests.append(data)
                conn.sendall((json.dumps(self.reply) + "\n").encode("utf-8"))

    def __exit__(self, *args) -> None:
        self._stop.set()
        if self._sock is not None:
            try:
                self._sock.close()
            except OSError:
                pass
        if self._thread is not None:
            self._thread.join(timeout=1.5)
        if self.socket_path.exists():
            try:
                self.socket_path.unlink()
            except OSError:
                pass
