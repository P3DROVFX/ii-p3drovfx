pragma ComponentBehavior: Bound

import QtQuick
import TextEditorHighlighter 1.0
import qs.texteditor

MarkdownHighlighter {
    property var targetDocument: null
    property var store: null
    property bool activeHighlight: true

    document: targetDocument
    enabled: activeHighlight && Boolean(store ? store.settings.liveRender : true)
    markerColor: Qt.alpha(TeStyle.colSubtext, 0.70)
    primaryColor: TeStyle.colPrimary
    tertiaryColor: TeStyle.colTertiary
    subtextColor: TeStyle.colSubtext
    codeBgColor: TeStyle.colField
    monoFamily: TeStyle.fontMono
    baseFontSize: store ? store.settings.fontSize : 17
}
