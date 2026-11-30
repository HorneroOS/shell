import qs.services
import Quickshell.Widgets
import QtQuick

ClippingRectangle {
    id: root

    color: "transparent"

    Behavior on color {
        enabled: !Signal.transitionActive

        CAnim {}
    }
}
