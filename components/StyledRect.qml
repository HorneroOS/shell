import qs.services
import QtQuick

Rectangle {
    id: root

    color: "transparent"

    Behavior on color {
        enabled: !Signal.transitionActive

        CAnim {}
    }
}
