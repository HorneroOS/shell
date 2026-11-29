import "../services"
import qs.components
import qs.services
import qs.config
import QtQuick

// Built-in clipboard history row (HorneroOS/shell#737): displays rich
// swatches, image thumbnails, pin badges, and kind labels, and copies the
// selected entry back via Clipboard.copyEntry (wl-copy stdin / image file).
LauncherRow {
    id: root

    required property var list
    required property var modelData

    readonly property string entryKind: root.modelData?.kind ?? "text"
    readonly property bool isPinned: root.modelData?.pinned === true

    function onClicked(): void {
        Clipboard.copyEntry(root.modelData);
        root.list.visibilities.launcher = false;
    }

    function removeSelf(): void {
        if (root.modelData?.id !== undefined)
            Clipboard.removeEntry(root.modelData.id);
    }

    Keys.onDeletePressed: event => {
        if (event.modifiers & Qt.ShiftModifier)
            Clipboard.clear();
        else
            root.removeSelf();
        event.accepted = true;
    }

    Component {
        id: colorSwatchComponent

        StyledRect {
            width: 20
            height: 20
            radius: Appearance.rounding.small
            color: Clipboard.qtColorFor(root.modelData?.colorHex ?? "")
            border.width: 1
            border.color: Signal.palette.ruleStrong
        }
    }

    Component {
        id: imageThumbComponent

        StyledRect {
            width: 24
            height: 24
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule
            clip: true

            Image {
                anchors.fill: parent
                source: Clipboard.isSafeImagePath(root.modelData?.imagePath ?? "") ? "file://" + root.modelData.imagePath : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                sourceSize.width: 48
                sourceSize.height: 48
            }
        }
    }

    leading: root.entryKind === "color"
        ? colorSwatchComponent
        : (root.entryKind === "image" ? imageThumbComponent : null)
    glyph: root.entryKind === "url" ? "link" : (root.entryKind === "code" ? "code" : "clipboard")
    title: root.modelData?.preview ?? ""
    detail: Clipboard.formatMeta(root.modelData)
    kind: root.isPinned
        ? qsTr("PINNED")
        : root.entryKind === "image"
            ? qsTr("IMAGE")
            : root.entryKind === "color"
                ? qsTr("COLOR")
                : root.entryKind === "url"
                    ? qsTr("LINK")
                    : root.entryKind === "code"
                        ? qsTr("CODE")
                        : qsTr("COPY")
    onActivated: root.onClicked()
}
