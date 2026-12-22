import QtQuick
import qs.music

// Shared uppercase caption (12-13/700, tracking, uppercase) used by dock home blocks.
MusicText {
    property color tint: MusicStyle.colPrimary
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: tint
    font.pixelSize: MusicStyle.textCaptionSize
    font.weight: MusicStyle.textCaptionWeight
    font.letterSpacing: MusicStyle.heroCaptionTracking
    font.capitalization: Font.AllUppercase
}
