pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import qs.utils
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Floating Cinematic Diagonal Wallpaper Gallery & Contextual Toolbar.
// Lives over the live desktop so GPU Circular/Multi-Mode wallpaper reveals
// stay visible right behind the gallery.
FocusScope {
    id: gallery

    property string hostScreenName: ""

    signal closeRequested()

    property bool gridMode: false
    property string sourceTab: "local" // "local" | "favorites" | "discover"
    property string searchQuery: ""
    property string resolutionFilter: "all" // "all" | "1080p" | "4k"
    property string targetMonitor: "" // "" = all monitors
    property int selectedIndex: 0

    // Discover remote state (100% offline-safe unless user submits query).
    property string discoverSource: "wikimedia"
    property var discoverResults: []
    property bool discoverLoading: false
    property string discoverError: ""
    property string lastDiscoverQuery: ""
    property int _discoverSeq: 0

    // Pending download state for remote entries.
    property string downloadingUrl: ""
    property real pendingOriginX: 0.5
    property real pendingOriginY: 0.5
    property int _downloadSeq: 0

    readonly property var transitionModes: ["circular", "diagonal", "aperture", "crossfade", "scanline"]
    readonly property var resolutionModes: ["all", "1080p", "4k"]

    readonly property string activeAppliedPath: Wallpapers.wallpaperFor(targetMonitor || hostScreenName)

    readonly property var localItems: {
        const raw = Wallpapers.list || [];
        const _favs = Wallpapers.favorites;
        const _resMap = Wallpapers.resolutionMap;
        const filterColor = (Wallpapers.colorFilter || "").toLowerCase();
        const q = (searchQuery || "").trim().toLowerCase();
        const resMode = resolutionFilter;
        const out = [];

        for (let i = 0; i < raw.length; i++) {
            const entry = raw[i];
            if (!entry || entry.isDir || !entry.path)
                continue;
            const path = String(entry.path);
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
        const raw = discoverResults || [];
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

    readonly property real cardWidth: Math.round(Math.max(280, Math.min(420, gallery.width * 0.26)))
    readonly property real cardHeight: Math.round(cardWidth * 9 / 16)

    focus: true

    onDisplayModelChanged: {
        if (displayModel.length === 0) {
            selectedIndex = 0;
        } else if (selectedIndex >= displayModel.length) {
            selectedIndex = displayModel.length - 1;
        }
    }

    onSourceTabChanged: {
        selectedIndex = 0;
        if (sourceTab !== "discover") {
            discoverLoading = false;
            discoverProc.running = false;
        }
    }

    Component.onCompleted: {
        gallery.forceActiveFocus();
        Wallpapers.probeResolutions();
        const curIdx = displayModel.findIndex(e => e.path === activeAppliedPath);
        if (curIdx >= 0)
            selectedIndex = curIdx;
    }

    Component.onDestruction: {
        _discoverSeq++;
        _downloadSeq++;
        discoverProc.running = false;
        downloadProc.running = false;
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
        if (gallery.targetMonitor)
            Wallpapers.setWallpaperForScreen(path, gallery.targetMonitor);
        else
            Wallpapers.setWallpaper(path);
    }

    function activateEntry(entry: var, screenX: real, screenY: real): void {
        if (!entry)
            return;
        const pt = normalizedOrigin(screenX, screenY);
        if (entry.isRemote) {
            startRemoteDownload(entry, pt.x, pt.y);
            return;
        }
        applyPathWithOrigin(entry.path, pt.x, pt.y);
    }

    function moveSelection(delta: int): void {
        const len = displayModel.length;
        if (len === 0)
            return;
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
        discoverSource = discoverSource === "wikimedia" ? "wallhaven" : "wikimedia";
    }

    function submitDiscover(query: string): void {
        const trimmed = (query || "").trim();
        if (!trimmed) {
            discoverError = qsTr("Enter a search query first.");
            return;
        }
        lastDiscoverQuery = trimmed;
        discoverError = "";
        discoverLoading = true;
        _discoverSeq++;
        discoverProc.activeSeq = _discoverSeq;
        discoverProc.running = false;
        discoverProc.queryText = trimmed;
        discoverProc.sourceProvider = discoverSource;
        discoverProc.running = true;
    }

    function startRemoteDownload(entry: var, nx: real, ny: real): void {
        const url = entry?.url || entry?.thumbUrl || "";
        if (!url)
            return;
        _downloadSeq++;
        downloadProc.activeSeq = _downloadSeq;
        downloadingUrl = url;
        pendingOriginX = nx;
        pendingOriginY = ny;
        downloadProc.running = false;
        downloadProc.targetUrl = url;
        downloadProc.running = true;
    }

    function handleEscape(): void {
        if (toolbar.searchExpanded && toolbar.searchQuery !== "") {
            toolbar.collapseSearch();
            gallery.forceActiveFocus();
            return;
        }
        if (toolbar.searchExpanded) {
            toolbar.searchExpanded = false;
            gallery.forceActiveFocus();
            return;
        }
        if (toolbar.colorExpanded) {
            toolbar.colorExpanded = false;
            gallery.forceActiveFocus();
            return;
        }
        gallery.closeRequested();
    }

    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;

        if (event.key === Qt.Key_Escape) {
            handleEscape();
            event.accepted = true;
        } else if (event.key === Qt.Key_Left) {
            moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up && gridMode) {
            const cols = Math.max(1, Math.floor((gallery.width - Appearance.padding.large * 4) / (gallery.cardWidth + Appearance.spacing.normal)));
            moveSelection(-cols);
            event.accepted = true;
        } else if (event.key === Qt.Key_Down && gridMode) {
            const cols = Math.max(1, Math.floor((gallery.width - Appearance.padding.large * 4) / (gallery.cardWidth + Appearance.spacing.normal)));
            moveSelection(cols);
            event.accepted = true;
        } else if (event.key === Qt.Key_Home) {
            if (displayModel.length > 0)
                selectedIndex = 0;
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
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
            gridMode = !gridMode;
            event.accepted = true;
        } else if ((ctrl && event.key === Qt.Key_F) || (!ctrl && !alt && event.key === Qt.Key_Slash)) {
            toolbar.focusSearchInput();
            event.accepted = true;
        }
    }

    Process {
        id: discoverProc

        property int activeSeq: 0
        property string queryText: ""
        property string sourceProvider: "wikimedia"

        command: ["horneroctl", "--json", "wallpaper", "discover", discoverProc.queryText, "--source", discoverProc.sourceProvider, "--limit", "16"]
        running: false
        stdout: StdioCollector { id: discoverStdout }
        stderr: StdioCollector { id: discoverStderr }
        onExited: (exitCode, exitStatus) => {
            if (discoverProc.activeSeq !== gallery._discoverSeq)
                return;
            gallery.discoverLoading = false;
            if (exitCode !== 0) {
                const errMsg = (discoverStderr.text || discoverStdout.text || "").trim();
                gallery.discoverError = errMsg || qsTr("Remote discovery failed (exit %1)").arg(exitCode);
                return;
            }
            try {
                const parsed = JSON.parse(discoverStdout.text || "[]");
                const items = Array.isArray(parsed)
                    ? parsed
                    : (parsed.results ?? parsed.items ?? parsed.wallpapers ?? []);
                gallery.discoverResults = items.map((item, idx) => ({
                    "id": item.id ?? item.url ?? String(idx),
                    "path": item.path ?? "",
                    "name": item.title ?? item.name ?? item.id ?? qsTr("Discovered wallpaper"),
                    "url": item.url ?? item.downloadUrl ?? item.imageUrl ?? "",
                    "thumbUrl": item.thumbUrl ?? item.thumbnailUrl ?? item.previewUrl ?? item.thumb ?? item.url ?? "",
                    "author": item.author ?? item.creator ?? item.artist ?? "",
                    "license": item.license ?? item.licenseShort ?? "",
                    "width": Number(item.width ?? 0),
                    "height": Number(item.height ?? 0),
                    "tags": item.tags ?? "",
                    "color": item.color ?? "",
                    "isRemote": true
                }));
                gallery.selectedIndex = 0;
            } catch (e) {
                gallery.discoverError = qsTr("Could not parse discovery results.");
            }
        }
    }

    Process {
        id: downloadProc

        property int activeSeq: 0
        property string targetUrl: ""

        command: ["horneroctl", "--json", "wallpaper", "download", downloadProc.targetUrl]
        running: false
        stdout: StdioCollector { id: downloadStdout }
        stderr: StdioCollector { id: downloadStderr }
        onExited: (exitCode, exitStatus) => {
            if (downloadProc.activeSeq !== gallery._downloadSeq)
                return;
            gallery.downloadingUrl = "";
            if (exitCode !== 0) {
                const errMsg = (downloadStderr.text || downloadStdout.text || "").trim();
                gallery.discoverError = errMsg || qsTr("Wallpaper download failed (exit %1)").arg(exitCode);
                return;
            }
            let downloadedPath = "";
            const raw = (downloadStdout.text || "").trim();
            try {
                const parsed = JSON.parse(raw);
                downloadedPath = parsed.path || parsed.file || parsed.wallpaper || "";
            } catch (e) {
                downloadedPath = raw.split("\n")[0] || "";
            }
            if (downloadedPath)
                gallery.applyPathWithOrigin(downloadedPath, gallery.pendingOriginX, gallery.pendingOriginY);
            else
                gallery.discoverError = qsTr("Download completed without a local wallpaper path.");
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
        color: Qt.alpha(Signal.palette.panel, 0.90)
        border.width: 1
        border.color: Signal.palette.rule

        RowLayout {
            id: headerRow

            anchors.centerIn: parent
            spacing: Appearance.spacing.normal

            Glyph {
                name: "wallpaper"
                color: Signal.palette.signal
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                text: qsTr("Wallpaper Gallery")
                color: Signal.palette.ink
                font.pointSize: Appearance.font.size.normal
                font.weight: Appearance.font.weight.medium
            }

            StyledText {
                text: qsTr("%1 items").arg(gallery.displayModel.length)
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                visible: gallery.width >= 900
                text: qsTr("←/→ Browse · Enter Apply · F Favorite · R Random · G Grid · / Search · Esc Close")
                color: Signal.palette.inkFaint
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

    // Center gallery stage (Diagonal Carousel OR Responsive Grid).
    Item {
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
            active: !gallery.gridMode && gallery.displayModel.length > 0

            sourceComponent: Item {
                anchors.fill: parent

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                        if (delta < 0)
                            gallery.moveSelection(1);
                        else if (delta > 0)
                            gallery.moveSelection(-1);
                    }
                }

                ListView {
                    id: ribbon

                    anchors.fill: parent
                    orientation: ListView.Horizontal
                    spacing: Math.round(gallery.cardWidth * 0.08)
                    model: gallery.displayModel
                    currentIndex: gallery.selectedIndex
                    clip: false

                    preferredHighlightBegin: (width - gallery.cardWidth) / 2
                    preferredHighlightEnd: (width + gallery.cardWidth) / 2
                    highlightRangeMode: ListView.StrictlyEnforceRange
                    highlightMoveDuration: Choreography.reducedMotion ? 0 : Choreography.medium
                    highlightMoveVelocity: -1
                    snapMode: ListView.SnapToItem
                    cacheBuffer: gallery.cardWidth * 3

                    onCurrentIndexChanged: {
                        if (gallery.selectedIndex !== currentIndex && currentIndex >= 0)
                            gallery.selectedIndex = currentIndex;
                    }

                    Connections {
                        target: gallery
                        function onSelectedIndexChanged(): void {
                            if (ribbon.currentIndex !== gallery.selectedIndex)
                                ribbon.currentIndex = gallery.selectedIndex;
                        }
                    }

                    delegate: Item {
                        id: ribbonSlot

                        required property var modelData
                        required property int index

                        width: gallery.cardWidth
                        height: ribbon.height

                        CarouselCard {
                            anchors.centerIn: parent
                            modelData: ribbonSlot.modelData
                            index: ribbonSlot.index
                            isSelected: ribbonSlot.index === gallery.selectedIndex
                            isCurrent: !ribbonSlot.modelData.isRemote && ribbonSlot.modelData.path === gallery.activeAppliedPath
                            isFavorite: !ribbonSlot.modelData.isRemote && Wallpapers.isFavorite(ribbonSlot.modelData.path)
                            isDownloading: ribbonSlot.modelData.isRemote && gallery.downloadingUrl === (ribbonSlot.modelData.url || ribbonSlot.modelData.thumbUrl)
                            carouselMode: true
                            cardWidth: gallery.cardWidth
                            cardHeight: gallery.cardHeight
                            distanceFromFocus: ribbonSlot.index - gallery.selectedIndex

                            onActivated: (originX, originY) => {
                                gallery.selectedIndex = ribbonSlot.index;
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
            anchors.leftMargin: Appearance.padding.large * 2
            anchors.rightMargin: Appearance.padding.large * 2
            active: gallery.gridMode && gallery.displayModel.length > 0

            sourceComponent: GridView {
                id: gridView

                readonly property int columnsCount: Math.max(1, Math.floor(width / (gallery.cardWidth + Appearance.spacing.normal)))

                anchors.fill: parent
                cellWidth: width / columnsCount
                cellHeight: gallery.cardHeight + Appearance.spacing.large
                model: gallery.displayModel
                currentIndex: gallery.selectedIndex
                clip: true

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: gridView
                }

                onCurrentIndexChanged: {
                    if (gallery.selectedIndex !== currentIndex && currentIndex >= 0)
                        gallery.selectedIndex = currentIndex;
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

                delegate: Item {
                    id: gridSlot

                    required property var modelData
                    required property int index

                    width: gridView.cellWidth
                    height: gridView.cellHeight

                    CarouselCard {
                        anchors.centerIn: parent
                        modelData: gridSlot.modelData
                        index: gridSlot.index
                        isSelected: gridSlot.index === gallery.selectedIndex
                        isCurrent: !gridSlot.modelData.isRemote && gridSlot.modelData.path === gallery.activeAppliedPath
                        isFavorite: !gridSlot.modelData.isRemote && Wallpapers.isFavorite(gridSlot.modelData.path)
                        isDownloading: gridSlot.modelData.isRemote && gallery.downloadingUrl === (gridSlot.modelData.url || gridSlot.modelData.thumbUrl)
                        carouselMode: false
                        cardWidth: Math.min(gallery.cardWidth, gridView.cellWidth - Appearance.spacing.normal)
                        cardHeight: Math.round(cardWidth * 9 / 16)

                        onActivated: (originX, originY) => {
                            gallery.selectedIndex = gridSlot.index;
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

        // Empty / Discover prompt card when current view has zero items.
        StyledRect {
            anchors.centerIn: parent
            visible: gallery.displayModel.length === 0
            implicitWidth: Math.min(460, stage.width - Appearance.padding.large * 2)
            implicitHeight: emptyStageCol.implicitHeight + Appearance.padding.large * 2
            radius: Appearance.rounding.normal
            color: Qt.alpha(Signal.palette.panel, 0.94)
            border.width: 1
            border.color: Signal.palette.rule

            Column {
                id: emptyStageCol

                anchors.centerIn: parent
                width: parent.width - Appearance.padding.large * 2
                spacing: Appearance.spacing.small

                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: gallery.sourceTab === "discover" ? (gallery.discoverLoading ? "refresh" : "world") : (gallery.sourceTab === "favorites" ? "heart" : "photo")
                    color: gallery.discoverError ? Signal.palette.alert : Signal.palette.signal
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
                            if (gallery.discoverLoading)
                                return qsTr("Searching remote wallpapers…");
                            if (gallery.discoverError)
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
                            if (gallery.discoverError)
                                return gallery.discoverError;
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
        sourceTab: gallery.sourceTab
        searchQuery: gallery.searchQuery
        resolutionFilter: gallery.resolutionFilter
        targetMonitor: gallery.targetMonitor
        discoverSource: gallery.discoverSource
        discoverLoading: gallery.discoverLoading
        discoverError: gallery.discoverError
        discoverHasResults: gallery.discoverResults.length > 0

        onSearchQueryChanged: {
            if (gallery.searchQuery !== searchQuery)
                gallery.searchQuery = searchQuery;
        }
        onToggleViewModeRequested: gallery.gridMode = !gallery.gridMode
        onSourceTabSelected: tab => {
            gallery.sourceTab = tab;
            if (tab === "discover")
                floatingToolbar.focusSearchInput();
        }
        onSearchSubmitted: q => gallery.submitDiscover(q)
        onRandomRequested: gallery.applyRandom()
        onSlideshowToggled: Wallpapers.toggleSlideshow()
        onCycleMonitorRequested: gallery.cycleMonitor()
        onCycleResolutionRequested: gallery.cycleResolution()
        onCycleTransitionRequested: gallery.cycleTransition()
        onCycleDiscoverSourceRequested: gallery.cycleDiscoverSource()
        onRetryDiscoverRequested: gallery.submitDiscover(gallery.lastDiscoverQuery || gallery.searchQuery)
    }
}
