// Keyboard-only QA fixture for the PluginKit accessibility contract
// (#376). Run offscreen by tests/test_pluginkit_ui.py with the REAL
// PluginKit Theme over stub shell modules (tests/pluginkit_harness.py:
// stub Appearance exposes stubReduced/stubScale to drive motion).
// This proves the QML-level contract only: real compositor focus
// grabs and AT-SPI announcements are NOT covered here.
import QtQuick
import QtTest
import Hornero.PluginKit
import qs.config
import qs.services

Item {
    id: win
    width: 480; height: 360
    property int clicks: 0
    property int popClicks: 0

    Column {
        anchors.fill: parent
        spacing: 8
        UiButton {
            id: btn
            text: "Refresh"
            accessibleName: "Refresh data"
            tooltipText: "Reload data"
            onClicked: win.clicks++
        }
        UiToggle {
            id: tog
            text: "Enabled"
            accessibleName: "Enabled toggle"
        }
        UiToggle {
            id: bareTog
            text: ""
            accessibleName: "Bare toggle"
        }
        UiSlider {
            id: sld
            accessibleName: "Level"
            from: 0; to: 100; value: 50
            width: 220
        }
        UiButton {
            id: disabledBtn
            text: "Disabled"
            enabled: false
        }
        UiButton {
            id: trigger
            text: "More"
            accessibleName: "More details"
            onClicked: pop.toggle()
        }
    }
    UiPopover {
        id: pop
        target: trigger
        accessibleName: "Details panel"
        Column {
            spacing: 6
            UiButton {
                id: popBtn
                text: "Apply"
                onClicked: { win.popClicks++; pop.close() }
            }
            UiToggle {
                id: popTog
                text: "Inner"
            }
        }
    }

    TestCase {
        name: "PluginKitKeyboard"
        when: windowShown

        function test_accessible_names_and_tab_stops() {
            compare(btn.Accessible.name, "Refresh data")
            compare(btn.Accessible.role, Accessible.Button)
            compare(btn.Accessible.description, "Reload data")
            compare(tog.Accessible.name, "Enabled toggle")
            compare(tog.Accessible.role, Accessible.CheckBox)
            compare(sld.Accessible.name, "Level")
            compare(sld.Accessible.role, Accessible.Slider)
            verify(btn.activeFocusOnTab, "UiButton is a tab stop while enabled")
            verify(tog.activeFocusOnTab, "UiToggle is a tab stop while enabled")
            verify(sld.activeFocusOnTab, "UiSlider is a tab stop while enabled")
            verify(!disabledBtn.activeFocusOnTab, "disabled control is not a tab stop")
            verify(tog.height >= 24, "UiToggle meets >=24px WCAG 2.5.8 target floor")
            verify(bareTog.height >= 24, "Empty-label UiToggle meets >=24px WCAG 2.5.8 target floor")
            verify(sld.height >= 24, "UiSlider meets >=24px WCAG 2.5.8 target floor")
        }

        function test_button_and_toggle_keys() {
            win.clicks = 0
            btn.forceActiveFocus()
            verify(btn.activeFocus)
            keyClick(Qt.Key_Space)
            compare(win.clicks, 1, "Space activates UiButton")
            keyClick(Qt.Key_Return)
            compare(win.clicks, 2, "Return activates UiButton")
            keyClick(Qt.Key_Enter)
            compare(win.clicks, 3, "Enter activates UiButton")

            keyClick(Qt.Key_Tab)
            verify(tog.activeFocus, "Tab follows declaration order btn -> tog")
            const was = tog.checked
            keyClick(Qt.Key_Space)
            verify(tog.checked !== was, "Space toggles UiToggle")
            keyClick(Qt.Key_Return)
            verify(tog.checked === was, "Return toggles UiToggle")
        }

        function test_slider_keys() {
            sld.value = 50
            sld.forceActiveFocus()
            verify(sld.activeFocus)
            keyClick(Qt.Key_Right)
            compare(sld.value, 55, "Right steps by range/20")
            keyClick(Qt.Key_Left)
            compare(sld.value, 50, "Left steps back")
            keyClick(Qt.Key_PageUp)
            compare(sld.value, 60, "PageUp steps by range/10")
            keyClick(Qt.Key_PageDown)
            compare(sld.value, 50, "PageDown steps back")
            keyClick(Qt.Key_Home)
            compare(sld.value, 0, "Home jumps to minimum")
            keyClick(Qt.Key_End)
            compare(sld.value, 100, "End jumps to maximum")
        }

        function test_popover_keyboard_flow() {
            trigger.forceActiveFocus()
            verify(trigger.activeFocus)
            keyClick(Qt.Key_Space)
            tryCompare(pop, "opened", true)
            wait(200)
            verify(popBtn.activeFocus, "initial focus moves to first popover control")
            keyClick(Qt.Key_Tab)
            verify(popTog.activeFocus, "Tab moves inside the popover")
            keyClick(Qt.Key_Escape)
            tryCompare(pop, "opened", false)
            wait(450)
            verify(trigger.activeFocus, "Escape returns focus to the trigger")

            keyClick(Qt.Key_Space)
            tryCompare(pop, "opened", true)
            wait(200)
            verify(popBtn.activeFocus, "reopen focuses first control again")
            keyClick(Qt.Key_Space)
            tryCompare(pop, "opened", false)
            wait(450)
            verify(trigger.activeFocus, "closing from inside returns focus to the trigger")
        }

        function test_theme_chromatic_api() {
            Signal.chromatic = null
            compare(Theme.chromatic, null, "curated themes report no chromatic status")
            Signal.chromatic = {"active": true, "variant": "balanced", "mode": "dark", "seeds": ["#D98A3A"], "fingerprint": "sha256:x"}
            compare(Theme.chromatic.variant, "balanced")
            verify(!("path" in Theme.chromatic), "status never carries a path")
            const r = Theme.revision
            Signal.paletteRevision = r + 1
            compare(Theme.revision, r + 1, "revision follows settled palette changes")
            verify(Theme.contrast("#000000", "#FFFFFF") > 20.9)
            compare(Theme.contrast("#808080", "#808080"), 1)
            const fixed = Theme.ensureContrast("#777777", "#808080", 4.5)
            verify(Theme.contrast(fixed, "#808080") >= 4.5, "ensureContrast reaches the floor")
            compare(String(Theme.ensureContrast("#FFFFFF", "#000000", 4.5)).toLowerCase(), "#ffffff", "passing colours are untouched")
        }

        function test_reduced_motion_inheritance() {
            Appearance.stubReduced = false
            Appearance.stubScale = 1
            Appearance.stubProfile = "balanced"
            Appearance.anim.level = "standard"
            compare(Theme.duration("short"), 160)
            compare(Theme.reducedMotion, false)
            compare(Theme.spatial, true)
            compare(Theme.motionProfile, "balanced")
            compare(Theme.ambientIntensity, 0.6)
            compare(Theme.ambientActive, true)
            compare(Theme.effectiveDuration(100), 100)
            compare(Theme.effectiveTravel(16), 16)

            Appearance.stubScale = 0.5
            compare(Theme.duration("short"), 80, "host animation scale applies")
            compare(Theme.effectiveDuration(100), 50)

            // Focus mode (reduced level): non-zero scaled motion, spatial disabled, reducedMotion stays false.
            Appearance.stubScale = 1
            Appearance.anim.level = "reduced"
            compare(Theme.motionLevel, "reduced")
            compare(Theme.reducedMotion, false)
            compare(Theme.animated, true)
            compare(Theme.spatial, false)
            compare(Theme.ambientIntensity, 0.0)
            compare(Theme.ambientActive, false)
            compare(Theme.duration("settle"), 160)
            compare(Theme.duration("settleFast"), 110)
            compare(Theme.effectiveDuration(100), 50)
            compare(Theme.effectiveTravel(16), 4)
            compare(Theme.effectiveTravel(-16), -4)

            // Focus + Expressive keeps ambient disabled and travel clamped.
            Appearance.stubProfile = "expressive"
            compare(Theme.motionLevel, "reduced")
            compare(Theme.ambientIntensity, 0.0)
            compare(Theme.ambientActive, false)
            compare(Theme.duration("fade"), 52)
            compare(Theme.duration("short"), 92)
            compare(Theme.effectiveTravel(-16), -4)

            // Performance profile: reduced level, 0.6x scale (no double-halving), ambient off.
            Appearance.anim.level = "standard"
            Appearance.stubProfile = "performance"
            compare(Theme.motionLevel, "reduced")
            compare(Theme.reducedMotion, false)
            compare(Theme.spatial, false)
            compare(Theme.ambientIntensity, 0.0)
            compare(Theme.ambientActive, false)
            compare(Theme.duration("settle"), 192)
            compare(Theme.duration("settleFast"), 132)
            compare(Theme.effectiveDuration(100), 60)
            compare(Theme.effectiveTravel(16), 4)
            compare(Theme.effectiveTravel(-16), -4)

            // Expressive profile: full level, 1.15x scale, full ambient.
            Appearance.stubProfile = "expressive"
            compare(Theme.motionLevel, "full")
            compare(Theme.spatial, true)
            compare(Theme.ambientIntensity, 1.0)
            compare(Theme.ambientActive, true)
            compare(Theme.effectiveDuration(100), 115)
            compare(Theme.effectiveTravel(16), 16)

            // Gaming lock (level = "off"): reports reducedMotion=true, motionProfile="reduced".
            Appearance.anim.level = "off"
            compare(Theme.motionLevel, "off")
            compare(Theme.motionProfile, "reduced")
            compare(Theme.reducedMotion, true)
            compare(Theme.animated, false)
            compare(Theme.ambientActive, false)
            compare(Theme.effectiveDuration(100), 0)
            compare(Theme.effectiveTravel(16), 0)

            Appearance.anim.level = "standard"
            Appearance.stubProfile = "balanced"
            Appearance.stubReduced = true
            compare(Theme.duration("short"), 0, "reduced motion zeroes durations")
            compare(Theme.duration("fade"), 90, "opacity fades stay at most 90 ms")
            compare(Theme.motionLevel, "off")
            compare(Theme.reducedMotion, true)
            compare(Theme.effectiveTravel(16), 0)
            verify(!Theme.glowEnabled, "no glow with reduced motion")
            Appearance.stubReduced = false
            Appearance.stubScale = 1
        }
    }
}
