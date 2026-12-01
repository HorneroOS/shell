// QtTest behavioral & keyboard E2E suite for Hornero.PluginKit surfaces (#M4).
// Executed via /usr/lib/qt6/bin/qmltestrunner with QT_QPA_PLATFORM=offscreen.
import QtQuick
import QtTest
import Hornero.PluginKit
import qs.config
import qs.services

Item {
    id: root
    width: 640
    height: 480

    property int buttonClicks: 0
    property int disabledClicks: 0
    property real sliderLastModified: -1

    Column {
        id: kitCol
        spacing: 8

        UiSlider {
            id: volSlider
            accessibleName: "Master Volume"
            from: 0
            to: 100
            value: 50
            width: 240
            onMoved: root.sliderLastModified = value
        }

        UiToggle {
            id: eqMonoToggle
            text: "Mono Mix"
            accessibleName: "Mono Mix"
            value: false
        }

        UiButton {
            id: confirmBtn
            text: "Keep changes"
            accessibleName: "Keep changes"
            onClicked: root.buttonClicks++
        }

        UiButton {
            id: disabledBtn
            text: "Locked action"
            accessibleName: "Locked action"
            enabled: false
            onClicked: root.disabledClicks++
        }

        UiSpinBox {
            id: eqPreampSpin
            accessibleName: "EQ Preamp"
            from: -12
            to: 12
            value: 0
        }

        UiMetric {
            id: unavailableMetric
            label: "VRAM"
            value: ""
            available: false
        }

        UiMetric {
            id: activeMetric
            label: "Temp"
            value: "48"
            unit: "°C"
            available: true
        }
    }

    TestCase {
        name: "LivingSurfacesE2E"
        when: windowShown

        function test_pluginkit_keyboard_slider_toggle_and_buttons() {
            root.buttonClicks = 0;
            root.disabledClicks = 0;
            volSlider.value = 50;
            volSlider.forceActiveFocus();
            verify(volSlider.activeFocus);
            keyClick(Qt.Key_Right);
            compare(volSlider.value, 55);
            compare(root.sliderLastModified, 55);
            keyClick(Qt.Key_Home);
            compare(volSlider.value, 0);
            keyClick(Qt.Key_End);
            compare(volSlider.value, 100);

            eqMonoToggle.value = false;
            eqMonoToggle.forceActiveFocus();
            keyClick(Qt.Key_Space);
            verify(eqMonoToggle.value);
            keyClick(Qt.Key_Space);
            verify(!eqMonoToggle.value);

            confirmBtn.forceActiveFocus();
            keyClick(Qt.Key_Space);
            compare(root.buttonClicks, 1);

            mouseClick(disabledBtn);
            compare(root.disabledClicks, 0);
        }

        function test_pluginkit_spinbox_bounds_and_metric_honesty() {
            eqPreampSpin.value = 11;
            eqPreampSpin.forceActiveFocus();
            keyClick(Qt.Key_Up);
            compare(eqPreampSpin.value, 12);
            keyClick(Qt.Key_Up);
            compare(eqPreampSpin.value, 12, "SpinBox must clamp at upper bound 12");

            eqPreampSpin.value = -11;
            keyClick(Qt.Key_Down);
            compare(eqPreampSpin.value, -12);
            keyClick(Qt.Key_Down);
            compare(eqPreampSpin.value, -12, "SpinBox must clamp at lower bound -12");

            compare(unavailableMetric.available, false);
            compare(activeMetric.available, true);
        }

        function test_pluginkit_theme_motion_inheritance_and_glow_budget() {
            Appearance.stubReduced = false;
            verify(!Theme.reducedMotion);
            verify(Theme.duration("medium") > 0);

            Appearance.stubReduced = true;
            verify(Theme.reducedMotion);
            compare(Theme.duration("medium"), 0);
            verify(Theme.duration("fade") <= 90);
            Appearance.stubReduced = false;

            ExperienceBridge.mode = "signal";
            Signal.light = false;
            verify(ExperienceBridge.glow);
            verify(ExperienceBridge.acquireGlow("e2e-a", 0));
            verify(ExperienceBridge.acquireGlow("e2e-b", 0));
            verify(ExperienceBridge.acquireGlow("e2e-c", 0));
            verify(!ExperienceBridge.acquireGlow("e2e-d", 0), "Glow budget must cap at 3");
            ExperienceBridge.releaseGlow("e2e-a");
            ExperienceBridge.releaseGlow("e2e-b");
            ExperienceBridge.releaseGlow("e2e-c");
            ExperienceBridge.mode = "everyday";
        }
    }
}
