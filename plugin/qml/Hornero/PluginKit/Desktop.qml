pragma Singleton

import qs.config
import qs.services
import QtQuick

// Desktop widget facade (PluginKit 3, RFC 0001 §5b). Desktop widgets are
// hosted by the shell on the desktop layer of each screen: the host owns
// the module frame, position, size, persistence and edit mode; the
// extension owns only its content. See docs/PLUGINS.md "Desktop widgets".
QtObject {
    // True while the person is moving/resizing desktop widgets. Widgets
    // may hide interactive controls while editing (the frame takes the
    // pointer).
    readonly property bool editing: Plugins.desktopEditing
    // Global desktop widget appearance preferences (PluginKit 8).
    readonly property string surfaceStyle: Config.plugins.desktopSurfaceStyle
    readonly property bool snapGrid: Config.plugins.desktopSnapGrid

    // The anchor a widget starts from on a screen (one of nine names,
    // e.g. "top-right"), before the person moves it.
    // `pluginId` may be a widget/instance key (`<id>`, `<id>#<instanceId>`,
    // `<id>:<widgetId>`, or `<id>:<widgetId>#<instanceId>`).
    function anchor(pluginId: string, screenName: string): string {
        const base = String(pluginId).split("#")[0].split(":")[0];
        if (!Plugins.hasPlacement(base, "desktop") && !Plugins.hasSurface(base, "desktop") && Plugins.desktopWidgetsForPlugin(base).length === 0)
            return "bottom-right";
        return Config.plugins.desktopWidgetSlot(pluginId, screenName);
    }

    // Saved geometry {fx, fy, width, height} or null when the widget is
    // at its anchor with its default size.
    function geometry(pluginId: string, screenName: string): var {
        return Config.plugins.desktopWidgetGeometry(pluginId, screenName);
    }
}
