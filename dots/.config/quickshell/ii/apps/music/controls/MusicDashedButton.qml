import QtQuick
import qs.modules.common.widgets
import qs.music

MusicButton {
    id: root
    kind: "dashed"

    DashedBorder {
        anchors.fill: parent
        color: MusicStyle.colOutline
        borderWidth: MusicStyle.dashedBorderWidth
        dashLength: MusicStyle.dashedDashLength
        gapLength: MusicStyle.dashedGapLength
        radius: root.buttonEffectiveRadius
    }
}
