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

    property date selectedDate: new Date()
    property int _navDir: 1
    property int _lastKey: currYear * 12 + currMonth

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

                StateLayer {
                    anchors.centerIn: parent
                    width: monthYearDisplay.implicitWidth + 24
                    height: parent.height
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
                locale: Qt.locale()

                transform: Translate {
                    id: gridSlide
                }

                delegate: TactileLayer {
                    id: day

                    required property var model
                    readonly property bool inMonth: model.month === grid.month
                    readonly property bool weekend: model.date.getUTCDay() === 0 || model.date.getUTCDay() === 6
                    readonly property bool isSelected: root.sameDay(model.date, root.selectedDate)

                    interactive: true
                    pressScale: 0.94
                    implicitWidth: 32
                    implicitHeight: 28
                    accessibleRole: Accessible.Button
                    accessibleName: day.model.date.toLocaleDateString(grid.locale, "dddd d MMMM") + (day.model.today ? ", " + qsTr("today") : "")

                    onClicked: {
                        root.selectedDate = day.model.date;
                        if (!day.inMonth)
                            root.goToMonth(day.model.year, day.model.month);
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: day.model.today ? Signal.palette.signal : day.isSelected ? Signal.palette.signalWell : (day.isHovered ? Signal.palette.raised : "transparent")
                        border.width: day.isSelected && !day.model.today ? 1 : 0
                        border.color: Signal.palette.signal

                        Behavior on color {
                            CAnim {}
                        }
                    }

                    StyledText {
                        anchors.centerIn: parent

                        mono: true
                        text: grid.locale.toString(day.model.day)
                        color: day.model.today ? Signal.palette.onSignal : day.isSelected ? Signal.palette.onSignalWell : !day.inMonth ? Qt.alpha(Signal.palette.inkMuted, 0.55) : day.weekend ? Signal.palette.cue : Signal.palette.ink
                        font.pointSize: Appearance.font.size.small
                        font.weight: day.model.today || day.isSelected ? Font.DemiBold : Font.Normal
                        Accessible.ignored: true
                    }
                }
            }
        }
    }

    component NavCell: TactileLayer {
        id: nav

        required property string glyph
        required property string name

        interactive: true
        pressScale: 0.94
        implicitWidth: 32
        implicitHeight: 28
        accessibleRole: Accessible.Button
        accessibleName: nav.name

        Rectangle {
            anchors.fill: parent
            radius: Appearance.rounding.small
            color: nav.isHovered ? Signal.palette.raised : "transparent"

            Behavior on color {
                CAnim {}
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
