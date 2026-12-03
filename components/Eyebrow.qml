import qs.services
import qs.config
import QtQuick

// Eyebrow label (RFC 0001 §2): IBM Plex Mono, uppercase, +8 % tracking,
// `inkMuted`, optionally prefixed by a channel number — `01 · AUDIO`.
// Bars use at most four characters (`OUT`, `CPU`); panels any length.
StyledText {
    id: root

    property string label: ""
    property string channel: ""

    text: {
        if (root.channel.length > 0 && VisualTokens.showChannelNumbers)
            return `${root.channel} · ${root.label}`;
        if (root.channel.length > 0 && VisualTokens.headerAccentGlyph !== "")
            return `${VisualTokens.headerAccentGlyph}${root.label}`;
        return root.label;
    }
    mono: VisualTokens.monoEyebrows
    color: VisualTokens.isTechnical ? Signal.palette.inkMuted : Signal.palette.ink
    opacity: VisualTokens.isTechnical ? 1.0 : 0.78
    font.pointSize: VisualTokens.isTechnical ? Appearance.font.size.small : Appearance.font.size.normal
    font.weight: VisualTokens.isTechnical ? Font.Normal : Font.Medium
    font.capitalization: VisualTokens.uppercaseEyebrows ? Font.AllUppercase : Font.MixedCase
    font.letterSpacing: VisualTokens.uppercaseEyebrows ? Appearance.font.size.small * 0.08 : 0
    elide: Text.ElideRight

    Accessible.ignored: true
}
