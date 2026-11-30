pragma Singleton

import qs.services as Services
import QtQuick

// Read-only calendar events facade for PluginKit extensions.
// Backed by Services.CalendarEvents (local-first .ics / vdirsyncer /
// opt-in cached feeds). Never fabricates events and never exposes
// write/mutation paths to plugins.
QtObject {
    readonly property var calendars: Services.CalendarEvents.calendars ? Services.CalendarEvents.calendars.map(c => Object.assign({}, c)) : []
    readonly property string syncStatus: Services.CalendarEvents.syncStatus
    readonly property bool hasEvents: Services.CalendarEvents.hasEvents
    readonly property string lastError: Services.CalendarEvents.lastError

    function eventsForDate(date: var): var {
        const list = Services.CalendarEvents.eventsForDate(date) ?? [];
        return list.map(ev => Object.assign({}, ev));
    }

    function upcomingEvents(limit: var): var {
        const list = Services.CalendarEvents.upcomingEvents(limit) ?? [];
        return list.map(ev => Object.assign({}, ev));
    }

    function redactedTitle(event: var, locked: bool): string {
        return Services.CalendarEvents.redactedTitle(event, locked);
    }
}
