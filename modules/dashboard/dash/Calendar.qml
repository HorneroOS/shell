pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Month sheet: rectangular day cells on a fixed grid. Today is a filled
// `signal` cell (plus its numeral turns `onSignal`), weekends use `cue`,
// days from neighbouring months are dimmed. Wheel pages months, a middle
// click returns to today, and month changes animate directionally.
CustomMouseArea {
    id: root

    required property var state

    readonly property int currMonth: state.currentDate.getMonth()
    readonly property int currYear: state.currentDate.getFullYear()
    readonly property alias title: grid.title
    readonly property bool isCurrentMonth: {
        const now = new Date();
        return root.currMonth === now.getMonth() && root.currYear === now.getFullYear();
    }

    property date selectedDate: root.state && root.state.currentDate ? root.state.currentDate : new Date()
    property bool showAgenda: false
    property bool quickAddOpen: false
    property string editingUid: ""
    property date editingDate: root.selectedDate
    property string confirmDeleteUid: ""
    property string quickAddError: ""
    property bool quickAddAllDay: false
    property int _navDir: 1
    property int _lastKey: currYear * 12 + currMonth
    readonly property var selectedDayEvents: root.showAgenda ? CalendarEvents.eventsForDate(root.selectedDate) : []

    onSelectedDateChanged: root.confirmDeleteUid = ""

    function goToMonth(year: int, month: int): void {
        const nextKey = year * 12 + month;
        root._navDir = nextKey >= root._lastKey ? 1 : -1;
        root._lastKey = nextKey;
        root.state.currentDate = new Date(year, month, 1);
    }

    function goToToday(): void {
        const now = new Date();
        const nextKey = now.getFullYear() * 12 + now.getMonth();
        root._navDir = nextKey >= root._lastKey ? 1 : -1;
        root._lastKey = nextKey;
        root.selectedDate = now;
        root.state.currentDate = now;
    }

    function sameDay(a: date, b: date): bool {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }

    function moveSelectedDay(deltaDays: int): void {
        const next = new Date(root.selectedDate.getFullYear(), root.selectedDate.getMonth(), root.selectedDate.getDate() + deltaDays);
        root.selectedDate = next;
        if (next.getMonth() !== root.currMonth || next.getFullYear() !== root.currYear)
            root.goToMonth(next.getFullYear(), next.getMonth());
        Qt.callLater(() => root.focusDay(next));
    }

    function focusDay(targetDate: date): void {
        const container = grid.contentItem ?? grid;
        if (!container || !container.children)
            return;
        for (let i = 0; i < container.children.length; i++) {
            const child = container.children[i];
            if (child && child.model && child.focusTarget && root.sameDay(child.model.date, targetDate)) {
                child.focusTarget.forceActiveFocus(Qt.TabFocusReason);
                return;
            }
        }
    }

    function formatTimeLabel(ms: double): string {
        return Qt.formatDateTime(new Date(ms), Config.services.useTwelveHourClock ? "h:mm A" : "HH:mm");
    }

    function formatEventTimeRange(ev: var): string {
        if (!ev)
            return "";
        if (ev.allDay)
            return qsTr("All day");
        return `${root.formatTimeLabel(ev.startMs)}–${root.formatTimeLabel(ev.endMs)}`;
    }

    function parseClockTime(raw: string): var {
        const m = String(raw || "").trim().match(/^(\d{1,2}):(\d{2})$/);
        if (!m)
            return null;
        const h = parseInt(m[1], 10);
        const min = parseInt(m[2], 10);
        if (isNaN(h) || isNaN(min) || h < 0 || h > 23 || min < 0 || min > 59)
            return null;
        return { hours: h, minutes: min };
    }

    function toggleQuickAdd(): void {
        root.quickAddError = "";
        root.confirmDeleteUid = "";
        if (!root.quickAddOpen || root.editingUid !== "") {
            root.editingUid = "";
            root.editingDate = root.selectedDate;
            const now = new Date();
            const startHour = (now.getHours() + 1) % 24;
            const endHour = (startHour + 1) % 24;
            quickTitleField.text = "";
            quickLocationField.text = "";
            quickStartField.text = `${String(startHour).padStart(2, "0")}:00`;
            quickEndField.text = `${String(endHour).padStart(2, "0")}:00`;
            root.quickAddAllDay = false;
            root.quickAddOpen = true;
            Qt.callLater(() => quickTitleField.forceActiveFocus(Qt.TabFocusReason));
        } else {
            root.editingUid = "";
            root.quickAddOpen = false;
        }
    }

    function startEditEvent(ev: var): void {
        if (!CalendarEvents.isLocalEvent(ev))
            return;
        root.confirmDeleteUid = "";
        root.quickAddError = "";
        root.editingUid = String(ev.uid);
        root.editingDate = ev.allDay ? root.selectedDate : new Date(ev.startMs);
        root.quickAddAllDay = !!ev.allDay;
        quickTitleField.text = String(ev.title || "");
        quickLocationField.text = String(ev.location || "");
        if (ev.allDay) {
            quickStartField.text = "09:00";
            quickEndField.text = "10:00";
        } else {
            quickStartField.text = Qt.formatDateTime(new Date(ev.startMs), "HH:mm");
            quickEndField.text = Qt.formatDateTime(new Date(ev.endMs), "HH:mm");
        }
        root.quickAddOpen = true;
        Qt.callLater(() => quickTitleField.forceActiveFocus(Qt.TabFocusReason));
    }

    function requestDeleteEvent(ev: var): void {
        if (!CalendarEvents.isLocalEvent(ev))
            return;
        root.confirmDeleteUid = String(ev.uid);
    }

    function cancelDeleteEvent(): void {
        root.confirmDeleteUid = "";
    }

    function confirmDeleteEvent(uid: string): void {
        const targetUid = String(uid || "").trim();
        if (!targetUid)
            return;
        if (CalendarEvents.deleteLocalEvent(targetUid)) {
            root.confirmDeleteUid = "";
            if (root.editingUid === targetUid) {
                root.editingUid = "";
                root.quickAddError = "";
                root.quickAddOpen = false;
            }
        }
    }

    function submitQuickAdd(): void {
        const title = quickTitleField.text.trim();
        if (!title) {
            root.quickAddError = qsTr("Enter an event title");
            return;
        }
        const baseDate = root.editingUid !== "" ? root.editingDate : root.selectedDate;
        const y = baseDate.getFullYear();
        const m = baseDate.getMonth();
        const d = baseDate.getDate();
        let startMs = 0;
        let endMs = 0;
        if (root.quickAddAllDay) {
            startMs = new Date(y, m, d, 0, 0, 0, 0).getTime();
            endMs = startMs + 86400000;
        } else {
            const st = root.parseClockTime(quickStartField.text);
            const en = root.parseClockTime(quickEndField.text);
            if (!st || !en) {
                root.quickAddError = qsTr("Use HH:MM time format (00:00–23:59)");
                return;
            }
            startMs = new Date(y, m, d, st.hours, st.minutes, 0, 0).getTime();
            endMs = new Date(y, m, d, en.hours, en.minutes, 0, 0).getTime();
            if (endMs <= startMs)
                endMs = startMs + 3600000;
        }
        const spec = {
            title: title,
            startMs: startMs,
            endMs: endMs,
            allDay: root.quickAddAllDay,
            location: quickLocationField.text.trim(),
            reminderMinutes: 15
        };
        const ok = root.editingUid !== ""
            ? CalendarEvents.updateLocalEvent(root.editingUid, spec)
            : CalendarEvents.addLocalEvent(spec);
        if (!ok) {
            root.quickAddError = qsTr("Could not save event");
            return;
        }
        root.editingUid = "";
        root.quickAddError = "";
        root.quickAddOpen = false;
    }

    function playMonthTransition(): void {
        if (!Choreography.animated || Choreography.reducedMotion)
            return;
        monthAnim.stop();
        const offset = Choreography.effectiveTravel(14, false) * root._navDir;
        gridSlide.x = offset;
        grid.opacity = 0;
        monthAnim.start();
    }

    onCurrMonthChanged: playMonthTransition()
    onCurrYearChanged: playMonthTransition()

    implicitHeight: inner.implicitHeight

    acceptedButtons: Qt.MiddleButton
    onClicked: root.goToToday()

    function onWheel(event: WheelEvent): void {
        if (event.angleDelta.y > 0)
            root.goToMonth(root.currYear, root.currMonth - 1);
        else if (event.angleDelta.y < 0)
            root.goToMonth(root.currYear, root.currMonth + 1);
    }

    ParallelAnimation {
        id: monthAnim

        NumberAnimation {
            target: grid
            property: "opacity"
            to: 1
            duration: Choreography.fadeIn
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Choreography.curves.enter
        }

        NumberAnimation {
            target: gridSlide
            property: "x"
            to: 0
            duration: Choreography.brief
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Choreography.curves.enter
        }
    }

    ColumnLayout {
        id: inner

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: 0

            NavCell {
                glyph: "chevron-left"
                name: qsTr("Previous month")
                onClicked: root.goToMonth(root.currYear, root.currMonth - 1)
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: 28

                StyledRect {
                    anchors.centerIn: parent
                    width: monthYearDisplay.implicitWidth + 24
                    height: parent.height
                    radius: Appearance.rounding.small
                    color: "transparent"

                    Interactive {
                        radius: Appearance.rounding.small
                        disabled: root.isCurrentMonth

                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Go to current month")

                        function onClicked(): void {
                            root.goToToday();
                        }
                    }

                    StyledText {
                        id: monthYearDisplay

                        anchors.centerIn: parent
                        mono: true
                        text: grid.title
                        color: Signal.palette.ink
                        font.pointSize: Appearance.font.size.small
                        font.weight: Font.Medium
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: Appearance.font.size.small * 0.08
                    }
                }
            }

            TextButton {
                visible: !root.isCurrentMonth
                type: TextButton.Text
                text: qsTr("Today")
                horizontalPadding: Appearance.padding.small
                verticalPadding: 2
                Accessible.name: qsTr("Jump to today")
                onClicked: root.goToToday()
            }

            NavCell {
                glyph: "chevron-right"
                name: qsTr("Next month")
                onClicked: root.goToMonth(root.currYear, root.currMonth + 1)
            }
        }

        DayOfWeekRow {
            Layout.fillWidth: true
            locale: grid.locale
            spacing: 2

            delegate: StyledText {
                required property var model

                horizontalAlignment: Text.AlignHCenter
                mono: true
                text: model.shortName.slice(0, 2)
                font.pointSize: Appearance.font.size.small
                color: (model.day === 0 || model.day === 6) ? Signal.palette.cue : Signal.palette.inkMuted
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Signal.palette.rule
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: grid.implicitHeight
            clip: true

            MonthGrid {
                id: grid

                anchors.left: parent.left
                anchors.right: parent.right
                month: root.currMonth
                year: root.currYear
                spacing: 2
                locale: Time.locale

                transform: Translate {
                    id: gridSlide
                }

                delegate: StyledRect {
                    id: day

                    required property var model
                    readonly property bool inMonth: model.month === grid.month
                    readonly property bool weekend: model.date.getDay() === 0 || model.date.getDay() === 6
                    readonly property bool isSelected: root.sameDay(model.date, root.selectedDate)
                    readonly property var dayEvents: CalendarEvents.hasEvents ? CalendarEvents.eventsForDate(model.date) : []
                    property alias focusTarget: dayInteractive

                    implicitWidth: 32
                    implicitHeight: 30
                    radius: Appearance.rounding.small
                    color: day.model.today ? Signal.palette.signal : day.isSelected ? Signal.palette.signalWell : (dayInteractive.containsMouse ? Signal.palette.raised : "transparent")
                    border.width: day.isSelected && !day.model.today ? 1 : 0
                    border.color: Signal.palette.signal

                    Behavior on color {
                        CAnim {}
                    }

                    Interactive {
                        id: dayInteractive

                        radius: Appearance.rounding.small
                        color: day.model.today ? Signal.palette.onSignal : day.isSelected ? Signal.palette.onSignalWell : Signal.palette.ink

                        Accessible.role: Accessible.Button
                        Accessible.name: {
                            let label = Time.formatDate(day.model.date, "dddd d MMMM");
                            if (day.model.today)
                                label += ", " + qsTr("today");
                            if (day.dayEvents.length === 1)
                                label += ", " + qsTr("1 event");
                            else if (day.dayEvents.length > 1)
                                label += ", " + qsTr("%1 events").arg(day.dayEvents.length);
                            return label;
                        }
                        Accessible.checkable: true
                        Accessible.checked: day.isSelected

                        function onClicked(): void {
                            root.selectedDate = day.model.date;
                            if (!day.inMonth)
                                root.goToMonth(day.model.year, day.model.month);
                        }

                        Keys.onLeftPressed: event => {
                            root.moveSelectedDay(-1);
                            event.accepted = true;
                        }
                        Keys.onRightPressed: event => {
                            root.moveSelectedDay(1);
                            event.accepted = true;
                        }
                        Keys.onUpPressed: event => {
                            root.moveSelectedDay(-7);
                            event.accepted = true;
                        }
                        Keys.onDownPressed: event => {
                            root.moveSelectedDay(7);
                            event.accepted = true;
                        }
                    }

                    StyledText {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: day.dayEvents.length > 0 ? -4 : 0

                        mono: true
                        text: grid.locale.toString(day.model.day)
                        color: day.model.today ? Signal.palette.onSignal : day.isSelected ? Signal.palette.onSignalWell : !day.inMonth ? Qt.alpha(Signal.palette.inkMuted, 0.55) : day.weekend ? Signal.palette.cue : Signal.palette.ink
                        font.pointSize: Appearance.font.size.small
                        font.weight: day.model.today || day.isSelected ? Font.DemiBold : Font.Normal
                        Accessible.ignored: true
                    }

                    Row {
                        visible: day.dayEvents.length > 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        spacing: 2

                        Repeater {
                            model: day.dayEvents.slice(0, 3)

                            Rectangle {
                                required property var modelData

                                width: 4
                                height: 4
                                radius: width / 2
                                color: day.model.today ? Signal.palette.onSignal : (modelData.calendarColor || Signal.palette.signal)
                            }
                        }
                    }
                }
            }
        }

        // ── Selected-day .ics Agenda & Quick-Add (when root.showAgenda) ────
        ColumnLayout {
            visible: root.showAgenda
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Signal.palette.rule
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    mono: true
                    text: Time.formatDate(root.selectedDate, "ddd d MMM").toUpperCase()
                    font.pointSize: Appearance.font.size.smaller
                    font.weight: Appearance.font.weight.medium
                    color: Signal.palette.inkMuted
                    elide: Text.ElideRight
                }

                StyledRect {
                    id: syncChip

                    readonly property string st: CalendarEvents.syncStatus
                    readonly property bool isAlert: st === "offline" || st === "error"
                    readonly property bool isSyncing: st === "syncing"

                    implicitWidth: syncLabel.implicitWidth + Appearance.padding.small * 2
                    implicitHeight: Math.max(20, syncLabel.implicitHeight + 4)
                    radius: Appearance.rounding.small
                    color: isAlert ? Signal.palette.alertWell : isSyncing ? Signal.palette.cueWell : Signal.palette.sunken
                    border.width: 1
                    border.color: isAlert ? Signal.palette.alert : isSyncing ? Signal.palette.cue : Signal.palette.rule

                    Accessible.role: Accessible.StaticText
                    Accessible.name: qsTr("Calendar status: %1").arg(syncLabel.text)

                    StyledText {
                        id: syncLabel

                        anchors.centerIn: parent
                        mono: true
                        text: syncChip.st === "syncing" ? qsTr("Syncing") : syncChip.st === "offline" ? qsTr("Offline") : syncChip.st === "error" ? qsTr("Sync error") : qsTr("Synced")
                        font.pointSize: Math.max(8, Appearance.font.size.smaller - 1)
                        color: syncChip.isAlert ? Signal.palette.onAlertWell : syncChip.isSyncing ? Signal.palette.onCueWell : Signal.palette.inkMuted
                    }
                }

                IconButton {
                    icon: "refresh"
                    type: IconButton.Text
                    implicitWidth: Math.max(24, implicitHeight)
                    implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                    disabled: CalendarEvents.syncStatus === "syncing"
                    accessibleName: qsTr("Refresh calendar events")
                    onClicked: CalendarEvents.refresh()
                }

                IconButton {
                    icon: root.quickAddOpen ? "x" : "plus"
                    type: root.quickAddOpen ? IconButton.Filled : IconButton.Tonal
                    implicitWidth: Math.max(24, implicitHeight)
                    implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                    accessibleName: root.quickAddOpen ? qsTr("Close quick-add event form") : qsTr("Add local calendar event")
                    onClicked: root.toggleQuickAdd()
                }
            }

            StyledRect {
                visible: root.quickAddOpen
                Layout.fillWidth: true
                implicitHeight: quickAddCol.implicitHeight + Appearance.padding.small * 2
                radius: Appearance.rounding.small
                color: Signal.palette.sunken
                border.width: 1
                border.color: Signal.palette.rule

                ColumnLayout {
                    id: quickAddCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Appearance.padding.small
                    spacing: Appearance.spacing.small

                    StyledText {
                        visible: root.editingUid !== ""
                        Layout.fillWidth: true
                        text: qsTr("Edit local event")
                        font.pointSize: Appearance.font.size.smaller
                        font.weight: Appearance.font.weight.medium
                        color: Signal.palette.signal
                    }

                    StyledRect {
                        Layout.fillWidth: true
                        implicitHeight: quickTitleField.implicitHeight + 8
                        radius: Appearance.rounding.small
                        color: Signal.palette.base
                        border.width: 1
                        border.color: quickTitleField.activeFocus ? Signal.palette.focus : Signal.palette.rule

                        StyledTextField {
                            id: quickTitleField

                            anchors.centerIn: parent
                            width: parent.width - Appearance.padding.normal
                            placeholderText: qsTr("Event title")
                            Accessible.name: qsTr("Event title")
                            onAccepted: root.submitQuickAdd()
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("All day")
                            font.pointSize: Appearance.font.size.smaller
                            color: Signal.palette.inkMuted
                        }

                        StyledSwitch {
                            id: quickAllDaySwitch

                            checked: root.quickAddAllDay
                            Accessible.role: Accessible.CheckBox
                            Accessible.name: qsTr("All day event")
                            Accessible.checked: quickAllDaySwitch.checked
                            onToggled: root.quickAddAllDay = quickAllDaySwitch.checked
                        }
                    }

                    RowLayout {
                        visible: !root.quickAddAllDay
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        StyledRect {
                            Layout.fillWidth: true
                            implicitHeight: quickStartField.implicitHeight + 8
                            radius: Appearance.rounding.small
                            color: Signal.palette.base
                            border.width: 1
                            border.color: quickStartField.activeFocus ? Signal.palette.focus : Signal.palette.rule

                            StyledTextField {
                                id: quickStartField

                                anchors.centerIn: parent
                                width: parent.width - Appearance.padding.normal
                                placeholderText: "09:00"
                                Accessible.name: qsTr("Start time (HH:MM)")
                            }
                        }

                        StyledText {
                            mono: true
                            text: "–"
                            color: Signal.palette.inkMuted
                        }

                        StyledRect {
                            Layout.fillWidth: true
                            implicitHeight: quickEndField.implicitHeight + 8
                            radius: Appearance.rounding.small
                            color: Signal.palette.base
                            border.width: 1
                            border.color: quickEndField.activeFocus ? Signal.palette.focus : Signal.palette.rule

                            StyledTextField {
                                id: quickEndField

                                anchors.centerIn: parent
                                width: parent.width - Appearance.padding.normal
                                placeholderText: "10:00"
                                Accessible.name: qsTr("End time (HH:MM)")
                            }
                        }
                    }

                    StyledRect {
                        Layout.fillWidth: true
                        implicitHeight: quickLocationField.implicitHeight + 8
                        radius: Appearance.rounding.small
                        color: Signal.palette.base
                        border.width: 1
                        border.color: quickLocationField.activeFocus ? Signal.palette.focus : Signal.palette.rule

                        StyledTextField {
                            id: quickLocationField

                            anchors.centerIn: parent
                            width: parent.width - Appearance.padding.normal
                            placeholderText: qsTr("Location (optional)")
                            Accessible.name: qsTr("Event location")
                            onAccepted: root.submitQuickAdd()
                        }
                    }

                    StyledText {
                        visible: root.quickAddError !== ""
                        Layout.fillWidth: true
                        text: root.quickAddError
                        font.pointSize: Appearance.font.size.smaller
                        color: Signal.palette.alert
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        Item {
                            Layout.fillWidth: true
                        }

                        TextButton {
                            type: TextButton.Text
                            text: qsTr("Cancel")
                            horizontalPadding: Appearance.padding.small
                            verticalPadding: 4
                            onClicked: {
                                root.editingUid = "";
                                root.quickAddError = "";
                                root.quickAddOpen = false;
                            }
                        }

                        TextButton {
                            type: TextButton.Filled
                            text: root.editingUid !== "" ? qsTr("Update") : qsTr("Save")
                            horizontalPadding: Appearance.padding.normal
                            verticalPadding: 4
                            onClicked: root.submitQuickAdd()
                        }
                    }
                }
            }

            StyledText {
                visible: root.selectedDayEvents.length === 0
                Layout.fillWidth: true
                text: qsTr("No events on this day")
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }

            Flickable {
                visible: root.selectedDayEvents.length > 0
                Layout.fillWidth: true
                implicitHeight: Math.min(agendaCol.implicitHeight, 148)
                contentWidth: width
                contentHeight: agendaCol.implicitHeight
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: agendaCol

                    width: parent.width
                    spacing: Appearance.spacing.smaller

                    Repeater {
                        model: root.selectedDayEvents

                        StyledRect {
                            id: evCard

                            required property var modelData

                            Layout.fillWidth: true
                            implicitHeight: evRow.implicitHeight + Appearance.padding.small * 2
                            radius: Appearance.rounding.small
                            color: Signal.palette.sunken
                            border.width: 1
                            border.color: Signal.palette.rule

                            Accessible.role: Accessible.StaticText
                            Accessible.name: {
                                const parts = [root.formatEventTimeRange(evCard.modelData), evCard.modelData.title, evCard.modelData.calendarName];
                                if (evCard.modelData.location)
                                    parts.push(evCard.modelData.location);
                                return parts.filter(Boolean).join(", ");
                            }

                            RowLayout {
                                id: evRow

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Appearance.padding.small
                                anchors.rightMargin: Appearance.padding.small
                                spacing: Appearance.spacing.small

                                Rectangle {
                                    width: 3
                                    Layout.fillHeight: true
                                    Layout.minimumHeight: 20
                                    radius: width / 2
                                    color: evCard.modelData.calendarColor || Signal.palette.signal
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Appearance.spacing.small

                                        StyledText {
                                            mono: true
                                            tabular: true
                                            text: root.formatEventTimeRange(evCard.modelData)
                                            font.pointSize: Appearance.font.size.smaller
                                            color: Signal.palette.signal
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: evCard.modelData.title || qsTr("Untitled event")
                                            font.pointSize: Appearance.font.size.small
                                            font.weight: Appearance.font.weight.medium
                                            color: Signal.palette.ink
                                            elide: Text.ElideRight
                                        }
                                    }

                                    StyledText {
                                        visible: !!(evCard.modelData.calendarName || evCard.modelData.location)
                                        Layout.fillWidth: true
                                        text: evCard.modelData.location ? `${evCard.modelData.calendarName} · ${evCard.modelData.location}` : (evCard.modelData.calendarName || "")
                                        font.pointSize: Math.max(8, Appearance.font.size.smaller - 1)
                                        color: Signal.palette.inkMuted
                                        elide: Text.ElideRight
                                    }
                                }

                                RowLayout {
                                    visible: CalendarEvents.isLocalEvent(evCard.modelData)
                                    spacing: 2

                                    StyledText {
                                        visible: root.confirmDeleteUid === evCard.modelData.uid
                                        text: qsTr("Delete?")
                                        font.pointSize: Math.max(8, Appearance.font.size.smaller - 1)
                                        color: Signal.palette.alert
                                    }

                                    IconButton {
                                        visible: root.confirmDeleteUid === evCard.modelData.uid
                                        icon: "check"
                                        type: IconButton.Tonal
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        accessibleName: qsTr("Confirm delete event %1").arg(evCard.modelData.title || "")
                                        onClicked: root.confirmDeleteEvent(evCard.modelData.uid)
                                    }

                                    IconButton {
                                        visible: root.confirmDeleteUid === evCard.modelData.uid
                                        icon: "x"
                                        type: IconButton.Text
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        accessibleName: qsTr("Cancel delete event %1").arg(evCard.modelData.title || "")
                                        onClicked: root.cancelDeleteEvent()
                                    }

                                    IconButton {
                                        visible: root.confirmDeleteUid !== evCard.modelData.uid
                                        icon: "edit"
                                        type: IconButton.Text
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        accessibleName: qsTr("Edit local event %1").arg(evCard.modelData.title || "")
                                        onClicked: root.startEditEvent(evCard.modelData)
                                    }

                                    IconButton {
                                        visible: root.confirmDeleteUid !== evCard.modelData.uid
                                        icon: "trash"
                                        type: IconButton.Text
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        accessibleName: qsTr("Delete local event %1").arg(evCard.modelData.title || "")
                                        onClicked: root.requestDeleteEvent(evCard.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component NavCell: StyledRect {
        id: nav

        required property string glyph
        required property string name

        signal clicked

        implicitWidth: 32
        implicitHeight: 28
        radius: Appearance.rounding.small
        color: navInteractive.containsMouse ? Signal.palette.raised : "transparent"

        Behavior on color {
            CAnim {}
        }

        Interactive {
            id: navInteractive

            radius: Appearance.rounding.small
            color: Signal.palette.ink

            Accessible.role: Accessible.Button
            Accessible.name: nav.name

            function onClicked(): void {
                nav.clicked();
            }
        }

        Glyph {
            anchors.centerIn: parent

            name: nav.glyph
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.normal
        }
    }
}
