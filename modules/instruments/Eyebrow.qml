import qs.components
import qs.services
import qs.config
import QtQuick

// Section label (RFC 0001 §2): IBM Plex Mono, uppercase, +8 % tracking,
// `inkMuted`, optionally prefixed by a channel number ("01 · AUDIO").
// Surface-local Signal piece; swap for the shared control kit when it
// lands.
StyledText {
    id: root

    property string channel: ""
    property string label: ""

    mono: VisualTokens.monoEyebrows
    text: {
        if (root.channel !== "" && VisualTokens.showChannelNumbers)
            return `${root.channel} · ${root.label}`;
        if (root.channel !== "" && VisualTokens.headerAccentGlyph !== "")
            return `${VisualTokens.headerAccentGlyph}${root.label}`;
        return root.label;
    }
    color: VisualTokens.isTechnical ? Signal.palette.inkMuted : Signal.palette.ink
    opacity: VisualTokens.isTechnical ? 1.0 : 0.78
    font.pointSize: VisualTokens.isTechnical ? Appearance.font.size.small : Appearance.font.size.normal
    font.weight: VisualTokens.isTechnical ? Font.Normal : Font.Medium
    font.capitalization: VisualTokens.uppercaseEyebrows ? Font.AllUppercase : Font.MixedCase
    font.letterSpacing: VisualTokens.uppercaseEyebrows ? Appearance.font.size.small * 0.08 : 0
    elide: Text.ElideRight
    Accessible.ignored: true
}
