"""M2.2 item 3: CC0 discovery UI + safe thumbnail proxy wiring."""

import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _extract(qml: str, name: str) -> str:
    m = re.search(rf"function\s+{re.escape(name)}\s*\((?P<args>[^)]*)\)\s*:\s*\w+\s*\{{", qml)
    assert m, name
    start, depth, idx = m.end() - 1, 0, m.end() - 1
    while idx < len(qml):
        if qml[idx] == "{":
            depth += 1
        elif qml[idx] == "}":
            depth -= 1
            if depth == 0:
                args = ", ".join(a.split(":", 1)[0].strip() for a in m.group("args").split(",") if a.strip())
                return f"function {name}({args}) {qml[start:idx+1]}"
        idx += 1
    raise AssertionError(name)


def test_cc0_sources_and_license():
    svc = _read("modules/wallpaper/DiscoverService.qml")
    for sid in ("aic", "nasa", "met", "all"):
        assert f'{{ id: "{sid}"' in svc
    assert "CC0 1.0" in svc and "sourceLicense" in svc
    bar = _read("modules/wallpaper/FloatingToolbar.qml")
    assert "discoverSourceLicense" in bar
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    assert "discoverSourceLicense: discoverService.sourceLicense" in win


def test_thumb_proxy_only_local_and_allowlist():
    svc = _read("modules/wallpaper/DiscoverService.qml")
    assert '"wallpaper", "thumb"' in svc
    assert '"--yes"' not in svc.split('"wallpaper", "thumb"')[1].split("]")[0]
    card = _read("modules/wallpaper/CarouselCard.qml")
    remote = card.split("readonly property string thumbSource:")[1].split("readonly property real dpr")[0]
    assert "proxiedThumbSource" in remote and "thumbUrl" not in remote and "modelData?.url" not in remote
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    assert win.count("discoverService.thumbLocalSource(") >= 3
    assert "return modelData?.thumbUrl" not in win


def test_incremental_cancel_retry_offline_honest():
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    assert "id: discoverDebounce" in win and "interval: 400" in win
    bar = _read("modules/wallpaper/FloatingToolbar.qml")
    assert "cancelDiscoverRequested" in bar and "retryDiscoverRequested" in bar
    svc = _read("modules/wallpaper/DiscoverService.qml")
    assert "cancelAll" in svc and "_thumbQueue = []" in svc


def test_thumb_helpers_and_envelope_in_node():
    node = shutil.which("node")
    if not node:
        pytest.skip("node required")
    helpers = _read("modules/wallpaper/discoverhelpers.js").replace(".pragma library", "", 1)
    svc = _read("modules/wallpaper/DiscoverService.qml")
    fn = _extract(svc, "parseThumbEnvelope")
    driver = """
const qsTr = s => s;
if (!isAllowlistedThumbUrl("https://www.artic.edu/iiif/2/1/full/640,/0/default.jpg")) throw new Error("aic");
if (!isAllowlistedThumbUrl("https://images-assets.nasa.gov/image/x/x~thumb.jpg")) throw new Error("nasa");
if (!isAllowlistedThumbUrl("https://images.metmuseum.org/CRDImages/ep/original/1.jpg")) throw new Error("met");
if (isAllowlistedThumbUrl("https://evil.example.com/x.jpg")) throw new Error("evil allowed");
if (isAllowlistedThumbUrl("http://www.artic.edu/x.jpg")) throw new Error("http allowed");
const ok = parseThumbEnvelope(JSON.stringify({ok:true,data:{path:"/home/u/.cache/hornero/wallpaper-thumbs/ab.jpg"}}));
if (!ok.ok || !ok.path.endsWith("ab.jpg")) throw new Error("envelope");
if (parseThumbEnvelope(JSON.stringify({ok:true,data:{path:"https://evil/x.jpg"}})).ok) throw new Error("remote path");
console.log("OK");
"""
    res = subprocess.run([node, "-e", f"{helpers}\n{fn}\n{driver}"], check=True, capture_output=True, text=True)
    assert res.stdout.strip() == "OK"
