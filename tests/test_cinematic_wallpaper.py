"""Tests for Wave 2A: Cinematic Wallpaper Gallery, FloatingToolbar, and GPU transitions."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_wallpaper_gpu_shader_lifecycle_and_reduced_motion():
    wp = _read("modules/background/Wallpaper.qml")
    service = _read("services/Wallpapers.qml")

    assert "wallpapertransition.frag.qsb" in wp
    assert "ShaderEffect" in wp and "ShaderEffectSource" in wp
    assert "function setTransitionOrigin(nx: real, ny: real): void" in service
    assert "Config.background.wallpaperTransition" in wp
    assert "Config.background.wallpaperTransitionOrigin" in wp
    for mode in ('"circular"', '"diagonal"', '"aperture"', '"crossfade"', '"scanline"'):
        assert mode in wp
    for origin in ('"center"', '"thumbnail"'):
        assert origin in wp

    # Pre-loads next wallpaper before starting transition.
    assert "if (item && item.isReady)" in wp
    assert "root._beginTransition(img)" in wp
    assert "root._beginTransition(animImg)" in wp
    assert "root._beginTransition(vidRoot)" in wp

    # Destroys active ShaderEffect and outgoing item immediately on completion.
    assert "Appearance.anim.wallpaperRevealMs" in wp
    assert "Appearance.anim.curves.enter" in wp
    assert "Appearance.anim.curves.sweep" in wp
    assert "onFinished: root._finishTransition(fx)" in wp
    assert "onFinished: root._finishTransition(fadeHolder)" in wp
    assert "oldFx.destroy()" in wp
    assert "_destroyLayerItem(oldOut)" in wp

    # Reduced motion skips shader and uses 90 ms fade.
    assert "Appearance.anim.reduced" in wp
    assert "reducedFadeComp" in wp
    assert "Appearance.anim.durations.fade" in wp

    # Coordinates with dynamic theming transitions.
    assert "Signal.transitionActive" in wp
    assert "ChromaticPreview.applying" in wp


def test_wallpaper_gallery_host_ipc_lazyloader_and_shell_registration():
    shell = _read("shell.qml")
    host = _read("modules/wallpaper/WallpaperGalleryHost.qml")
    service = _read("services/Wallpapers.qml")
    ipc_doc = _read("docs/IPC.md")

    assert 'import "modules/wallpaper"' in shell
    assert "WallpaperGalleryHost {}" in shell
    assert "LazyLoader {" in host
    assert "active: root.open" in host

    assert 'IpcHandler {\n        target: "wallpaper"' in host
    assert "IpcHandler" not in service
    assert "Signal" not in service and "ImageAnalyser" not in service

    for fn in ("get()", "set(path: string)", "list()", "toggle()", "open()", "close()", "next()", "prev()", "random()", "status()"):
        assert f"function {fn}" in host

    assert "modules/wallpaper/WallpaperGalleryHost.qml" in ipc_doc
    for fn in ("toggle()", "open()", "close()", "next()", "prev()", "random()", "status()"):
        assert fn in ipc_doc


def test_carousel_card_fixed_source_size_and_parallelogram_shader():
    card = _read("modules/wallpaper/CarouselCard.qml")

    assert "parallelogrammask.frag.qsb" in card
    assert "Choreography.morph" in card
    assert "sourceSize: Qt.size(Math.round(card.cardWidth * 1.2 * card.dpr), Math.round(card.cardHeight * 1.2 * card.dpr))" in card
    assert "asynchronous: true" in card
    assert "fillMode: Image.PreserveAspectCrop" in card

    # Inner Image must lock width/height to fixed card dimensions, while outer scale/z animate.
    assert "width: card.cardWidth" in card
    assert "height: card.cardHeight" in card
    assert "Behavior on scale" in card
    assert "absDistance < 0.5 ? 10 : (absDistance < 1.5 ? 5 : 2)" in card
    assert "0.86 + 0.30 * focusProximity" in card and "0.72 + 0.14 * peripheralProximity" in card
    assert "CachingImage" not in card


def test_gallery_window_and_floating_toolbar_controls_and_offline_discovery():
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    bar = _read("modules/wallpaper/FloatingToolbar.qml")
    svc = _read("modules/wallpaper/DiscoverService.qml")

    # Dynamic expansion/contraction without reserving permanent width for collapsed controls.
    assert "Behavior on implicitWidth" in bar
    assert 'kind: "settleFast"' in bar
    assert "implicitWidth: openBox ? 210 : 0" in bar
    assert "implicitWidth: toolbar.colorExpanded ?" in bar

    # Required toolbar controls.
    for label in ('qsTr("Local")', 'qsTr("Favorites")', 'qsTr("Discover")', 'qsTr("Carousel")', 'qsTr("Grid")', 'qsTr("List")', 'qsTr("1080p+")', 'qsTr("4K+")'):
        assert label in bar
    assert "Wallpapers.toggleSlideshow()" in win
    assert "Wallpapers.slideshowEnabled" in bar
    assert "cycleMonitor()" in win
    assert "cycleTransition()" in win

    # Keyboard & pointer navigation.
    for key in ("Key_Left", "Key_Right", "Key_Home", "Key_End", "Key_Return", "Key_F", "Key_R", "Key_G", "Key_L", "Key_Slash", "Key_Escape"):
        assert key in win
    assert "WheelHandler" in win
    assert "Wallpapers.setTransitionOrigin(nx, ny)" in win

    # Offline-safe remote discovery extracted to DiscoverService.qml, only runs on explicit search submit and supports cancellation/retry.
    assert "DiscoverService {" in win
    assert '"horneroctl", "--json", "wallpaper", "discover"' in svc
    assert '"horneroctl", "--json", "wallpaper", "download", "--yes"' in svc
    assert "discoverProc.running = false" in svc
    assert "retryDiscoverRequested" in bar and "Retry" in bar
    assert "cancelDiscoverRequested" in bar and "Cancel" in bar
    assert "Component.onCompleted:" in win
    comp_block = win.split("Component.onCompleted:", 1)[1].split("Component.onDestruction:", 1)[0]
    assert "submitDiscover" not in comp_block and "discoverService.search" not in comp_block


def test_wallpaper_grid_no_hardcoded_1000ms_and_background_section_cta():
    grid = _read("modules/controlcenter/components/WallpaperGrid.qml")
    bg_sec = _read("modules/controlcenter/appearance/sections/BackgroundSection.qml")

    assert not re.search(r"duration:\s*1000\b", grid), "WallpaperGrid.qml must not hardcode duration: 1000"
    assert "FadeAnim" in grid
    assert "Choreography.brief" in grid
    assert 'qsTr("Open Cinematic Gallery")' in bg_sec
    assert "Wallpapers.openGallery()" in bg_sec
