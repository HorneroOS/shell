pragma ComponentBehavior: Bound

import qs.components
import qs.components.images
import qs.components.motion
import qs.services
import qs.config
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects

// Lock surface: blurred wallpaper under a `ground` scrim, then the Bezel
// composition. Show = the background fades in, content follows (the clock
// carries its own one-time reveal). Unlock = everything fades out with
// `exit`; no spin, no scale morph. With high contrast the wallpaper is
// dropped for solid `ground`.
WlSessionLockSurface {
    id: root

    required property WlSessionLock lock
    required property Pam pam

    readonly property alias unlocking: unlockAnim.running

    signal focusEntryRequested

    color: Signal.palette.ground

    Connections {
        target: root.pam

        function onAuthenticationSucceeded(): void {
            initAnim.stop();
            contentInitAnim.stop();
            unlockAnim.restart();
        }
    }

    SequentialAnimation {
        id: unlockAnim

        ParallelAnimation {
            FadeAnim {
                target: content
                leaving: true
                to: 0
            }
            FadeAnim {
                target: background
                leaving: true
                to: 0
                duration: Choreography.animated ? Choreography.extended : Choreography.fade
            }
        }
        PropertyAction {
            target: root.lock
            property: "locked"
            value: false
        }
    }

    FadeAnim {
        id: initAnim

        running: true
        target: background
        to: 1
        duration: Choreography.animated ? Choreography.extended : Choreography.fadeIn
    }

    FadeAnim {
        id: contentInitAnim

        running: true
        target: content
        to: 1
        duration: Choreography.animated ? Choreography.medium : Choreography.fadeIn
    }

    Item {
        id: background

        anchors.fill: parent
        opacity: 0

        Loader {
            anchors.fill: parent
            active: !Config.appearance.highContrast

            sourceComponent: CachingImage {
                path: Wallpapers.wallpaperForScreen(root.screen?.name ?? "") || Wallpapers.current

                layer.enabled: Config.lock.blurWallpaper
                layer.effect: MultiEffect {
                    autoPaddingEnabled: false
                    blurEnabled: Config.lock.blurWallpaper
                    blur: 1
                    blurMax: 64
                    blurMultiplier: 1
                }
            }
        }

        // Text sits on this scrim, not on the wallpaper: the clock and
        // sign-in module keep AA contrast over any image.
        Rectangle {
            anchors.fill: parent
            color: Signal.palette.ground
            // Respect both the user's lock scrim opacity and the per-surface
            // transparency element alpha (always opaque in High Contrast).
            opacity: Config.appearance.highContrast ? 1 : Math.max(0.0, Math.min(0.85, Config.lock.scrimOpacity * (Signal.transparency.enabled ? Signal.elementAlpha("lock") : 1)))
        }
    }

    Content {
        id: content

        anchors.fill: parent
        lock: root
        opacity: 0
    }
}
