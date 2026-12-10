pragma ComponentBehavior: Bound

import qs.services
import qs.config
import Quickshell
import Quickshell.Widgets
import QtQuick

// Film grain and optional scanlines (visual language section 17). Drop it
// as the FIRST child of a surface so the texture sits behind the content:
// text and glyphs stay crisp, only the surface itself is textured. Strength
// comes from Atmosphere.levels (user knobs, hard-capped); it never takes
// input and is hidden from assistive tech.
Item {
    id: root

    property bool grain: true
    property bool scanlines: true
    // Corner radii of the hosting surface so grain and scanlines never
    // bleed outside rounded drawer or card corners.
    property real cornerRadius: 0
    property real topLeftRadius: cornerRadius
    property real topRightRadius: cornerRadius
    property real bottomLeftRadius: cornerRadius
    property real bottomRightRadius: cornerRadius

    readonly property var lv: Atmosphere.levels
    readonly property real _maxR: Math.max(0, Math.min(width, height) / 2)
    readonly property real _tl: Math.max(0, Math.min(topLeftRadius, _maxR))
    readonly property real _tr: Math.max(0, Math.min(topRightRadius, _maxR))
    readonly property real _bl: Math.max(0, Math.min(bottomLeftRadius, _maxR))
    readonly property real _br: Math.max(0, Math.min(bottomRightRadius, _maxR))
    readonly property bool _rounded: _tl > 0 || _tr > 0 || _bl > 0 || _br > 0

    anchors.fill: parent
    enabled: false
    clip: true
    visible: Atmosphere.active && width > 0 && height > 0
    Accessible.ignored: true

    Loader {
        anchors.fill: parent
        active: root.visible
        sourceComponent: root._rounded ? roundedLayer : flatLayer
    }

    Component {
        id: flatLayer

        Item {
            TextureImages {}
        }
    }

    Component {
        id: roundedLayer

        ClippingRectangle {
            color: "transparent"
            topLeftRadius: root._tl
            topRightRadius: root._tr
            bottomLeftRadius: root._bl
            bottomRightRadius: root._br

            TextureImages {}
        }
    }

    component TextureImages: Item {
        anchors.fill: parent

        Image {
            anchors.fill: parent
            visible: root.grain && root.lv.grain > 0
            source: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/atmosphere/grain.png`)
            fillMode: Image.Tile
            smooth: false
            opacity: root.lv.grain
            asynchronous: true
        }

        // Faint horizontal lines, off unless the user raises the strength.
        Image {
            anchors.fill: parent
            visible: root.scanlines && root.lv.scanlines > 0
            source: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/atmosphere/scanlines.png`)
            fillMode: Image.Tile
            smooth: false
            opacity: root.lv.scanlines / 0.06
            asynchronous: true
        }
    }
}
