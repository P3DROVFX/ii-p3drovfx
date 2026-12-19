import QtQuick
import qs.music

// Anel de foco de teclado (2 px, afastamento 2, raio = raio do alvo + 2).
// Só aparece quando o foco veio do teclado (MusicStore.keyboardNav).
Rectangle {
    id: root
    property Item target: parent
    property real radiusValue: 0
    property bool active: (root.target?.activeFocus ?? false) && MusicStore.keyboardNav
    property bool inset: false
    property color ringColor: MusicStyle.colPrimary

    visible: root.active
    z: 10
    anchors.fill: root.target
    anchors.margins: root.inset ? MusicStyle.focusRingOffset : -MusicStyle.focusRingOffset
    radius: Math.max(0, root.radiusValue + (root.inset ? -MusicStyle.focusRingOffset : MusicStyle.focusRingOffset))
    color: "transparent"
    border.width: MusicStyle.focusRingWidth
    border.color: root.ringColor
}
