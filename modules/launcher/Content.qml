pragma ComponentBehavior: Bound

import "services"
import qs.components
import qs.components.atmosphere
import qs.components.controls
import qs.modules.apps
import qs.modules.instruments as Instruments
import qs.services
import qs.config
import Quickshell
import QtQuick

Item {
    id: root

    required property PersistentProperties visibilities
    required property var panels
    required property real maxHeight

    readonly property int padding: Appearance.padding.larger
    readonly property int rounding: Appearance.rounding.small
    readonly property bool searchOnTop: Config.launcher.searchPosition === "top"
    readonly property string launcherEdge: ["top", "center"].includes(Config.launcher.edge) ? Config.launcher.edge : "bottom"
    readonly property real topCornerRadius: launcherEdge === "top" ? 0 : VisualTokens.surfaceRadius
    readonly property real bottomCornerRadius: launcherEdge === "bottom" ? 0 : VisualTokens.surfaceRadius
    readonly property string modeLabel: {
        const st = list.currentList?.state ?? "";
        if (list.showWallpapers)
            return qsTr("Wallpaper");
        if (st === "plugin")
            return Providers.providerFor(search.text)?.section || qsTr("Extension");
        return ({
                "apps": qsTr("Launch"),
                "actions": qsTr("Command"),
                "calc": qsTr("Calculate"),
                "win": qsTr("Windows"),
                "clip": qsTr("Clipboard"),
                "emoji": qsTr("Emoji"),
                "file": qsTr("Files"),
                "ai": qsTr("Ask"),
                "appearance": qsTr("Theme"),
                "plugin": qsTr("Extension")
            })[st] ?? qsTr("Launch");
    }

    implicitWidth: listWrapper.width + padding * 2
    implicitHeight: header.height + (categoryBar.visible ? categoryBar.implicitHeight + 8 : 0) + listWrapper.height + searchWrapper.height + padding * 2 + 1

    AtmosphereTexture {
        topLeftRadius: root.topCornerRadius
        topRightRadius: root.topCornerRadius
        bottomLeftRadius: root.bottomCornerRadius
        bottomRightRadius: root.bottomCornerRadius
    }

    // Header: channel eyebrow left, result count + key cues right.
    Item {
        id: header

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.padding + 4
        anchors.rightMargin: root.padding + 4
        height: 32

        // The channel is an enum, so it wears the engraved plate.
        Plate {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.modeLabel
            color: Signal.palette.ink
        }

        Instruments.Eyebrow {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            label: (list.currentList?.fileStatus ?? "") !== "" ? list.currentList.fileStatus : ((list.currentList?.count ?? 0) === 1 ? qsTr("1 match") : qsTr("%1 matches").arg(list.currentList?.count ?? 0))
        }
    }

    Rectangle {
        id: headerRule

        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        color: Signal.palette.rule
    }

    Flow {
        id: categoryBar

        readonly property var categories: [
            { id: "", label: qsTr("All") },
            { id: "development", label: qsTr("Development") },
            { id: "internet", label: qsTr("Internet") },
            { id: "multimedia", label: qsTr("Multimedia") },
            { id: "system", label: qsTr("System") }
        ]

        visible: Config.launcher.showCategoryBar && (list.currentList?.state ?? "apps") === "apps" && !list.showWallpapers
        anchors.top: root.searchOnTop ? searchWrapper.bottom : headerRule.bottom
        anchors.topMargin: visible ? 8 : 0
        anchors.left: parent.left
        anchors.leftMargin: root.padding + 4
        anchors.right: parent.right
        anchors.rightMargin: root.padding + 4
        spacing: Appearance.spacing.small

        Repeater {
            model: categoryBar.categories

            delegate: ToggleButton {
                id: catChip

                required property var modelData

                toggled: Apps.categoryFilter === modelData.id
                label: modelData.label
                accent: "signal"
                horizontalPadding: Appearance.padding.normal
                verticalPadding: Appearance.padding.smaller
                onClicked: Apps.setCategoryFilter(catChip.modelData.id)
            }
        }
    }

    Item {
        id: listWrapper

        implicitWidth: list.width
        implicitHeight: list.height + root.padding

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: root.searchOnTop ? (categoryBar.visible ? categoryBar.bottom : searchWrapper.bottom) : undefined
        anchors.topMargin: root.searchOnTop ? root.padding : 0
        anchors.bottom: root.searchOnTop ? undefined : searchWrapper.top
        anchors.bottomMargin: root.searchOnTop ? 0 : root.padding

        ContentList {
            id: list

            content: root
            visibilities: root.visibilities
            panels: root.panels
            maxHeight: root.maxHeight - searchWrapper.implicitHeight - header.height - (categoryBar.visible ? categoryBar.implicitHeight + 8 : 0) - root.padding * 3
            search: search
            padding: root.padding
            rounding: root.rounding
        }
    }

    // Command prompt: a sunken input well with a `signal` prompt mark.
    // The query is typed in Plex Mono, like a command line.
    Instruments.Well {
        id: searchWrapper

        border.color: search.activeFocus ? Signal.palette.ruleStrong : Signal.palette.rule

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: root.searchOnTop ? headerRule.bottom : undefined
        anchors.bottom: root.searchOnTop ? undefined : parent.bottom
        anchors.margins: root.padding

        implicitHeight: Math.max(searchIcon.implicitHeight, search.implicitHeight, clearIcon.implicitHeight)

        StyledText {
            id: searchIcon

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12

            mono: true
            text: "›"
            color: Signal.palette.signal
            font.pointSize: Appearance.font.size.large
            font.weight: Font.DemiBold
            Accessible.ignored: true
        }

        StyledTextField {
            id: search

            // Vim mode routes Tab/Shift+Tab to the result list.
            trapTab: !Config.launcher.vimKeybinds

            anchors.left: searchIcon.right
            // While the legend is hidden the field runs up to the clear
            // glyph, the legend's old slot (8 px gap kept).
            anchors.right: keyLegend.visible ? keyLegend.left : clearIcon.left
            anchors.leftMargin: Appearance.spacing.small
            anchors.rightMargin: Appearance.spacing.small + (keyLegend.visible ? 0 : keyLegend.anchors.rightMargin)

            topPadding: Appearance.padding.larger
            bottomPadding: Appearance.padding.larger
            font.family: Appearance.font.family.mono
            font.pointSize: Appearance.font.size.larger

            placeholderText: qsTr("search apps, or %1 for commands").arg(Config.launcher.actionPrefix)

            onAccepted: {
                const currentItem = list.currentList?.currentItem;
                if (currentItem) {
                    if (list.showWallpapers) {
                        Wallpapers.setWallpaper(currentItem.modelData.path);
                        root.visibilities.launcher = false;
                    } else if (typeof currentItem.onClicked === "function") {
                        currentItem.onClicked();
                    } else if (text.startsWith(Config.launcher.actionPrefix)) {
                        const routedState = Providers.stateFor(text);
                        if (routedState === "calc" || routedState === "file" || routedState === "clip" || routedState === "emoji" || routedState === "ai")
                            currentItem.onClicked();
                        else
                            currentItem.modelData?.onClicked?.(list.currentList);
                    } else if (currentItem.isCatalog) {
                        AppsStore.open(currentItem.modelData.id);
                        root.visibilities.launcher = false;
                    } else {
                        Apps.launch(currentItem.modelData);
                        root.visibilities.launcher = false;
                    }
                } else if (Providers.stateFor(text) === "wallpaper") {
                    const q = Providers.queryText(text).trim();
                    root.visibilities.launcher = false;
                    Qt.callLater(() => Wallpapers.openGallery(q));
                }
            }

            Keys.onUpPressed: list.currentList?.decrementCurrentIndex()
            Keys.onDownPressed: list.currentList?.incrementCurrentIndex()

            // Escape handled centrally (Drawers.dismissTopmost).

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Delete && list.currentList?.state === "clip") {
                    if (event.modifiers & Qt.ShiftModifier) {
                        Clipboard.clear();
                        event.accepted = true;
                        return;
                    }
                    if (!search.selectedText && search.cursorPosition === search.text.length) {
                        const item = list.currentList?.currentItem;
                        if (item && typeof item.removeSelf === "function") {
                            item.removeSelf();
                            event.accepted = true;
                            return;
                        }
                    }
                }

                if (!Config.launcher.vimKeybinds)
                    return;

                if (event.modifiers & Qt.ControlModifier) {
                    if (event.key === Qt.Key_J) {
                        list.currentList?.incrementCurrentIndex();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_K) {
                        list.currentList?.decrementCurrentIndex();
                        event.accepted = true;
                    }
                } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                    list.currentList?.decrementCurrentIndex();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab) {
                    list.currentList?.incrementCurrentIndex();
                    event.accepted = true;
                }
            }

            Component.onCompleted: forceActiveFocus()

            Connections {
                target: root.visibilities

                function onLauncherChanged(): void {
                    if (!root.visibilities.launcher) {
                        search.text = "";
                        Apps.setCategoryFilter("");
                        // Closing the launcher (including the
                        // central Escape cascade) cancels any
                        // in-flight inline ask.
                        InlineAsk.cancel("launcher");
                    } else {
                        search.forceActiveFocus();
                        Qt.callLater(() => search.forceActiveFocus());
                    }
                }

                function onSessionChanged(): void {
                    if (!root.visibilities.session)
                        search.forceActiveFocus();
                }
            }
        }

        // Key legend: muted, hidden while typing to keep the line clean.
        Instruments.Eyebrow {
            id: keyLegend

            anchors.right: clearIcon.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            // Natural (implicit) width only: sizing `width` from its own
            // `implicitWidth` here was a binding loop, and the search field
            // switches its right anchor while the legend is hidden instead.
            visible: search.text === ""
            label: qsTr("↑↓  ⏎  esc")
        }

        Item {
            id: clearIcon

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 8

            implicitWidth: search.text ? 28 : 0
            implicitHeight: 28
            visible: search.text !== ""
            opacity: search.text ? 1 : 0

            Interactive {
                id: mouse

                radius: Appearance.rounding.small
                // Never bind `focus` to `!disabled`: when the first character is
                // typed (`"" -> "x"`), flipping `focus` from false to true steals
                // activeFocus away from `search` and drops subsequent keystrokes.
                focus: false
                activeFocusOnTab: search.text !== ""
                disabled: !search.text
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Clear search")

                function onClicked(): void {
                    search.text = "";
                    search.forceActiveFocus();
                }
            }

            Glyph {
                anchors.centerIn: parent
                name: "x"
                color: Signal.palette.inkMuted
                Accessible.ignored: true
            }

            Behavior on implicitWidth {
                Anim {
                    duration: Appearance.anim.durations.short
                }
            }

            Behavior on opacity {
                Anim {
                    duration: Appearance.anim.durations.short
                }
            }
        }
    }

    // Atmosphere: warm lamp, soft inner light, vignette, grain (section 17).
    AtmosphereLayer {
        lampOrigin: root.launcherEdge === "top" ? "bottom" : "top"
        lampReach: 0.8
        topLeftRadius: root.topCornerRadius
        topRightRadius: root.topCornerRadius
        bottomLeftRadius: root.bottomCornerRadius
        bottomRightRadius: root.bottomCornerRadius
    }
}
