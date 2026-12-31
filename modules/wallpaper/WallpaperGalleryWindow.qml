pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import qs.utils
import Quickshell
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import "discoverhelpers.js" as DiscoverHelpers

// Floating Cinematic Diagonal Wallpaper Gallery & Contextual Toolbar.
// Lives over the live desktop so GPU Circular/Multi-Mode wallpaper reveals
// stay visible right behind the gallery.
FocusScope {
    id: gallery

    property string hostScreenName: ""
    property string initialSearchQuery: ""

    signal closeRequested()

    property string viewMode: "carousel" // "carousel" | "grid" | "list"
    property bool gridMode: false
    property string sourceTab: "local" // "local" | "favorites" | "discover"
    property string searchQuery: ""
    property string resolutionFilter: "all" // "all" | "1080p" | "4k"
    property string targetMonitor: "" // "" = all monitors
    property int selectedIndex: 0
    property bool _preservePointerMode: false

    // Compatibility aliases for callers/tests inspecting gallery discovery state directly.
    property alias discoverSource: discoverService.activeSource
    readonly property alias discoverResults: discoverService.results
    readonly property alias discoverLoading: discoverService.loading
    readonly property alias discoverError: discoverService.error
    readonly property alias lastDiscoverQuery: discoverService.lastQuery
    readonly property alias _discoverSeq: discoverService._discoverSeq
    readonly property alias downloadingUrl: discoverService.downloadingUrl
    readonly property alias pendingOriginX: discoverService.pendingOriginX
    readonly property alias pendingOriginY: discoverService.pendingOriginY
    readonly property alias _downloadSeq: discoverService._downloadSeq

    readonly property var transitionModes: [
        "circular", "diagonal", "aperture", "crossfade", "scanline",
        "iris", "wipe", "zoom", "curtain", "fade-black"
    ]
    readonly property var resolutionModes: ["all", "1080p", "4k"]

    readonly property string activeAppliedPath: Wallpapers.wallpaperForScreen(targetMonitor || hostScreenName)

    readonly property var localItems: {
        const raw = Wallpapers.list || [];
        const _favs = Wallpapers.favorites;
        const _resMap = Wallpapers.resolutionMap;
        const filterColor = (Wallpapers.colorFilter || "").toLowerCase();
        const q = (searchQuery || "").trim().toLowerCase();
        const resMode = resolutionFilter;
        const out = [];
        const seen = ({});

        for (let i = 0; i < raw.length; i++) {
            const entry = raw[i];
            if (!entry || entry.isDir || !entry.path)
                continue;
            const path = String(entry.path);
            if (seen[path])
                continue;
            seen[path] = true;
            const name = String(entry.name || entry.relativePath || path);
            const lowerName = name.toLowerCase();
            if (!Images.isValidImageByName(lowerName) && !Images.isAnimatedImage(lowerName))
                continue;
            if (sourceTab === "favorites" && !Wallpapers.isFavorite(path))
                continue;
            if (filterColor && !lowerName.includes(filterColor) && !path.toLowerCase().includes(filterColor))
                continue;
            if (q && !lowerName.includes(q) && !Strings.wallpaperDisplayName(name).toLowerCase().includes(q))
                continue;
            if (resMode !== "all") {
                const dim = Wallpapers.resolutionFor(path);
                if (!dim || !dim.width || !dim.height)
                    continue;
                if (resMode === "1080p" && (dim.width < 1920 || dim.height < 1080))
                    continue;
                if (resMode === "4k" && (dim.width < 3840 || dim.height < 2160))
                    continue;
            }
            out.push({
                "path": path,
                "name": name,
                "isRemote": false,
                "width": _resMap[path]?.width ?? 0,
                "height": _resMap[path]?.height ?? 0
            });
        }
        return out;
    }

    readonly property var remoteFilteredItems: {
        const raw = discoverService.results || [];
        const filterColor = (Wallpapers.colorFilter || "").toLowerCase();
        const resMode = resolutionFilter;
        return raw.filter(item => {
            if (filterColor) {
                const hay = `${item.name || ""} ${item.tags || ""} ${item.color || ""}`.toLowerCase();
                if (!hay.includes(filterColor))
                    return false;
            }
            if (resMode === "1080p" && ((item.width || 0) < 1920 || (item.height || 0) < 1080))
                return false;
            if (resMode === "4k" && ((item.width || 0) < 3840 || (item.height || 0) < 2160))
                return false;
            return true;
        });
    }

    readonly property var displayModel: sourceTab === "discover" ? remoteFilteredItems : localItems
    readonly property var currentEntry: (displayModel.length > 0 && selectedIndex >= 0 && selectedIndex < displayModel.length)
        ? displayModel[selectedIndex]
        : null

    readonly property bool portraitMode: gallery.height > gallery.width
    readonly property real stageAvailableH: stage.height > 0 ? stage.height : Math.max(240, gallery.height - 200)
    readonly property real maxCardWByStage: Math.max(200, gallery.width - Appearance.padding.large * 4)
    // Reserve headerPill + floatingToolbar clearances so even at 1.18x focus scale the center card never touches chrome.
    readonly property real maxCardHByStage: Math.max(150, (stageAvailableH - Appearance.padding.normal * 2) / 1.18)
    readonly property real _targetCardH: portraitMode
        ? Math.round(Math.min(460, gallery.width * 0.72) * 0.62)
        : Math.max(210, Math.min(360, stageAvailableH * 0.34))
    readonly property real _targetCardW: portraitMode
        ? Math.min(460, gallery.width * 0.72)
        : Math.min(620, gallery.width * 0.36, Math.round(_targetCardH * 1.62))
    readonly property real cardWidth: Math.round(Math.min(_targetCardW, maxCardWByStage, maxCardHByStage * 1.62))
    readonly property real cardHeight: portraitMode
        ? Math.round(cardWidth * 0.62)
        : Math.round(cardWidth / 1.62)
    readonly property real dpr: Math.max(1.0, QsWindow.window?.devicePixelRatio ?? 1.0)

    focus: true

    onViewModeChanged: {
        const nextGrid = viewMode === "grid";
        if (gridMode !== nextGrid)
            gridMode = nextGrid;
    }

    onGridModeChanged: {
        if (gridMode && viewMode !== "grid")
            viewMode = "grid";
        else if (!gridMode && viewMode === "grid")
            viewMode = "carousel";
    }

    onDisplayModelChanged: {
        if (displayModel.length === 0) {
            selectedIndex = 0;
        } else if (selectedIndex >= displayModel.length) {
            selectedIndex = displayModel.length - 1;
        }
    }

    onSourceTabChanged: {
        selectedIndex = 0;
        if (sourceTab !== "discover")
            discoverService.cancelSearch();
    }

    function applySearchQuery(query: string): void {
        const q = (query ?? "").toString().trim();
        gallery.searchQuery = q;
        floatingToolbar.searchQuery = q;
        floatingToolbar.searchExpanded = q !== "";
        if (q !== "")
            gallery.selectedIndex = 0;
    }

    Component.onCompleted: {
        gallery.forceActiveFocus();
        Wallpapers.probeResolutions();
        const seedQuery = (gallery.initialSearchQuery || Wallpapers.pendingGalleryQuery || "").trim();
        Wallpapers.pendingGalleryQuery = "";
        if (seedQuery !== "") {
            applySearchQuery(seedQuery);
            return;
        }
        const curIdx = displayModel.findIndex(e => e.path === activeAppliedPath);
        if (curIdx >= 0)
            selectedIndex = curIdx;
    }

    onVisibleChanged: {
        if (gallery.visible)
            Qt.callLater(() => gallery.forceActiveFocus());
    }

    Component.onDestruction: {
        discoverService.cancelAll();
    }

    function cycleViewMode(): void {
        if (viewMode === "carousel")
            viewMode = "grid";
        else if (viewMode === "grid")
            viewMode = "list";
        else
            viewMode = "carousel";
    }

    function normalizedOrigin(screenX: real, screenY: real): var {
        const w = Math.max(1, gallery.width);
        const h = Math.max(1, gallery.height);
        return {
            x: Math.max(0.0, Math.min(1.0, screenX / w)),
            y: Math.max(0.0, Math.min(1.0, screenY / h))
        };
    }

    function applyPathWithOrigin(path: string, nx: real, ny: real): void {
        if (!path)
            return;
        Wallpapers.setTransitionOrigin(nx, ny);
        Wallpapers.setWallpaperForScreen(path, gallery.targetMonitor);
    }

    function activateEntry(entry: var, screenX: real, screenY: real): void {
        if (!entry)
            return;
        const pt = normalizedOrigin(screenX, screenY);
        if (entry.isRemote) {
            discoverService.download(entry, pt.x, pt.y);
            return;
        }
        applyPathWithOrigin(entry.path, pt.x, pt.y);
    }

    function moveSelection(delta: int): void {
        const len = displayModel.length;
        if (len === 0)
            return;
        if (viewMode === "carousel" && len >= 3)
            selectedIndex = ((selectedIndex + delta) % len + len) % len;
        else
            selectedIndex = Math.max(0, Math.min(len - 1, selectedIndex + delta));
    }

    function toggleSelectedFavorite(): void {
        const entry = currentEntry;
        if (!entry || entry.isRemote || !entry.path)
            return;
        Wallpapers.toggleFavorite(entry.path);
    }

    function applyRandom(): void {
        const list = displayModel;
        if (list.length === 0) {
            Wallpapers.setTransitionOrigin(0.5, 0.5);
            Wallpapers.randomWallpaper();
            return;
        }
        const pick = Math.floor(Math.random() * list.length);
        selectedIndex = pick;
        const entry = list[pick];
        if (!entry.isRemote)
            applyPathWithOrigin(entry.path, 0.5, 0.5);
    }

    function cycleMonitor(): void {
        const screens = Quickshell.screens.map(s => s.name).filter(n => !!n);
        if (screens.length === 0) {
            targetMonitor = "";
            return;
        }
        const options = [""].concat(screens);
        const idx = options.indexOf(targetMonitor);
        targetMonitor = options[(idx + 1) % options.length];
    }

    function toggleThisMonitorOnly(): void {
        const host = hostScreenName || Compositor.focusedOutputName || (Quickshell.screens[0]?.name ?? "");
        if (!host)
            return;
        targetMonitor = (targetMonitor === host) ? "" : host;
    }

    function clearCurrentMonitorOverride(): void {
        const mon = targetMonitor || hostScreenName;
        if (mon)
            Wallpapers.clearWallpaperForScreen(mon);
    }

    function cycleResolution(): void {
        const idx = resolutionModes.indexOf(resolutionFilter);
        resolutionFilter = resolutionModes[(idx + 1) % resolutionModes.length];
        if (resolutionFilter !== "all")
            Wallpapers.probeResolutions();
    }

    function cycleTransition(): void {
        const idx = transitionModes.indexOf(Config.background.wallpaperTransition);
        Config.background.wallpaperTransition = transitionModes[(idx + 1) % transitionModes.length];
        Config.save();
    }

    function cycleDiscoverSource(): void {
        discoverService.cycleSource();
    }

    function submitDiscover(query: string): void {
        discoverDebounce.stop();
        discoverService.search(query, discoverService.activeSource);
    }

    Timer {
        id: discoverDebounce

        interval: 400
        repeat: false
        onTriggered: {
            const q = gallery.searchQuery.trim();
            if (gallery.sourceTab === "discover" && q.length >= 2 && q !== discoverService.lastQuery)
                discoverService.search(q, discoverService.activeSource);
        }
    }

    onSearchQueryChanged: {
        if (sourceTab === "discover" && searchQuery.trim().length >= 2)
            discoverDebounce.restart();
        else
            discoverDebounce.stop();
    }

    function startRemoteDownload(entry: var, nx: real, ny: real): void {
        discoverService.download(entry, nx, ny);
    }

    function handleEscape(): void {
        if (floatingToolbar.searchQuery !== "") {
            floatingToolbar.collapseSearch();
            gallery.forceActiveFocus();
            return;
        }
        gallery.closeRequested();
    }

    Shortcut {
        sequences: ["Escape"]
        context: Qt.WindowShortcut
        enabled: gallery.visible
        onActivated: gallery.handleEscape()
    }

    Keys.onEscapePressed: event => {
        handleEscape();
        event.accepted = true;
    }

    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;

        if (event.key === Qt.Key_Escape) {
            handleEscape();
            event.accepted = true;
        } else if (event.key === Qt.Key_Left) {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up && viewMode === "grid") {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            const sidePad = gallery.width < 700 ? Appearance.padding.normal * 2 : Appearance.padding.large * 4;
            const cols = Math.max(1, Math.floor((gallery.width - sidePad) / (gallery.cardWidth + Appearance.spacing.normal)));
            moveSelection(-cols);
            event.accepted = true;
        } else if (event.key === Qt.Key_Down && viewMode === "grid") {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            const sidePad = gallery.width < 700 ? Appearance.padding.normal * 2 : Appearance.padding.large * 4;
            const cols = Math.max(1, Math.floor((gallery.width - sidePad) / (gallery.cardWidth + Appearance.spacing.normal)));
            moveSelection(cols);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up && viewMode === "list") {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Down && viewMode === "list") {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Home) {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            if (displayModel.length > 0)
                selectedIndex = 0;
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
            if (stage.activeFocus)
                FocusMode.reportFocus(false);
            if (displayModel.length > 0)
                selectedIndex = displayModel.length - 1;
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            activateEntry(currentEntry, gallery.width * 0.5, gallery.height * 0.5);
            event.accepted = true;
        } else if (!ctrl && !alt && event.key === Qt.Key_F) {
            toggleSelectedFavorite();
            event.accepted = true;
        } else if (!ctrl && !alt && event.key === Qt.Key_R) {
            applyRandom();
            event.accepted = true;
        } else if (!ctrl && !alt && event.key === Qt.Key_G) {
            viewMode = viewMode === "grid" ? "carousel" : "grid";
            event.accepted = true;
        } else if (!ctrl && !alt && event.key === Qt.Key_L) {
            viewMode = viewMode === "list" ? "carousel" : "list";
            event.accepted = true;
        } else if ((ctrl && event.key === Qt.Key_F) || (!ctrl && !alt && event.key === Qt.Key_Slash)) {
            floatingToolbar.focusSearchInput();
            event.accepted = true;
        }
    }

    DiscoverService {
        id: discoverService

        onResultsUpdated: gallery.selectedIndex = 0
        onDownloadCompleted: (localPath, originX, originY) => {
            gallery.applyPathWithOrigin(localPath, originX, originY);
        }
    }

    // Top floating Signal Bezel header pill.
    StyledRect {
        id: headerPill

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Appearance.padding.large
        implicitWidth: Math.min(gallery.width - Appearance.padding.large * 2, headerRow.implicitWidth + Appearance.padding.large * 2)
        implicitHeight: headerRow.implicitHeight + Appearance.padding.small * 2
        radius: Appearance.rounding.normal
        color: Qt.alpha(Signal.palette.panel, 0.96)
        border.width: 1
        border.color: Signal.light ? Signal.palette.ruleStrong : Signal.palette.rule

        RowLayout {
            id: headerRow

            anchors.fill: parent
            anchors.leftMargin: Appearance.padding.large
            anchors.rightMargin: Appearance.padding.large
            spacing: Appearance.spacing.normal

            Glyph {
                name: "wallpaper"
                color: Signal.palette.signal
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                Layout.fillWidth: gallery.width < 960
                text: qsTr("Wallpaper Gallery")
                color: Signal.palette.ink
                font.pointSize: Appearance.font.size.normal
                font.weight: Appearance.font.weight.medium
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            StyledText {
                text: qsTr("%1 items").arg(gallery.displayModel.length)
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                visible: gallery.width >= 960
                text: qsTr("←/→ Browse · Enter Apply · F Favorite · R Random · G Grid · L List · / Search · Esc Close")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            IconButton {
                icon: "x"
                type: IconButton.Text
                accessibleName: qsTr("Close wallpaper gallery")
                onClicked: gallery.closeRequested()
            }
        }
    }

    // Center gallery stage (Diagonal Carousel, Responsive Grid, or Accessible List).
    FocusScope {
        id: stage

        anchors.top: headerPill.bottom
        anchors.bottom: floatingToolbar.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: Appearance.spacing.normal
        anchors.bottomMargin: Appearance.spacing.normal

        // ── Mode A: Cinematic Diagonal Parallelogram Ribbon ─────────────
        Loader {
            id: carouselLoader

            anchors.fill: parent
            active: gallery.viewMode === "carousel" && gallery.displayModel.length > 0

            sourceComponent: Item {
                anchors.fill: parent

                WheelHandler {
                    id: ribbonWheel

                    property real accum: 0

                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const resetPhase = event.phase === Qt.ScrollBegin || event.phase === Qt.ScrollEnd;
                        const res = DiscoverHelpers.accumulateWheelStep(
                            accum,
                            resetPhase,
                            event.angleDelta.x,
                            event.angleDelta.y,
                            event.pixelDelta.x,
                            event.pixelDelta.y
                        );
                        accum = res.accum;
                        if (res.steps !== 0) {
                            const keepPointer = !FocusMode.keyboard;
                            if (keepPointer)
                                gallery._preservePointerMode = true;
                            const dir = res.steps > 0 ? 1 : -1;
                            const count = Math.abs(res.steps);
                            for (let i = 0; i < count; i++)
                                gallery.moveSelection(dir);
                            if (keepPointer)
                                gallery._preservePointerMode = false;
                        }
                    }
                }

                PathView {
                    id: ribbon

                    readonly property int itemCount: gallery.displayModel.length
                    readonly property real slantInset: Choreography.morph ? (gallery.cardHeight * 0.20) : 0
                    readonly property real effectiveCardSpan: Math.max(120, gallery.cardWidth - slantInset)
                    readonly property real slotStride: Math.max(1, Math.round(effectiveCardSpan * 1.01 + 22))
                    readonly property int desiredOddSlots: {
                        const needed = Math.max(3, Math.ceil(Math.max(1, width) / slotStride) + 2);
                        return (needed % 2 === 0) ? (needed + 1) : needed;
                    }
                    readonly property int visibleSlots: {
                        if (itemCount <= 1)
                            return 1;
                        if (itemCount === 2)
                            return 2;
                        const maxOdd = (itemCount % 2 === 1) ? itemCount : (itemCount - 1);
                        return Math.min(desiredOddSlots, maxOdd);
                    }
                    readonly property real pathSpan: visibleSlots * slotStride

                    anchors.fill: parent
                    model: gallery.displayModel
                    currentIndex: gallery.selectedIndex
                    pathItemCount: visibleSlots
                    cacheItemCount: 2
                    clip: false
                    interactive: itemCount > 1

                    preferredHighlightBegin: 0.5
                    preferredHighlightEnd: 0.5
                    highlightRangeMode: PathView.StrictlyEnforceRange
                    highlightMoveDuration: Choreography.reducedMotion ? 0 : Choreography.medium
                    snapMode: PathView.SnapToItem

                    onCurrentIndexChanged: {
                        if (gallery.selectedIndex !== currentIndex && currentIndex >= 0)
                            gallery.selectedIndex = currentIndex;
                    }

                    onCurrentItemChanged: {
                        if (stage.activeFocus && FocusMode.keyboard && currentItem) {
                            const target = currentItem.cardItem;
                            if (target)
                                target.forceActiveFocus(Qt.TabFocusReason);
                        }
                    }

                    Connections {
                        target: gallery
                        function onSelectedIndexChanged(): void {
                            if (ribbon.currentIndex !== gallery.selectedIndex)
                                ribbon.currentIndex = gallery.selectedIndex;
                        }
                    }

                    path: Path {
                        startX: ribbon.width * 0.5 - ribbon.pathSpan * 0.5
                        startY: ribbon.height * 0.5

                        PathAttribute {
                            name: "edgeOpacity"
                            value: ribbon.visibleSlots >= 3 ? 0.0 : 1.0
                        }
                        PathLine {
                            x: ribbon.width * 0.5 - ribbon.pathSpan * 0.45
                            y: ribbon.height * 0.5
                        }
                        PathAttribute {
                            name: "edgeOpacity"
                            value: 1.0
                        }
                        PathLine {
                            x: ribbon.width * 0.5 + ribbon.pathSpan * 0.45
                            y: ribbon.height * 0.5
                        }
                        PathAttribute {
                            name: "edgeOpacity"
                            value: 1.0
                        }
                        PathLine {
                            x: ribbon.width * 0.5 + ribbon.pathSpan * 0.5
                            y: ribbon.height * 0.5
                        }
                        PathAttribute {
                            name: "edgeOpacity"
                            value: ribbon.visibleSlots >= 3 ? 0.0 : 1.0
                        }
                    }

                    delegate: FocusScope {
                        id: ribbonSlot

                        required property var modelData
                        required property int index
                        readonly property Item cardItem: slotCard

                        width: gallery.cardWidth
                        height: gallery.cardHeight
                        z: slotCard.z
                        opacity: (PathView.edgeOpacity ?? 1.0) * slotCard.depthOpacity

                        CarouselCard {
                            id: slotCard

                            anchors.centerIn: parent
                            modelData: ribbonSlot.modelData
                            index: ribbonSlot.index
                            isSelected: ribbonSlot.index === gallery.selectedIndex
                            isCurrent: !ribbonSlot.modelData.isRemote && ribbonSlot.modelData.path === gallery.activeAppliedPath
                            isFavorite: !ribbonSlot.modelData.isRemote && Wallpapers.isFavorite(ribbonSlot.modelData.path)
                            isDownloading: ribbonSlot.modelData.isRemote && discoverService.downloadingUrl === (ribbonSlot.modelData.url || ribbonSlot.modelData.thumbUrl)
                            proxiedThumbSource: ribbonSlot.modelData.isRemote ? discoverService.thumbLocalSource(ribbonSlot.modelData.thumbUrl || ribbonSlot.modelData.url || "") : ""
                            carouselMode: true
                            suppressFocusReport: gallery._preservePointerMode
                            cardWidth: gallery.cardWidth
                            cardHeight: gallery.cardHeight
                            distanceFromFocus: ribbon.width > 0
                                ? ((ribbonSlot.x + ribbonSlot.width * 0.5) - (ribbon.width * 0.5)) / ribbon.slotStride
                                : (ribbonSlot.index - gallery.selectedIndex)

                            onSelectedRequested: {
                                const keepPointer = !FocusMode.keyboard;
                                if (keepPointer)
                                    gallery._preservePointerMode = true;
                                gallery.selectedIndex = ribbonSlot.index;
                                if (keepPointer)
                                    gallery._preservePointerMode = false;
                            }
                            onActivated: (originX, originY) => {
                                const keepPointer = !FocusMode.keyboard;
                                if (keepPointer)
                                    gallery._preservePointerMode = true;
                                gallery.selectedIndex = ribbonSlot.index;
                                if (keepPointer)
                                    gallery._preservePointerMode = false;
                                gallery.activateEntry(ribbonSlot.modelData, originX, originY);
                            }
                            onFavoriteToggled: {
                                if (!ribbonSlot.modelData.isRemote)
                                    Wallpapers.toggleFavorite(ribbonSlot.modelData.path);
                            }
                        }
                    }
                }
            }
        }

        // ── Mode B: Accessible Grid Mode ────────────────────────────────
        Loader {
            id: gridLoader

            anchors.fill: parent
            anchors.leftMargin: gallery.width < 700 ? Appearance.padding.normal : Appearance.padding.large * 2
            anchors.rightMargin: gallery.width < 700 ? Appearance.padding.normal : Appearance.padding.large * 2
            active: gallery.viewMode === "grid" && gallery.displayModel.length > 0

            sourceComponent: GridView {
                id: gridView

                readonly property int columnsCount: Math.max(1, Math.floor(width / (gallery.cardWidth + Appearance.spacing.normal)))

                anchors.fill: parent
                cellWidth: width / columnsCount
                cellHeight: gallery.cardHeight + Appearance.spacing.large
                model: gallery.displayModel
                currentIndex: gallery.selectedIndex
                clip: true
                keyNavigationEnabled: false

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: gridView
                }

                onCurrentIndexChanged: {
                    if (gallery.selectedIndex !== currentIndex && currentIndex >= 0)
                        gallery.selectedIndex = currentIndex;
                }

                onCurrentItemChanged: {
                    if (stage.activeFocus && FocusMode.keyboard && currentItem) {
                        const target = currentItem.cardItem;
                        if (target)
                            target.forceActiveFocus(Qt.TabFocusReason);
                    }
                }

                Connections {
                    target: gallery
                    function onSelectedIndexChanged(): void {
                        if (gridView.currentIndex !== gallery.selectedIndex) {
                            gridView.currentIndex = gallery.selectedIndex;
                            gridView.positionViewAtIndex(gallery.selectedIndex, GridView.Contain);
                        }
                    }
                }

                delegate: FocusScope {
                    id: gridSlot

                    required property var modelData
                    required property int index
                    readonly property Item cardItem: gridCard

                    width: gridView.cellWidth
                    height: gridView.cellHeight

                    CarouselCard {
                        id: gridCard

                        anchors.centerIn: parent
                        modelData: gridSlot.modelData
                        index: gridSlot.index
                        isSelected: gridSlot.index === gallery.selectedIndex
                        isCurrent: !gridSlot.modelData.isRemote && gridSlot.modelData.path === gallery.activeAppliedPath
                        isFavorite: !gridSlot.modelData.isRemote && Wallpapers.isFavorite(gridSlot.modelData.path)
                        isDownloading: gridSlot.modelData.isRemote && discoverService.downloadingUrl === (gridSlot.modelData.url || gridSlot.modelData.thumbUrl)
                        proxiedThumbSource: gridSlot.modelData.isRemote ? discoverService.thumbLocalSource(gridSlot.modelData.thumbUrl || gridSlot.modelData.url || "") : ""
                        carouselMode: false
                        suppressFocusReport: gallery._preservePointerMode
                        cardWidth: Math.max(160, Math.min(gallery.cardWidth, gridView.cellWidth - Appearance.spacing.normal))
                        cardHeight: Math.round(cardWidth * 9 / 16)

                        onActivated: (originX, originY) => {
                            const keepPointer = !FocusMode.keyboard;
                            if (keepPointer)
                                gallery._preservePointerMode = true;
                            gallery.selectedIndex = gridSlot.index;
                            if (keepPointer)
                                gallery._preservePointerMode = false;
                            gallery.activateEntry(gridSlot.modelData, originX, originY);
                        }
                        onFavoriteToggled: {
                            if (!gridSlot.modelData.isRemote)
                                Wallpapers.toggleFavorite(gridSlot.modelData.path);
                        }
                    }
                }
            }
        }

        // ── Mode C: Accessible List Mode ────────────────────────────────
        Loader {
            id: listLoader

            anchors.fill: parent
            anchors.leftMargin: gallery.width < 700 ? Appearance.padding.normal : Appearance.padding.large * 2
            anchors.rightMargin: gallery.width < 700 ? Appearance.padding.normal : Appearance.padding.large * 2
            active: gallery.viewMode === "list" && gallery.displayModel.length > 0

            sourceComponent: ListView {
                id: listView

                anchors.fill: parent
                spacing: Appearance.spacing.small
                clip: true
                model: gallery.displayModel
                currentIndex: gallery.selectedIndex
                keyNavigationEnabled: false

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: listView
                }

                onCurrentIndexChanged: {
                    if (gallery.selectedIndex !== currentIndex && currentIndex >= 0)
                        gallery.selectedIndex = currentIndex;
                }

                onCurrentItemChanged: {
                    if (stage.activeFocus && FocusMode.keyboard && currentItem)
                        currentItem.forceActiveFocus(Qt.TabFocusReason);
                }

                Connections {
                    target: gallery
                    function onSelectedIndexChanged(): void {
                        if (listView.currentIndex !== gallery.selectedIndex) {
                            listView.currentIndex = gallery.selectedIndex;
                            listView.positionViewAtIndex(gallery.selectedIndex, ListView.Contain);
                        }
                    }
                }

                delegate: StyledRect {
                    id: listRow

                    required property var modelData
                    required property int index

                    readonly property bool isSelected: index === gallery.selectedIndex
                    readonly property bool isRemote: Boolean(modelData?.isRemote)
                    readonly property bool hasSafeSourceUrl: isRemote && DiscoverHelpers.isSafeSourceUrl(modelData?.sourceUrl ?? "")
                    readonly property string entryPath: modelData?.path ?? ""
                    readonly property string entryName: modelData?.name ?? modelData?.title ?? ""
                    readonly property string lowerPath: entryPath.toLowerCase()
                    readonly property bool isVideoEntry: !isRemote && Images.isVideo(lowerPath)
                    readonly property string videoPosterPath: isVideoEntry ? (Wallpapers.videoPosterMap[entryPath] ?? "") : ""
                    readonly property bool isCurrent: !isRemote && entryPath === gallery.activeAppliedPath
                    readonly property bool isFavorite: !isRemote && Wallpapers.isFavorite(entryPath)
                    readonly property string thumbSrc: {
                        if (isRemote)
                            return discoverService.thumbLocalSource(modelData?.thumbUrl || modelData?.url || "");
                        if (!entryPath)
                            return "";
                        if (isVideoEntry)
                            return videoPosterPath ? (videoPosterPath.startsWith("file://") ? videoPosterPath : `file://${videoPosterPath}`) : "";
                        return entryPath.startsWith("file://") ? entryPath : `file://${entryPath}`;
                    }

                    width: listView.width
                    height: 64
                    radius: Appearance.rounding.small
                    color: isSelected ? Qt.alpha(Signal.palette.signalWell, 0.45) : Qt.alpha(Signal.palette.panel, 0.94)
                    border.width: isSelected ? 2 : 1
                    border.color: isSelected ? Signal.palette.signal : (isCurrent ? Signal.palette.cue : Signal.palette.rule)

                    focus: true
                    activeFocusOnTab: index === gallery.selectedIndex
                    onActiveFocusChanged: {
                        if (activeFocus && !gallery._preservePointerMode)
                            FocusMode.reportFocus(listRowMouse.pressed);
                    }

                    Component.onCompleted: {
                        if (isVideoEntry && entryPath)
                            Wallpapers.ensureVideoPoster(entryPath);
                    }

                    Accessible.role: Accessible.Button
                    Accessible.name: {
                        const label = Strings.wallpaperDisplayName(entryName || entryPath);
                        return isCurrent ? qsTr("%1, current wallpaper").arg(label) : label;
                    }

                    Keys.onReturnPressed: event => {
                        const pt = listRow.mapToItem(null, listRow.width * 0.5, listRow.height * 0.5);
                        gallery.activateEntry(listRow.modelData, pt.x, pt.y);
                        event.accepted = true;
                    }
                    Keys.onEnterPressed: event => {
                        const pt = listRow.mapToItem(null, listRow.width * 0.5, listRow.height * 0.5);
                        gallery.activateEntry(listRow.modelData, pt.x, pt.y);
                        event.accepted = true;
                    }
                    Keys.onSpacePressed: event => {
                        const pt = listRow.mapToItem(null, listRow.width * 0.5, listRow.height * 0.5);
                        gallery.activateEntry(listRow.modelData, pt.x, pt.y);
                        event.accepted = true;
                    }

                    MouseArea {
                        id: listRowMouse

                        anchors.fill: parent
                        z: 0
                        cursorShape: Qt.PointingHandCursor
                        onPressedChanged: {
                            if (pressed) {
                                FocusMode.reportPointer();
                                listRow.forceActiveFocus(Qt.MouseFocusReason);
                            }
                        }
                        onClicked: mouse => {
                            const keepPointer = !FocusMode.keyboard;
                            if (keepPointer)
                                gallery._preservePointerMode = true;
                            gallery.selectedIndex = listRow.index;
                            if (keepPointer)
                                gallery._preservePointerMode = false;
                            const pt = listRow.mapToItem(null, mouse.x, mouse.y);
                            gallery.activateEntry(listRow.modelData, pt.x, pt.y);
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Appearance.padding.normal
                        anchors.rightMargin: Appearance.padding.normal
                        spacing: Appearance.spacing.normal
                        z: 2

                        ClippingRectangle {
                            Layout.preferredWidth: 80
                            Layout.preferredHeight: 46
                            radius: Appearance.rounding.small
                            color: Signal.palette.base

                            Image {
                                id: listThumb

                                anchors.fill: parent
                                asynchronous: true
                                cache: true
                                fillMode: Image.PreserveAspectCrop
                                source: listRow.thumbSrc
                                sourceSize: Qt.size(Math.round(80 * gallery.dpr), Math.round(46 * gallery.dpr))
                                opacity: status === Image.Ready ? 1 : 0
                            }

                            Glyph {
                                anchors.centerIn: parent
                                visible: listThumb.status !== Image.Ready
                                name: listRow.isVideoEntry ? "movie" : (listThumb.status === Image.Error ? "photo-off" : "photo")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.normal
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                text: Strings.wallpaperDisplayName(listRow.entryName || listRow.entryPath)
                                color: listRow.isSelected ? Signal.palette.signal : Signal.palette.ink
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.medium
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: {
                                    if (listRow.isRemote) {
                                        const bits = [];
                                        if (listRow.modelData?.source)
                                            bits.push(listRow.modelData.source);
                                        if (listRow.modelData?.author)
                                            bits.push(listRow.modelData.author);
                                        if (listRow.modelData?.license)
                                            bits.push(listRow.modelData.license);
                                        if (listRow.modelData?.width && listRow.modelData?.height)
                                            bits.push(`${listRow.modelData.width}×${listRow.modelData.height}`);
                                        return bits.join(" · ");
                                    }
                                    const res = Wallpapers.resolutionFor(listRow.entryPath);
                                    if (res && res.width && res.height)
                                        return `${res.width}×${res.height}`;
                                    return listRow.isVideoEntry ? qsTr("Video wallpaper") : "";
                                }
                                visible: text.length > 0
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }

                        StyledRect {
                            visible: listRow.isCurrent
                            implicitWidth: currentBadgeText.implicitWidth + Appearance.padding.normal
                            implicitHeight: currentBadgeText.implicitHeight + Appearance.padding.smaller
                            radius: Appearance.rounding.small
                            color: Signal.palette.signal

                            StyledText {
                                id: currentBadgeText

                                anchors.centerIn: parent
                                text: qsTr("Current")
                                color: Signal.palette.onSignal
                                font.pointSize: Appearance.font.size.small
                            }
                        }

                        IconButton {
                            visible: listRow.hasSafeSourceUrl
                            disabled: !listRow.hasSafeSourceUrl
                            icon: "external-link"
                            type: IconButton.Tonal
                            implicitWidth: Math.max(28, label.implicitHeight + padding * 2)
                            implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                            accessibleName: qsTr("Open source page")
                            stateLayer.focus: false
                            stateLayer.activeFocusOnTab: listRow.isSelected && listRow.hasSafeSourceUrl
                            onClicked: {
                                const url = String(listRow.modelData?.sourceUrl ?? "");
                                if (DiscoverHelpers.isSafeSourceUrl(url))
                                    Quickshell.execDetached(["xdg-open", url]);
                            }
                        }

                        IconButton {
                            visible: !listRow.isRemote
                            disabled: listRow.isRemote
                            icon: "heart"
                            toggle: true
                            checked: listRow.isFavorite
                            type: listRow.isFavorite ? IconButton.Filled : IconButton.Tonal
                            implicitWidth: Math.max(28, label.implicitHeight + padding * 2)
                            implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                            accessibleName: listRow.isFavorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
                            stateLayer.focus: false
                            stateLayer.activeFocusOnTab: listRow.isSelected && !listRow.isRemote
                            onClicked: Wallpapers.toggleFavorite(listRow.entryPath)
                        }
                    }

                    FocusRing {
                        z: 5
                        radius: listRow.radius + 2
                    }
                }
            }
        }

        // Empty / Discover prompt card when current view has zero items.
        StyledRect {
            anchors.centerIn: parent
            visible: gallery.displayModel.length === 0
            implicitWidth: Math.min(460, stage.width - Appearance.padding.large * 2)
            implicitHeight: emptyStageCol.implicitHeight + Appearance.padding.large * 2
            radius: Appearance.rounding.normal
            color: Qt.alpha(Signal.palette.panel, 0.94)
            border.width: 1
            border.color: Signal.light ? Signal.palette.ruleStrong : Signal.palette.rule

            Column {
                id: emptyStageCol

                anchors.centerIn: parent
                width: parent.width - Appearance.padding.large * 2
                spacing: Appearance.spacing.small

                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: gallery.sourceTab === "discover" ? (discoverService.loading ? "refresh" : "world") : (gallery.sourceTab === "favorites" ? "heart" : "photo")
                    color: discoverService.error ? Signal.palette.alert : Signal.palette.signal
                    font.pointSize: Appearance.font.size.extraLarge
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    color: Signal.palette.ink
                    font.pointSize: Appearance.font.size.normal
                    font.weight: Appearance.font.weight.medium
                    text: {
                        if (gallery.sourceTab === "discover") {
                            if (discoverService.loading)
                                return qsTr("Searching remote wallpapers…");
                            if (discoverService.error)
                                return qsTr("Discovery unavailable");
                            return qsTr("Search Wikimedia or Wallhaven above");
                        }
                        if (gallery.sourceTab === "favorites")
                            return qsTr("No favorite wallpapers yet");
                        return qsTr("No wallpapers match your filters");
                    }
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                    text: {
                        if (gallery.sourceTab === "discover") {
                            if (discoverService.error)
                                return discoverService.error;
                            return qsTr("Pick a suggestion chip below or enter a query and press Enter. Local & Favorites never touch the network.");
                        }
                        if (gallery.sourceTab === "favorites")
                            return qsTr("Press F or click the heart icon on any wallpaper to bookmark it.");
                        return qsTr("Clear search, color, or resolution filters to see your full wallpaper collection.");
                    }
                }
            }
        }
    }

    // Bottom Dynamic Floating Contextual Toolbar.
    FloatingToolbar {
        id: floatingToolbar

        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: Appearance.padding.large

        maxToolbarWidth: gallery.width - Appearance.padding.large * 2
        gridMode: gallery.gridMode
        viewMode: gallery.viewMode
        sourceTab: gallery.sourceTab
        searchQuery: gallery.searchQuery
        resolutionFilter: gallery.resolutionFilter
        targetMonitor: gallery.targetMonitor
        hostScreenName: gallery.hostScreenName
        discoverSource: discoverService.activeSource
        discoverSourceLabel: discoverService.sourceLabel(discoverService.activeSource)
        discoverSourceLicense: discoverService.sourceLicense(discoverService.activeSource)
        discoverLoading: discoverService.loading
        downloadingUrl: discoverService.downloadingUrl
        discoverError: discoverService.error
        discoverHasResults: discoverService.results.length > 0

        onSearchQueryChanged: {
            if (gallery.searchQuery !== searchQuery)
                gallery.searchQuery = searchQuery;
        }
        onToggleViewModeRequested: gallery.cycleViewMode()
        onSourceTabSelected: tab => {
            gallery.sourceTab = tab;
            if (tab === "discover")
                floatingToolbar.focusSearchInput();
        }
        onSearchSubmitted: q => gallery.submitDiscover(q)
        onRandomRequested: gallery.applyRandom()
        onSlideshowToggled: Wallpapers.toggleSlideshow()
        onCycleMonitorRequested: gallery.cycleMonitor()
        onToggleThisMonitorOnlyRequested: gallery.toggleThisMonitorOnly()
        onClearMonitorOverrideRequested: gallery.clearCurrentMonitorOverride()
        onCycleResolutionRequested: gallery.cycleResolution()
        onCycleTransitionRequested: gallery.cycleTransition()
        onCycleDiscoverSourceRequested: gallery.cycleDiscoverSource()
        onRetryDiscoverRequested: gallery.submitDiscover(discoverService.lastQuery || gallery.searchQuery)
        onCancelDiscoverRequested: discoverService.cancelAll()
        onEscapeRequested: gallery.handleEscape()
    }
}
