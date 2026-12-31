pragma ComponentBehavior: Bound

import ".."
import "../../components"
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import qs.config
import qs.utils
import Quickshell
import QtQuick
import QtQuick.Layouts

CollapsibleSection {
    id: root

    required property var rootPane

    title: qsTr("Background")
    showBackground: true

    SwitchRow {
        label: qsTr("Background enabled")
        checked: rootPane.backgroundEnabled
        onToggled: checked => {
            rootPane.backgroundEnabled = checked;
            rootPane.saveConfig();
        }
    }

    SwitchRow {
        label: qsTr("Wallpaper enabled")
        checked: rootPane.wallpaperEnabled
        onToggled: checked => {
            rootPane.wallpaperEnabled = checked;
            rootPane.saveConfig();
        }
    }

    IconTextButton {
        Layout.topMargin: Appearance.spacing.small
        icon: "wallpaper"
        text: qsTr("Open Cinematic Gallery")
        type: IconTextButton.Tonal
        Accessible.name: qsTr("Open Cinematic Wallpaper Gallery")
        onClicked: Wallpapers.openGallery()
    }

    StyledText {
        Layout.topMargin: Appearance.spacing.normal
        text: qsTr("Wallpaper fit")
        font.pointSize: Appearance.font.size.larger
        font.weight: Appearance.font.weight.medium
    }

    Flow {
        Layout.fillWidth: true
        spacing: Appearance.spacing.small

        Repeater {
            model: [
                {
                    id: "crop",
                    label: qsTr("Fill (crop)")
                },
                {
                    id: "fit",
                    label: qsTr("Fit")
                },
                {
                    id: "stretch",
                    label: qsTr("Stretch")
                },
                {
                    id: "center",
                    label: qsTr("Centre")
                }
            ]

            TextButton {
                required property var modelData

                text: modelData.label
                toggle: true
                checked: Config.background.wallpaperFit === modelData.id
                type: TextButton.Tonal
                Accessible.name: qsTr("Wallpaper fit: %1").arg(modelData.label)
                onClicked: {
                    Config.background.wallpaperFit = modelData.id;
                    Config.save();
                }
            }
        }
    }

    StyledText {
        Layout.topMargin: Appearance.spacing.normal
        text: qsTr("Wallpaper transition")
        font.pointSize: Appearance.font.size.larger
        font.weight: Appearance.font.weight.medium
    }

    Flow {
        Layout.fillWidth: true
        spacing: Appearance.spacing.small

        Repeater {
            model: [
                { id: "circular", label: qsTr("Circular") },
                { id: "diagonal", label: qsTr("Diagonal") },
                { id: "aperture", label: qsTr("Aperture") },
                { id: "crossfade", label: qsTr("Crossfade") },
                { id: "scanline", label: qsTr("Scanline") },
                { id: "iris", label: qsTr("Iris") },
                { id: "wipe", label: qsTr("Wipe") },
                { id: "zoom", label: qsTr("Zoom") },
                { id: "curtain", label: qsTr("Curtain") },
                { id: "fade-black", label: qsTr("Fade to black") }
            ]

            TextButton {
                required property var modelData

                text: modelData.label
                toggle: true
                checked: Config.background.wallpaperTransition === modelData.id
                type: TextButton.Tonal
                Accessible.name: qsTr("Wallpaper transition: %1").arg(modelData.label)
                onClicked: {
                    Config.background.wallpaperTransition = modelData.id;
                    Config.save();
                }
            }
        }
    }

    StyledText {
        Layout.topMargin: Appearance.spacing.small
        text: qsTr("Reveal origin")
        font.pointSize: Appearance.font.size.normal
        font.weight: Appearance.font.weight.medium
    }

    Flow {
        Layout.fillWidth: true
        spacing: Appearance.spacing.small

        Repeater {
            model: [
                { id: "cursor", label: qsTr("Cursor") },
                { id: "center", label: qsTr("Center") },
                { id: "thumbnail", label: qsTr("Thumbnail") }
            ]

            TextButton {
                required property var modelData

                text: modelData.label
                toggle: true
                checked: Config.background.wallpaperTransitionOrigin === modelData.id
                type: TextButton.Tonal
                Accessible.name: qsTr("Wallpaper reveal origin: %1").arg(modelData.label)
                onClicked: {
                    Config.background.wallpaperTransitionOrigin = modelData.id;
                    Config.save();
                }
            }
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        StyledText {
            text: qsTr("Slideshow")
            font.pointSize: Appearance.font.size.larger
            font.weight: Appearance.font.weight.medium
        }

        SwitchRow {
            label: qsTr("Wallpaper slideshow")
            checked: Wallpapers.slideshowEnabled
            onToggled: checked => Wallpapers.setSlideshowEnabled(checked)
        }

        StyledText {
            visible: Wallpapers.slideshowPaused
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
            text: qsTr("Paused (%1)").arg(Wallpapers.slideshowPausedReason)
        }

        StyledText {
            visible: Wallpapers.slideshowEnabled
            text: qsTr("Interval")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }

        Flow {
            Layout.fillWidth: true
            visible: Wallpapers.slideshowEnabled
            spacing: Appearance.spacing.small

            Repeater {
                model: [
                    { ms: 60000, label: qsTr("1m") },
                    { ms: 300000, label: qsTr("5m") },
                    { ms: 900000, label: qsTr("15m") },
                    { ms: 1800000, label: qsTr("30m") },
                    { ms: 3600000, label: qsTr("1h") }
                ]

                TextButton {
                    required property var modelData

                    text: modelData.label
                    toggle: true
                    checked: Wallpapers.slideshowIntervalMs === modelData.ms
                    type: TextButton.Tonal
                    Accessible.name: qsTr("Slideshow interval: %1").arg(modelData.label)
                    onClicked: Wallpapers.setSlideshowInterval(modelData.ms)
                }
            }
        }

        StyledText {
            visible: Wallpapers.slideshowEnabled
            text: qsTr("Order")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }

        Flow {
            Layout.fillWidth: true
            visible: Wallpapers.slideshowEnabled
            spacing: Appearance.spacing.small

            Repeater {
                model: [
                    { id: "sequential", label: qsTr("Sequential") },
                    { id: "random", label: qsTr("Random") }
                ]

                TextButton {
                    required property var modelData

                    text: modelData.label
                    toggle: true
                    checked: Wallpapers.slideshowOrder === modelData.id
                    type: TextButton.Tonal
                    Accessible.name: qsTr("Slideshow order: %1").arg(modelData.label)
                    onClicked: Wallpapers.setSlideshowOrder(modelData.id)
                }
            }
        }

        StyledText {
            visible: Wallpapers.slideshowEnabled
            text: qsTr("Scope")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }

        Flow {
            Layout.fillWidth: true
            visible: Wallpapers.slideshowEnabled
            spacing: Appearance.spacing.small

            Repeater {
                model: [
                    { id: "all", label: qsTr("All wallpapers") },
                    { id: "favorites", label: qsTr("Favorites only") }
                ]

                TextButton {
                    required property var modelData

                    text: modelData.label
                    toggle: true
                    checked: Wallpapers.slideshowScope === modelData.id
                    type: TextButton.Tonal
                    Accessible.name: qsTr("Slideshow scope: %1").arg(modelData.label)
                    onClicked: Wallpapers.setSlideshowScope(modelData.id)
                }
            }
        }

        SwitchRow {
            label: qsTr("Pause slideshow on battery")
            checked: Wallpapers.slideshowPauseOnBattery
            onToggled: checked => Wallpapers.setSlideshowPausePolicy("battery", checked)
        }

        SwitchRow {
            label: qsTr("Pause slideshow on fullscreen")
            checked: Wallpapers.slideshowPauseOnFullscreen
            onToggled: checked => Wallpapers.setSlideshowPausePolicy("fullscreen", checked)
        }

        SwitchRow {
            label: qsTr("Pause slideshow when desktop covered")
            checked: Wallpapers.slideshowPauseOnOccluded
            onToggled: checked => Wallpapers.setSlideshowPausePolicy("occluded", checked)
        }
    }

    AdvancedDisclosure {
        title: qsTr("Advanced per-monitor, video, clock & visualiser")
        summary: qsTr("Per-display wallpaper overrides, video power rules, desktop clock, and audio visualiser")
        session: root.rootPane?.session ?? null
        sectionId: "background-advanced"

        SectionContainer {
            visible: Quickshell.screens.length > 1 || Object.keys(Wallpapers.screenWallpapers || {}).length > 0 || Object.keys(Config.background?.perScreenWallpapers || {}).length > 0
            contentSpacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Per-monitor wallpapers")
                font.pointSize: Appearance.font.size.larger
                font.weight: Appearance.font.weight.medium
            }

            Repeater {
                model: Quickshell.screens

                RowLayout {
                    required property var modelData

                    readonly property string screenName: modelData?.name ?? ""
                    readonly property bool hasOverride: Boolean(screenName && ((Wallpapers.screenWallpapers && Wallpapers.screenWallpapers[screenName]) || (Config.background?.perScreenWallpapers && Config.background.perScreenWallpapers[screenName])))

                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: screenName + ": " + (Strings.wallpaperDisplayName(Wallpapers.wallpaperForScreen(screenName)) || qsTr("Default"))
                        color: Signal.palette.ink
                        font.pointSize: Appearance.font.size.small
                        elide: Text.ElideRight
                    }

                    TextButton {
                        visible: hasOverride
                        text: qsTr("Reset")
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Reset wallpaper override for %1").arg(screenName)
                        onClicked: Wallpapers.clearScreenWallpaper(screenName)
                    }
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Video wallpapers")
                font.pointSize: Appearance.font.size.larger
                font.weight: Appearance.font.weight.medium
            }

            SwitchRow {
                label: qsTr("Video wallpapers enabled")
                checked: Config.background.video.enabled
                onToggled: checked => {
                    Config.background.video.enabled = checked;
                    Config.save();
                }
            }

            SwitchRow {
                label: qsTr("Pause video on fullscreen")
                checked: Config.background.video.pauseOnFullscreen
                onToggled: checked => {
                    Config.background.video.pauseOnFullscreen = checked;
                    Config.save();
                }
            }

            SwitchRow {
                label: qsTr("Pause video in Gaming mode")
                checked: Config.background.video.pauseOnGameMode
                onToggled: checked => {
                    Config.background.video.pauseOnGameMode = checked;
                    Config.save();
                }
            }

            SwitchRow {
                label: qsTr("Pause video when desktop covered")
                checked: Wallpapers.videoPauseOnOccluded
                onToggled: checked => Wallpapers.setSlideshowPausePolicy("videoOccluded", checked)
            }

            SwitchRow {
                label: qsTr("Pause video on low battery")
                checked: Config.background.video.batteryLimitEnabled
                onToggled: checked => {
                    Config.background.video.batteryLimitEnabled = checked;
                    Config.save();
                }
            }

            SectionContainer {
                visible: Config.background.video.batteryLimitEnabled
                contentSpacing: Appearance.spacing.normal

                SliderInput {
                    Layout.fillWidth: true

                    label: qsTr("Battery pause threshold")
                    value: Config.background.video.batteryLimit
                    from: 0
                    to: 100
                    suffix: "%"
                    validator: IntValidator {
                        bottom: 0
                        top: 100
                    }
                    formatValueFunction: val => Math.round(val).toString()
                    parseValueFunction: text => parseInt(text)

                    onValueModified: newValue => {
                        Config.background.video.batteryLimit = Math.round(newValue);
                        Config.save();
                    }
                }
            }
        }

        StyledText {
            Layout.topMargin: Appearance.spacing.normal
            text: qsTr("Desktop Clock")
            font.pointSize: Appearance.font.size.larger
            font.weight: Appearance.font.weight.medium
        }

        SwitchRow {
            label: qsTr("Desktop Clock enabled")
            checked: rootPane.desktopClockEnabled
            onToggled: checked => {
                rootPane.desktopClockEnabled = checked;
                rootPane.saveConfig();
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Desktop Clock Scale")
                enabled: rootPane.desktopClockEnabled
                value: Math.round(rootPane.desktopClockScale * 100)
                from: 60
                to: 200
                stepSize: 5
                suffix: "%"
                validator: IntValidator {
                    bottom: 60
                    top: 200
                }
                formatValueFunction: val => Math.round(val).toString()
                parseValueFunction: text => parseInt(text)

                onValueModified: newValue => {
                    rootPane.desktopClockScale = Math.round(newValue) / 100;
                    rootPane.saveConfig();
                }
            }
        }

        SectionContainer {
            id: posContainer

            contentSpacing: Appearance.spacing.small
            z: 1

            readonly property var pos: (rootPane.desktopClockPosition || "top-left").split('-')
            readonly property string currentV: pos[0]
            readonly property string currentH: pos[1]

            function updateClockPos(v, h) {
                rootPane.desktopClockPosition = v + "-" + h;
                rootPane.saveConfig();
            }

            StyledText {
                text: qsTr("Positioning")
                font.pointSize: Appearance.font.size.larger
                font.weight: Appearance.font.weight.medium
            }

            SplitButtonRow {
                label: qsTr("Vertical Position")
                enabled: rootPane.desktopClockEnabled

                menuItems: [
                    MenuItem {
                        text: qsTr("Top")
                        icon: "layout-navbar"
                        property string val: "top"
                    },
                    MenuItem {
                        text: qsTr("Middle")
                        icon: "layout-align-middle"
                        property string val: "middle"
                    },
                    MenuItem {
                        text: qsTr("Bottom")
                        icon: "layout-bottombar"
                        property string val: "bottom"
                    }
                ]

                Component.onCompleted: {
                    for (let i = 0; i < menuItems.length; i++) {
                        if (menuItems[i].val === posContainer.currentV)
                            active = menuItems[i];
                    }
                }

                // The signal from SplitButtonRow
                onSelected: item => posContainer.updateClockPos(item.val, posContainer.currentH)
            }

            SplitButtonRow {
                label: qsTr("Horizontal Position")
                enabled: rootPane.desktopClockEnabled
                expandedZ: 99

                menuItems: [
                    MenuItem {
                        text: qsTr("Left")
                        icon: "layout-align-left"
                        property string val: "left"
                    },
                    MenuItem {
                        text: qsTr("Center")
                        icon: "layout-align-center"
                        property string val: "center"
                    },
                    MenuItem {
                        text: qsTr("Right")
                        icon: "layout-align-right"
                        property string val: "right"
                    }
                ]

                Component.onCompleted: {
                    for (let i = 0; i < menuItems.length; i++) {
                        if (menuItems[i].val === posContainer.currentH)
                            active = menuItems[i];
                    }
                }

                onSelected: item => posContainer.updateClockPos(posContainer.currentV, item.val)
            }
        }

        SwitchRow {
            label: qsTr("Invert colors")
            checked: rootPane.desktopClockInvertColors
            onToggled: checked => {
                rootPane.desktopClockInvertColors = checked;
                rootPane.saveConfig();
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Clock format & layout")
                font.pointSize: Appearance.font.size.larger
                font.weight: Appearance.font.weight.medium
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: [
                        { id: "auto", label: qsTr("Auto") },
                        { id: "12h", label: qsTr("12-hour") },
                        { id: "24h", label: qsTr("24-hour") }
                    ]

                    TextButton {
                        required property var modelData

                        text: modelData.label
                        toggle: true
                        checked: Config.background.desktopClock.timeFormat === modelData.id
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Clock time format: %1").arg(modelData.label)
                        onClicked: {
                            Config.background.desktopClock.timeFormat = modelData.id;
                            Config.save();
                        }
                    }
                }
            }

            SwitchRow {
                label: qsTr("Show seconds")
                checked: Config.background.desktopClock.showSeconds
                onToggled: checked => {
                    Config.background.desktopClock.showSeconds = checked;
                    Config.save();
                }
            }

            SwitchRow {
                label: qsTr("Show date")
                checked: Config.background.desktopClock.showDate
                onToggled: checked => {
                    Config.background.desktopClock.showDate = checked;
                    Config.save();
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Shadow")
                font.pointSize: Appearance.font.size.larger
                font.weight: Appearance.font.weight.medium
            }

            SwitchRow {
                label: qsTr("Enabled")
                checked: rootPane.desktopClockShadowEnabled
                onToggled: checked => {
                    rootPane.desktopClockShadowEnabled = checked;
                    rootPane.saveConfig();
                }
            }

            SectionContainer {
                contentSpacing: Appearance.spacing.normal

                SliderInput {
                    Layout.fillWidth: true

                    label: qsTr("Opacity")
                    value: rootPane.desktopClockShadowOpacity * 100
                    from: 0
                    to: 100
                    suffix: "%"
                    validator: IntValidator {
                        bottom: 0
                        top: 100
                    }
                    formatValueFunction: val => Math.round(val).toString()
                    parseValueFunction: text => parseInt(text)

                    onValueModified: newValue => {
                        rootPane.desktopClockShadowOpacity = newValue / 100;
                        rootPane.saveConfig();
                    }
                }
            }

            SectionContainer {
                contentSpacing: Appearance.spacing.normal

                SliderInput {
                    Layout.fillWidth: true

                    label: qsTr("Blur")
                    value: rootPane.desktopClockShadowBlur * 100
                    from: 0
                    to: 100
                    suffix: "%"
                    validator: IntValidator {
                        bottom: 0
                        top: 100
                    }
                    formatValueFunction: val => Math.round(val).toString()
                    parseValueFunction: text => parseInt(text)

                    onValueModified: newValue => {
                        rootPane.desktopClockShadowBlur = newValue / 100;
                        rootPane.saveConfig();
                    }
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Background")
                font.pointSize: Appearance.font.size.larger
                font.weight: Appearance.font.weight.medium
            }

            SwitchRow {
                label: qsTr("Enabled")
                checked: rootPane.desktopClockBackgroundEnabled
                onToggled: checked => {
                    rootPane.desktopClockBackgroundEnabled = checked;
                    rootPane.saveConfig();
                }
            }

            SwitchRow {
                label: qsTr("Blur enabled")
                checked: rootPane.desktopClockBackgroundBlur
                onToggled: checked => {
                    rootPane.desktopClockBackgroundBlur = checked;
                    rootPane.saveConfig();
                }
            }

            SectionContainer {
                contentSpacing: Appearance.spacing.normal

                SliderInput {
                    Layout.fillWidth: true

                    label: qsTr("Opacity")
                    value: rootPane.desktopClockBackgroundOpacity * 100
                    from: 0
                    to: 100
                    suffix: "%"
                    validator: IntValidator {
                        bottom: 0
                        top: 100
                    }
                    formatValueFunction: val => Math.round(val).toString()
                    parseValueFunction: text => parseInt(text)

                    onValueModified: newValue => {
                        rootPane.desktopClockBackgroundOpacity = newValue / 100;
                        rootPane.saveConfig();
                    }
                }
            }
        }

        StyledText {
            Layout.topMargin: Appearance.spacing.normal
            text: qsTr("Visualiser")
            font.pointSize: Appearance.font.size.larger
            font.weight: Appearance.font.weight.medium
        }

        SwitchRow {
            label: qsTr("Visualiser enabled")
            checked: rootPane.visualiserEnabled
            onToggled: checked => {
                rootPane.visualiserEnabled = checked;
                rootPane.saveConfig();
            }
        }

        SwitchRow {
            label: qsTr("Visualiser auto hide")
            checked: rootPane.visualiserAutoHide
            onToggled: checked => {
                rootPane.visualiserAutoHide = checked;
                rootPane.saveConfig();
            }
        }

        SwitchRow {
            label: qsTr("Visualiser blur")
            checked: Config.background.visualiser.blur
            onToggled: checked => {
                Config.background.visualiser.blur = checked;
                Config.save();
            }
        }

        SwitchRow {
            label: qsTr("Visualiser peak hold")
            checked: Config.background.visualiser.peakHold
            onToggled: checked => {
                Config.background.visualiser.peakHold = checked;
                Config.save();
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Visualiser layout")
                font.pointSize: Appearance.font.size.normal
                color: Signal.palette.inkMuted
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: [
                        { id: "split-bottom", label: qsTr("Split bottom") },
                        { id: "floating", label: qsTr("Floating") }
                    ]

                    TextButton {
                        required property var modelData

                        text: modelData.label
                        toggle: true
                        checked: Config.background.visualiser.layoutMode === modelData.id
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Visualiser layout: %1").arg(modelData.label)
                        onClicked: {
                            Config.background.visualiser.layoutMode = modelData.id;
                            Config.save();
                        }
                    }
                }
            }

            StyledText {
                text: qsTr("Visualiser style")
                font.pointSize: Appearance.font.size.normal
                color: Signal.palette.inkMuted
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: [
                        { id: "bars", label: qsTr("Bars") },
                        { id: "segmented", label: qsTr("Segmented") }
                    ]

                    TextButton {
                        required property var modelData

                        text: modelData.label
                        toggle: true
                        checked: Config.background.visualiser.style === modelData.id
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Visualiser style: %1").arg(modelData.label)
                        onClicked: {
                            Config.background.visualiser.style = modelData.id;
                            Config.save();
                        }
                    }
                }
            }

            StyledText {
                text: qsTr("Visualiser direction")
                font.pointSize: Appearance.font.size.normal
                color: Signal.palette.inkMuted
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: [
                        { id: "bottom", label: qsTr("Bottom") },
                        { id: "top", label: qsTr("Top") },
                        { id: "left", label: qsTr("Left") },
                        { id: "right", label: qsTr("Right") }
                    ]

                    TextButton {
                        required property var modelData

                        text: modelData.label
                        toggle: true
                        checked: Config.background.visualiser.direction === modelData.id
                        type: TextButton.Tonal
                        Accessible.name: qsTr("Visualiser direction: %1").arg(modelData.label)
                        onClicked: {
                            Config.background.visualiser.direction = modelData.id;
                            Config.save();
                        }
                    }
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Visualiser bands (0 = Auto)")
                value: Config.background.visualiser.bands
                from: 0
                to: 128
                stepSize: 4
                validator: IntValidator {
                    bottom: 0
                    top: 128
                }
                formatValueFunction: val => Math.round(val).toString()
                parseValueFunction: text => parseInt(text)

                onValueModified: newValue => {
                    const v = Math.round(newValue);
                    Config.background.visualiser.bands = v === 0 ? 0 : Math.max(16, Math.min(128, v));
                    Config.save();
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Visualiser rounding")
                value: rootPane.visualiserRounding
                from: 0
                to: 10
                stepSize: 1
                validator: IntValidator {
                    bottom: 0
                    top: 10
                }
                formatValueFunction: val => Math.round(val).toString()
                parseValueFunction: text => parseInt(text)

                onValueModified: newValue => {
                    rootPane.visualiserRounding = Math.round(newValue);
                    rootPane.saveConfig();
                }
            }
        }

        SectionContainer {
            contentSpacing: Appearance.spacing.normal

            SliderInput {
                Layout.fillWidth: true

                label: qsTr("Visualiser spacing")
                value: rootPane.visualiserSpacing
                from: 0
                to: 2
                validator: DoubleValidator {
                    bottom: 0
                    top: 2
                }

                onValueModified: newValue => {
                    rootPane.visualiserSpacing = newValue;
                    rootPane.saveConfig();
                }
            }
        }
    }
}
