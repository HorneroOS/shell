pragma ComponentBehavior: Bound

import qs.components
import qs.components.atmosphere
import qs.components.controls
import qs.components.images
import qs.components.motion
import qs.services
import qs.config
import qs.utils
import qs.modules.instruments as Instruments
import Quickshell
import QtQuick
import QtQuick.Layouts

// Lock composition core: display clock + non-deletable sign-in module.
// Supports all 5 Signal Edition lock layouts ("signal-classic", "editorial-left",
// "minimal-center", "cinema-bottom", "split-studio") while preserving one single
// PAM-bound unlock input that is always visible, enabled, and keyboard-focusable.
Item {
    id: root

    required property var lock
    property string activeLayout: "signal-classic"
    property real clockScale: Math.max(0.75, Math.min(1.5, Config.lock.clockScale ?? 1.0))

    readonly property real centerScale: Math.min(1, (lock.screen?.height ?? 1440) / 1440)
    // The sign-in module is the interactive centre of the screen: at least
    // 520 px of column (a 468 px module) even on a 1080p display.
    readonly property int centerWidth: Math.max(520, Config.lock.sizes.centerWidth * centerScale)
    readonly property real clampedClockScale: Math.max(0.75, Math.min(1.5, root.clockScale))
    readonly property real clockSize: Appearance.font.size.display * 2.4 * centerScale * clampedClockScale
    readonly property string userName: Quickshell.env("USER") ?? ""

    readonly property bool isEditorialLeft: activeLayout === "editorial-left"
    readonly property bool isMinimalCenter: activeLayout === "minimal-center"
    readonly property bool isCinemaBottom: activeLayout === "cinema-bottom"
    readonly property bool isSplitStudio: activeLayout === "split-studio"
    readonly property bool leftAlignedClock: isEditorialLeft || isCinemaBottom

    readonly property real edgeMargin: Appearance.padding.large * 2
    readonly property real stackGap: isMinimalCenter ? Appearance.spacing.large : Appearance.spacing.large * 2
    readonly property real totalStackH: clockBlock.height + stackGap + signInFrame.height
    readonly property real centeredStackTop: Math.max(edgeMargin, Math.round((height - totalStackH) * 0.46))
    readonly property bool cinemaNarrow: isCinemaBottom && width < (clockBlock.width + signInFrame.width + edgeMargin * 3)

    // Preserve natural single-column width as implicitWidth so Content.qml's
    // diagonal hairline strip math `(root.width - center.implicitWidth) / 2` remains exact.
    implicitWidth: centerWidth
    implicitHeight: clockBlock.implicitHeight + signInFrame.implicitHeight + Appearance.spacing.large * 3

    // ── Display clock, hairline, date, and welcome microcopy ─────────────
    Rectangle {
        id: clockBlock
        objectName: "clockBlock"

        readonly property real maxW: root.isEditorialLeft
            ? Math.max(280, Math.round(root.width * 0.42))
            : Math.max(280, root.width - root.edgeMargin * 2)
        readonly property real contrastPlateAlpha: (!Config.appearance.highContrast && Config.lock.scrimOpacity < 0.35)
            ? Math.min(0.55, 0.45 - Config.lock.scrimOpacity)
            : 0.0

        width: Math.min(clockCol.implicitWidth + Appearance.padding.large * 2, maxW)
        height: clockCol.implicitHeight + Appearance.padding.normal * 2
        radius: Appearance.rounding.normal
        color: Qt.alpha(Signal.palette.ground, contrastPlateAlpha)
        border.width: contrastPlateAlpha > 0.05 ? 1 : 0
        border.color: Qt.alpha(Signal.palette.rule, 0.45)

        x: {
            if (root.isEditorialLeft || root.isCinemaBottom)
                return root.edgeMargin;
            return Math.round((root.width - width) / 2);
        }
        y: {
            if (root.isEditorialLeft)
                return Math.max(root.edgeMargin, Math.round((root.height - height) * 0.36));
            if (root.isCinemaBottom) {
                if (root.cinemaNarrow)
                    return Math.max(root.edgeMargin, signInFrame.y - height - Appearance.spacing.large);
                return Math.max(root.edgeMargin, root.height - height - root.edgeMargin);
            }
            return root.centeredStackTop;
        }

        ColumnLayout {
            id: clockCol

            anchors.centerIn: parent
            width: parent.width - Appearance.padding.large * 2
            spacing: Appearance.spacing.normal

            // Clock, revealed once by a clip wipe from the left. The outer item
            // keeps the final size so the numerals never move; only the clip opens.
            Item {
                id: clockBox

                property real reveal: 0

                Layout.alignment: root.leftAlignedClock ? Qt.AlignLeft : Qt.AlignHCenter
                implicitWidth: clockRow.implicitWidth
                implicitHeight: clockRow.implicitHeight

                Component.onCompleted: {
                    if (Choreography.reducedMotion || Appearance.anim.durations.scan <= 0)
                        reveal = 1;
                    else
                        revealAnim.start();
                }

                Anim {
                    id: revealAnim

                    target: clockBox
                    property: "reveal"
                    from: 0
                    to: 1
                    duration: Appearance.anim.durations.scan
                    easing.bezierCurve: Appearance.anim.curves.sweep
                }

                Item {
                    width: clockBox.width * clockBox.reveal
                    height: clockBox.height
                    clip: true

                    Row {
                        id: clockRow

                        spacing: 4

                        StyledText {
                            text: Time.hourStr
                            color: Signal.palette.ink
                            font.family: Appearance.font.family.display
                            font.weight: Font.Medium
                            font.pointSize: root.clockSize
                            font.letterSpacing: -root.clockSize * 0.015
                            font.features: {
                                "tnum": 1
                            }
                        }

                        StyledText {
                            text: ":"
                            color: Signal.palette.inkMuted
                            font.family: Appearance.font.family.display
                            font.weight: Font.Medium
                            font.pointSize: root.clockSize
                            font.letterSpacing: -root.clockSize * 0.015
                        }

                        StyledText {
                            text: Time.minuteStr
                            color: Signal.palette.ink
                            font.family: Appearance.font.family.display
                            font.weight: Font.Medium
                            font.pointSize: root.clockSize
                            font.letterSpacing: -root.clockSize * 0.015
                            font.features: {
                                "tnum": 1
                            }
                        }

                        StyledText {
                            anchors.baseline: parent.children[0].baseline
                            visible: Config.services.useTwelveHourClock
                            leftPadding: Appearance.spacing.small
                            mono: true
                            text: Time.amPmStr
                            color: Signal.palette.inkMuted
                            font.pointSize: Math.max(Appearance.font.size.small, Math.floor(root.clockSize / 4))
                        }
                    }
                }
            }

            // The one accent: a short `signal` hairline between clock and date.
            Item {
                Layout.alignment: root.leftAlignedClock ? Qt.AlignLeft : Qt.AlignHCenter
                implicitWidth: root.leftAlignedClock ? 72 : 48
                implicitHeight: 2

                OnAirBar {
                    glow: true
                    edge: "bottom"
                }
            }

            StyledText {
                Layout.alignment: root.leftAlignedClock ? Qt.AlignLeft : Qt.AlignHCenter
                Layout.fillWidth: root.leftAlignedClock

                mono: true
                text: Time.format("dddd d MMMM yyyy")
                color: Signal.palette.inkMuted
                font.pointSize: Math.max(Appearance.font.size.normal, Math.floor(Appearance.font.size.larger * root.centerScale))
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.larger * 0.08
                elide: Text.ElideRight
            }

            // Welcome line in the active microcopy voice, hornero beside it.
            // Suppressed only in minimal-center to keep distraction minimal.
            RowLayout {
                visible: !root.isMinimalCenter
                Layout.alignment: root.leftAlignedClock ? Qt.AlignLeft : Qt.AlignHCenter
                Layout.topMargin: Appearance.spacing.smaller
                spacing: Appearance.spacing.smaller

                HorneroSprite {
                    pixel: 2
                }

                StyledText {
                    text: Microcopy.line("lock.welcome")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                }
            }
        }
    }

    // ── Editorial-left vertical hairline divider ─────────────────────────
    Rectangle {
        id: editorialDivider

        visible: root.isEditorialLeft && root.width >= 760
        x: Math.round(root.width * 0.48)
        y: Math.max(root.edgeMargin, Math.round((root.height - height) * 0.42))
        width: 1
        height: Math.min(root.height * 0.50, Math.max(220, Math.max(clockBlock.height, signInFrame.height) + Appearance.padding.large * 2))
        color: Signal.palette.ruleStrong

        Item {
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            width: 3
            height: 28

            OnAirBar {
                glow: true
                edge: "left"
            }
        }
    }

    // ── Non-deletable Sign-In Module (always visible, enabled, focusable) ─
    Instruments.Frame {
        id: signInFrame
        objectName: "signInFrame"

        visible: true
        enabled: true

        width: {
            if (root.isMinimalCenter)
                return Math.min(Math.max(360, root.centerWidth * 0.78), Math.max(320, root.width - root.edgeMargin * 2));
            if (root.isEditorialLeft || root.isCinemaBottom)
                return Math.min(root.centerWidth * 0.88, Math.max(320, root.width * 0.42));
            return Math.min(root.centerWidth * 0.9, Math.max(320, root.width - root.edgeMargin * 2));
        }
        height: headerHeight + signIn.implicitHeight + 16
        radius: root.isMinimalCenter ? Appearance.rounding.large : VisualTokens.cardRadius

        x: {
            if (root.isEditorialLeft)
                return Math.round(root.width * 0.52);
            if (root.isCinemaBottom)
                return Math.max(root.edgeMargin, root.width - width - root.edgeMargin);
            return Math.round((root.width - width) / 2);
        }
        y: {
            if (root.isEditorialLeft)
                return Math.max(root.edgeMargin, Math.round((root.height - height) * 0.38));
            if (root.isCinemaBottom)
                return Math.max(root.edgeMargin, root.height - height - root.edgeMargin);
            return Math.round(root.centeredStackTop + clockBlock.height + root.stackGap);
        }

        channel: "01"
        title: qsTr("Locked")
        context: root.userName
        active: true

        ColumnLayout {
            id: signIn

            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Appearance.spacing.normal

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.normal

                Rectangle {
                    visible: !root.isMinimalCenter
                    implicitWidth: 52
                    implicitHeight: 52
                    radius: Appearance.rounding.small
                    color: Signal.palette.sunken
                    border.width: 1
                    border.color: Signal.palette.rule
                    clip: true

                    Glyph {
                        anchors.centerIn: parent

                        name: "user"
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.large
                    }

                    CachingImage {
                        anchors.fill: parent
                        anchors.margins: 1

                        path: `${Paths.home}/.face`
                    }
                }

                // Entry well. Receives initial focus on open; Tab moves cleanly to Unlock / Media.
                Instruments.Well {
                    id: entry

                    Layout.fillWidth: true
                    implicitHeight: root.isMinimalCenter ? 46 : 52

                    focus: true
                    activeFocusOnTab: true
                    Component.onCompleted: entry.forceActiveFocus()
                    onActiveFocusChanged: {
                        if (activeFocus)
                            FocusMode.reportFocus(entryState.pressed);
                    }

                    Connections {
                        target: root.lock
                        ignoreUnknownSignals: true

                        function onFocusEntryRequested(): void {
                            entry.forceActiveFocus();
                        }
                    }

                    border.color: activeFocus ? Signal.palette.focus : Signal.palette.rule
                    border.width: activeFocus ? 2 : 1

                    Keys.onPressed: event => {
                        if (root.lock.unlocking)
                            return;
                        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                            FocusMode.keyboard = true;
                            return;
                        }
                        if (event.key === Qt.Key_Escape) {
                            root.lock.pam.buffer = "";
                            event.accepted = true;
                            return;
                        }
                        if (!entry.activeFocus)
                            entry.forceActiveFocus();

                        root.lock.pam.handleKey(event);
                    }

                    StateLayer {
                        id: entryState

                        hoverEnabled: false
                        cursorShape: Qt.IBeamCursor

                        onPressedChanged: {
                            if (pressed)
                                FocusMode.reportPointer();
                        }

                        function onClicked(): void {
                            FocusMode.reportPointer();
                            entry.forceActiveFocus();
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: Appearance.spacing.small

                        Item {
                            implicitWidth: 32
                            implicitHeight: 32

                            Glyph {
                                anchors.centerIn: parent

                                name: {
                                    if (root.lock.pam.fprint.tries >= Config.lock.maxFprintTries)
                                        return "fingerprint-off";
                                    if (root.lock.pam.fprint.active)
                                        return "fingerprint";
                                    return "lock";
                                }
                                color: root.lock.pam.fprint.tries >= Config.lock.maxFprintTries ? Signal.palette.alert : Signal.palette.inkMuted
                            }
                        }

                        InputField {
                            id: inputField

                            pam: root.lock.pam
                        }

                        Rectangle {
                            implicitWidth: 32
                            implicitHeight: 32

                            radius: Appearance.rounding.small
                            color: root.lock.pam.buffer ? Signal.palette.signal : Signal.palette.lifted
                            border.width: 1
                            border.color: root.lock.pam.buffer ? Signal.palette.signal : Signal.palette.rule

                            Interactive {
                                color: root.lock.pam.buffer ? Signal.palette.onSignal : Signal.palette.ink
                                radius: parent.radius

                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("Unlock")

                                Keys.onEscapePressed: event => {
                                    entry.forceActiveFocus();
                                    event.accepted = true;
                                }

                                function onClicked(): void {
                                    root.lock.pam.passwd.start();
                                }
                            }

                            Glyph {
                                anchors.centerIn: parent

                                name: "arrow-forward"
                                color: root.lock.pam.buffer ? Signal.palette.onSignal : Signal.palette.ink
                            }
                        }
                    }
                }
            }

            // Status lines. Errors are named in words; nothing flashes.
            RowLayout {
                id: messageRow

                Layout.fillWidth: true
                visible: message.msg !== ""
                spacing: Appearance.spacing.small

                Accessible.role: Accessible.AlertMessage
                Accessible.name: message.msg

                Glyph {
                    Layout.alignment: Qt.AlignTop
                    name: "alert-triangle"
                    color: Signal.palette.alert
                    font.pointSize: Appearance.font.size.normal
                }

                StyledText {
                    id: message

                    readonly property Pam pam: root.lock.pam
                    readonly property string msg: {
                        if (pam.fprintState === "error")
                            return qsTr("FP ERROR: %1").arg(pam.fprint.message);
                        if (pam.state === "error")
                            return qsTr("PW ERROR: %1").arg(pam.passwd.message);

                        if (pam.lockMessage)
                            return pam.lockMessage;

                        if (pam.state === "max" && pam.fprintState === "max") {
                            if (pam.maxTriesCooldownSec > 0)
                                return qsTr("Maximum password and fingerprint attempts reached. Try again in %1s.").arg(pam.maxTriesCooldownSec);
                            return qsTr("Maximum password and fingerprint attempts reached. Press Enter to try again.");
                        }
                        if (pam.state === "max") {
                            if (pam.maxTriesCooldownSec > 0) {
                                if (pam.fprint.available)
                                    return qsTr("Maximum password attempts reached. Use fingerprint or try again in %1s.").arg(pam.maxTriesCooldownSec);
                                return qsTr("Maximum password attempts reached. Try again in %1s.").arg(pam.maxTriesCooldownSec);
                            }
                            if (pam.fprint.available)
                                return qsTr("Maximum password attempts reached. Please use fingerprint or press Enter.");
                            return qsTr("Maximum password attempts reached. Press Enter to try again.");
                        }
                        if (pam.fprintState === "max")
                            return qsTr("Maximum fingerprint attempts reached. Please use password.");

                        if (pam.state === "fail") {
                            if (pam.fprint.available)
                                return qsTr("Incorrect password. Please try again or use fingerprint.");
                            return qsTr("Incorrect password. Please try again.");
                        }
                        if (pam.fprintState === "fail")
                            return qsTr("Fingerprint not recognized (%1/%2). Please try again or use password.").arg(pam.fprint.tries).arg(Config.lock.maxFprintTries);

                        return "";
                    }

                    Layout.fillWidth: true
                    text: msg
                    color: Signal.palette.alert
                    mono: true
                    font.pointSize: Appearance.font.size.smaller
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
            }

            StyledText {
                id: stateMessage

                // Only unexpected states are worth a line: Caps lock ON and a
                // non-default keyboard layout. Num lock is never announced.
                readonly property string msg: {
                    const layoutChanged = Compositor.supports("keyboardLayoutState") && !Compositor.keyboardLayoutIsDefault;
                    const caps = Compositor.supports("lockStatus") && Compositor.capsLock;
                    if (layoutChanged && caps)
                        return qsTr("Caps lock is ON. Keyboard layout: %1").arg(Compositor.keyboardLayoutName);
                    if (layoutChanged)
                        return qsTr("Keyboard layout: %1").arg(Compositor.keyboardLayoutName);
                    if (caps)
                        return qsTr("Caps lock is ON.");
                    return "";
                }

                Layout.fillWidth: true
                visible: msg !== "" && !messageRow.visible
                text: msg
                color: Signal.palette.inkMuted
                mono: true
                font.pointSize: Appearance.font.size.smaller
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }
        }
    }
}
