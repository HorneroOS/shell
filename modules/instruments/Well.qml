import qs.components
import qs.services
import qs.config
import QtQuick

// Sunken readout well (Signal Bezel §4.1, §6.3): `sunken` fill, 1 px
// `rule` border, radius `small`.
StyledRect {
    color: Signal.palette.sunken
    radius: VisualTokens.wellRadius
    border.width: VisualTokens.borderWidth
    border.color: VisualTokens.softBorderColor
}
