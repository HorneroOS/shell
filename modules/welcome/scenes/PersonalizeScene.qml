pragma ComponentBehavior: Bound

import qs.components
import qs.components.containers
import qs.components.controls
import qs.modules.welcome
import qs.modules.welcome.components
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Scene 02 — Personalize ("Make It Yours"): interactive First-Run Desktop Builder.
// Left 46%: Starter Quick Compositions (Hornero Nests), Visual Personalities
// (Cozy + Signal default), Polarity, Argentine Originals, Chromatic accents,
// verified MIT/CC BY 2.0 wallpapers, Bar Layouts, and Reduced Motion toggle.
// Right 54%: Live miniature desktop stage + Reversible Preview transaction strip.
Item {
    id: root

    property bool windowActive: true

    readonly property var quickCompositions: [
        {
            id: "cozy-desktop",
            name: qsTr("Cozy Desktop"),
            subtitle: qsTr("Cozy + Signal default"),
            icon: "feather",
            personality: "cozy",
            themeId: "hornero-signal-night",
            layoutPreset: "hornero-left",
            experienceMode: "everyday",
            workspaceFace: "morph",
            wallpaperPath: "/usr/share/hornero/wallpapers/sierras/condorito-sierra-panorama.jpg"
        },
        {
            id: "kawaii-desktop",
            name: qsTr("Kawaii Desktop"),
            subtitle: qsTr("Playful lavender warmth"),
            icon: "heart",
            personality: "kawaii",
            themeId: "jacaranda",
            layoutPreset: "dock-bottom",
            experienceMode: "everyday",
            workspaceFace: "morph",
            wallpaperPath: "/usr/share/hornero/wallpapers/sierras/condorito-sierra-panorama.jpg"
        },
        {
            id: "signal-night",
            name: qsTr("Signal Night"),
            subtitle: qsTr("Precision instrument deck"),
            icon: "wave-sine",
            personality: "signal",
            themeId: "hornero-signal-night",
            layoutPreset: "cockpit",
            experienceMode: "signal",
            workspaceFace: "plate",
            wallpaperPath: "/usr/share/hornero/wallpapers/hornero-signal-night/hornero-signal-night-01.png"
        },
        {
            id: "professional-light",
            name: qsTr("Professional Light"),
            subtitle: qsTr("Quiet Signal Alabaster"),
            icon: "sun",
            personality: "quiet",
            themeId: "hornero-signal-alabaster",
            layoutPreset: "hornero-left",
            experienceMode: "focus",
            workspaceFace: "minimal",
            wallpaperPath: "/usr/share/hornero/wallpapers/hornero-signal-day/hornero-signal-day-01.png"
        },
        {
            id: "studio",
            name: qsTr("Studio"),
            subtitle: qsTr("Audio & creative cadence"),
            icon: "music",
            personality: "signal",
            themeId: "hornero-signal-night",
            layoutPreset: "cockpit",
            experienceMode: "studio",
            workspaceFace: "trace",
            wallpaperPath: "/usr/share/hornero/wallpapers/fin-del-mundo/beagle-channel-ship-dusk.jpg"
        },
        {
            id: "gaming",
            name: qsTr("Gaming"),
            subtitle: qsTr("Tactile HUD & clear bar"),
            icon: "device-gamepad-2",
            personality: "arcade",
            themeId: "hornero-signal-night",
            layoutPreset: "cockpit-clear",
            experienceMode: "gaming",
            workspaceFace: "cockpit",
            wallpaperPath: "/usr/share/hornero/wallpapers/buenos-aires-nocturno/buenos-aires-skyline-night.jpg"
        }
    ]

    readonly property var personalityChoices: [
        { id: "cozy", label: qsTr("Cozy"), detail: qsTr("Cozy + Signal"), icon: "feather", isDefault: true },
        { id: "signal", label: qsTr("Signal"), detail: qsTr("Instrument"), icon: "wave-sine", isDefault: false },
        { id: "kawaii", label: qsTr("Kawaii"), detail: qsTr("Soft & playful"), icon: "heart", isDefault: false },
        { id: "quiet", label: qsTr("Quiet"), detail: qsTr("Calm minimal"), icon: "leaf", isDefault: false },
        { id: "neo", label: qsTr("Neo"), detail: qsTr("Sharp cyber"), icon: "sparkles", isDefault: false },
        { id: "arcade", label: qsTr("Arcade"), detail: qsTr("Tactile retro"), icon: "device-gamepad-2", isDefault: false }
    ]

    readonly property var polarityChoices: [
        { id: "hornero-signal-night", label: qsTr("Signal Night"), icon: "moon" },
        { id: "hornero-signal-day", label: qsTr("Signal Day"), icon: "sun" },
        { id: "hornero-signal-contrast", label: qsTr("High Contrast"), icon: "contrast" }
    ]

    readonly property var curatedThemes: [
        { id: "hornero-signal-night", label: qsTr("Blue-Hour Night") },
        { id: "hornero-signal-day", label: qsTr("White Ceramic Day") },
        { id: "hornero-signal-contrast", label: qsTr("AAA Contrast") },
        { id: "jacaranda", label: qsTr("Jacarandá") },
        { id: "glaciar", label: qsTr("Glaciar") },
        { id: "ceibo", label: qsTr("Ceibo") }
    ]

    readonly property var licensedWallpapers: [
        { id: "buenos-aires-nocturno", title: qsTr("Buenos Aires Night"), credit: "Luis Argerich · CC BY 2.0", path: "/usr/share/hornero/wallpapers/buenos-aires-nocturno/buenos-aires-skyline-night.jpg" },
        { id: "fin-del-mundo", title: qsTr("Beagle Channel"), credit: "RAYANDBEE · CC BY 2.0", path: "/usr/share/hornero/wallpapers/fin-del-mundo/beagle-channel-ship-dusk.jpg" },
        { id: "sierras", title: qsTr("Quebrada del Condorito"), credit: "Kevin Jones · CC BY 2.0", path: "/usr/share/hornero/wallpapers/sierras/condorito-sierra-panorama.jpg" },
        { id: "hornero-signal-night", title: qsTr("Signal Night Grid"), credit: "HorneroOS · MIT", path: "/usr/share/hornero/wallpapers/hornero-signal-night/hornero-signal-night-01.png" },
        { id: "hornero-signal-day", title: qsTr("Signal Day Grid"), credit: "HorneroOS · MIT", path: "/usr/share/hornero/wallpapers/hornero-signal-day/hornero-signal-day-01.png" }
    ]

    readonly property var layoutChoices: [
        { id: "hornero-left", label: qsTr("Hornero Left"), icon: "layout-sidebar" },
        { id: "hornero-right", label: qsTr("Hornero Right"), icon: "layout-sidebar-right" },
        { id: "cockpit", label: qsTr("Cockpit"), icon: "layout-rows" },
        { id: "cockpit-clear", label: qsTr("Clear"), icon: "blur" },
        { id: "dock-bottom", label: qsTr("Dock Bottom"), icon: "layout-bottombar" },
        { id: "islands", label: qsTr("Islands"), icon: "layout-grid" }
    ]

    readonly property var chromaticVariants: [
        { id: "balanced", label: qsTr("Balanced") },
        { id: "vibrant", label: qsTr("Vibrant") },
        { id: "muted", label: qsTr("Muted") }
    ]

    readonly property string activePersonalityId: (PreviewTransaction.staged && PreviewTransaction.staged.personality !== "")
        ? PreviewTransaction.staged.personality
        : Appearance.personality.id
    readonly property string activeThemeId: (PreviewTransaction.staged && PreviewTransaction.staged.themeId !== "")
        ? PreviewTransaction.staged.themeId
        : (Signal.themeId || Config.appearance.theme)
    readonly property string activeWallpaperPath: (PreviewTransaction.staged && PreviewTransaction.staged.wallpaperPath !== "")
        ? PreviewTransaction.staged.wallpaperPath
        : (Wallpapers.current || "")
    readonly property string activeLayoutPreset: (PreviewTransaction.staged && PreviewTransaction.staged.layoutPreset !== "")
        ? PreviewTransaction.staged.layoutPreset
        : (PreviewTransaction.currentLayoutPreset || "hornero-left")
    readonly property string activeExperienceMode: (PreviewTransaction.staged && PreviewTransaction.staged.experienceMode !== "")
        ? PreviewTransaction.staged.experienceMode
        : Experience.mode
    readonly property string activeWorkspaceFace: (PreviewTransaction.staged && PreviewTransaction.staged.workspaceFace !== "")
        ? PreviewTransaction.staged.workspaceFace
        : (Config.bar.workspaces.face !== "" ? Config.bar.workspaces.face : Appearance.personality.suggestedWorkspaceFace)

    RowLayout {
        anchors.fill: parent
        anchors.margins: Appearance.padding.large
        spacing: Appearance.spacing.large

        // Left 46% interactive desktop builder controls
        StyledFlickable {
            id: leftFlick

            Layout.fillWidth: false
            Layout.minimumWidth: 350
            Layout.maximumWidth: Math.round(parent.width * 0.48)
            Layout.preferredWidth: Math.round(parent.width * 0.46)
            Layout.fillHeight: true
            flickableDirection: Flickable.VerticalFlick
            contentHeight: leftCol.implicitHeight

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: leftFlick
            }

            ColumnLayout {
                id: leftCol

                width: parent.width - Appearance.padding.small
                spacing: Appearance.spacing.normal

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    StyledText {
                        text: qsTr("FIRST FLIGHT")
                        mono: true
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.signal
                    }

                    StyledText {
                        text: qsTr("Make yourself at home.")
                        font.pointSize: Appearance.font.size.extraLarge * 0.78
                        font.weight: Appearance.font.weight.strong
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Choose how you want your desktop to feel — start with a Nest or mix personality, theme, wallpaper, and layout live.")
                        font.pointSize: Appearance.font.size.smaller
                        color: Signal.palette.inkMuted
                        wrapMode: Text.WordWrap
                    }
                }

                // Quick Compositions (Hornero Nests)
                StyledText {
                    text: qsTr("Quick Compositions (Nests)")
                    font.weight: Appearance.font.weight.strong
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Repeater {
                        model: root.quickCompositions

                        delegate: ToggleButton {
                            required property var modelData

                            toggled: root.activePersonalityId === modelData.personality
                                && root.activeThemeId === modelData.themeId
                                && root.activeLayoutPreset === modelData.layoutPreset
                                && root.activeExperienceMode === modelData.experienceMode
                                && (!modelData.workspaceFace || root.activeWorkspaceFace === modelData.workspaceFace)
                            icon: modelData.icon
                            label: modelData.name
                            tooltip: modelData.subtitle
                            accent: "signal"
                            horizontalPadding: Appearance.padding.normal
                            verticalPadding: Appearance.padding.small
                            onClicked: {
                                if (Config.appearance.highContrast)
                                    Actions.setHighContrast(false);
                                PreviewTransaction.previewComposition(modelData);
                            }
                        }
                    }
                }

                // Visual Personalities (Cozy + Signal default)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    StyledText {
                        text: qsTr("Visual Personality")
                        font.weight: Appearance.font.weight.strong
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        text: qsTr("%1 · %2").arg(Appearance.personality.surfaceStyle).arg(root.activeWorkspaceFace)
                        mono: true
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Appearance.spacing.small
                    rowSpacing: Appearance.spacing.small

                    Repeater {
                        model: root.personalityChoices

                        delegate: StyledRect {
                            id: persTile

                            required property var modelData

                            readonly property bool selected: root.activePersonalityId === modelData.id

                            Layout.fillWidth: true
                            implicitHeight: persRow.implicitHeight + Appearance.padding.small * 2
                            radius: Appearance.personality.effectiveRounding.small
                            color: selected ? Signal.palette.signalWell : Signal.palette.panel
                            border.width: selected ? Appearance.personality.borderWidth : 1
                            border.color: selected ? Signal.palette.signal : (modelData.isDefault ? Signal.palette.ruleStrong : Signal.palette.rule)

                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("%1 personality (%2)").arg(persTile.modelData.label).arg(persTile.modelData.detail)
                            Accessible.checked: persTile.selected

                            Interactive {
                                color: persTile.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                onClicked: PreviewTransaction.previewPersonality(persTile.modelData.id)
                            }

                            RowLayout {
                                id: persRow

                                anchors.fill: parent
                                anchors.margins: Appearance.padding.small
                                spacing: Appearance.spacing.small

                                Glyph {
                                    name: persTile.modelData.icon
                                    color: persTile.selected ? Signal.palette.onSignalWell : Signal.palette.signal
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        text: persTile.modelData.label
                                        font.weight: persTile.selected ? Appearance.font.weight.strong : Appearance.font.weight.medium
                                        color: persTile.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    StyledText {
                                        text: persTile.modelData.detail
                                        mono: true
                                        font.pointSize: Appearance.font.size.small
                                        color: persTile.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }
                }

                // Theme Polarity + High Contrast
                StyledText {
                    text: qsTr("Polarity & contrast")
                    font.weight: Appearance.font.weight.strong
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Repeater {
                        model: root.polarityChoices

                        delegate: ToggleButton {
                            required property var modelData

                            toggled: modelData.id === "hornero-signal-contrast"
                                ? Config.appearance.highContrast
                                : (!Config.appearance.highContrast && root.activeThemeId === modelData.id)
                            icon: modelData.icon
                            label: modelData.label
                            accent: "signal"
                            horizontalPadding: Appearance.padding.normal
                            verticalPadding: Appearance.padding.small
                            onClicked: {
                                if (modelData.id === "hornero-signal-contrast") {
                                    Actions.setHighContrast(!Config.appearance.highContrast);
                                } else {
                                    if (Config.appearance.highContrast)
                                        Actions.setHighContrast(false);
                                    PreviewTransaction.previewTheme(modelData.id);
                                }
                            }
                        }
                    }
                }

                // Argentine Originals & Signal Palettes
                StyledText {
                    text: qsTr("Palettes & Argentine Originals")
                    font.weight: Appearance.font.weight.strong
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Repeater {
                        model: root.curatedThemes

                        delegate: TextButton {
                            required property var modelData

                            type: root.activeThemeId === modelData.id ? TextButton.Filled : TextButton.Tonal
                            text: modelData.label
                            horizontalPadding: Appearance.padding.normal
                            verticalPadding: Appearance.padding.small
                            onClicked: {
                                if (Config.appearance.highContrast && modelData.id !== "hornero-signal-contrast")
                                    Actions.setHighContrast(false);
                                PreviewTransaction.previewTheme(modelData.id);
                            }
                        }
                    }
                }

                // Chromatic live accents
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    StyledText {
                        text: qsTr("Chromatic accent")
                        font.weight: Appearance.font.weight.strong
                    }

                    Item { Layout.fillWidth: true }

                    Repeater {
                        model: root.chromaticVariants

                        delegate: TextButton {
                            required property var modelData

                            type: TextButton.Tonal
                            text: modelData.label
                            horizontalPadding: Appearance.padding.small
                            verticalPadding: Appearance.padding.small
                            onClicked: PreviewTransaction.previewChromaticVariant(modelData.id)
                        }
                    }
                }

                // Licensed Argentine wallpapers (MIT / CC BY 2.0 only)
                StyledText {
                    text: qsTr("Licensed Argentine landscapes")
                    font.weight: Appearance.font.weight.strong
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Repeater {
                        model: root.licensedWallpapers

                        delegate: StyledRect {
                            id: wallRow

                            required property var modelData

                            readonly property bool selected: root.activeWallpaperPath === modelData.path

                            Layout.fillWidth: true
                            implicitHeight: wallInner.implicitHeight + Appearance.padding.small * 2
                            radius: Appearance.personality.effectiveRounding.small
                            color: selected ? Signal.palette.signalWell : Signal.palette.panel
                            border.width: Appearance.personality.borderWidth
                            border.color: selected ? Signal.palette.signal : Signal.palette.rule

                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.title
                            Accessible.checked: selected

                            Interactive {
                                color: wallRow.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                onClicked: PreviewTransaction.previewWallpaper(wallRow.modelData.path)
                            }

                            RowLayout {
                                id: wallInner

                                anchors.fill: parent
                                anchors.margins: Appearance.padding.small
                                spacing: Appearance.spacing.small

                                Glyph {
                                    name: wallRow.selected ? "circle-check" : "photo"
                                    color: wallRow.selected ? Signal.palette.onSignalWell : Signal.palette.signal
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        text: wallRow.modelData.title
                                        font.weight: wallRow.selected ? Appearance.font.weight.strong : Appearance.font.weight.regular
                                        color: wallRow.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                    }

                                    StyledText {
                                        text: wallRow.modelData.credit
                                        mono: true
                                        font.pointSize: Appearance.font.size.small
                                        color: wallRow.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                    }
                                }
                            }
                        }
                    }
                }

                // Bar layouts
                StyledText {
                    text: qsTr("Shell bar layout")
                    font.weight: Appearance.font.weight.strong
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Repeater {
                        model: root.layoutChoices

                        delegate: ToggleButton {
                            required property var modelData

                            toggled: root.activeLayoutPreset === modelData.id
                            icon: modelData.icon
                            label: modelData.label
                            accent: "cue"
                            horizontalPadding: Appearance.padding.normal
                            verticalPadding: Appearance.padding.small
                            onClicked: PreviewTransaction.previewLayout(modelData.id)
                        }
                    }
                }

                // Motion preference
                SwitchRow {
                    Layout.fillWidth: true
                    label: qsTr("Reduced motion")
                    checked: Config.appearance.reducedMotion
                    onToggled: checked => Actions.setReducedMotion(checked)
                }
            }
        }

        // Right 54% live desktop mini-canvas + preview transaction bar
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.fillHeight: true
            spacing: Appearance.spacing.normal

            LiveDesktopMini {
                Layout.fillWidth: true
                Layout.fillHeight: true
                wallpaperSource: root.activeWallpaperPath
                layoutPreset: root.activeLayoutPreset
                themeName: root.activeThemeId
                personalityId: root.activePersonalityId
                experienceMode: root.activeExperienceMode
                workspaceFace: root.activeWorkspaceFace
            }

            PreviewTxBar {
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Need deeper palette or font tuning later? Appearance settings are one click away.")
                    font.pointSize: Appearance.font.size.smaller
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }

                TextButton {
                    type: TextButton.Tonal
                    text: qsTr("Open Layout Picker")
                    onClicked: Actions.openLayoutPicker()
                }
            }
        }
    }
}
