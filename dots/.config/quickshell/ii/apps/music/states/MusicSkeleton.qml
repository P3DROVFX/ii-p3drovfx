pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// Static skeleton (no shimmer), shown after 150 ms so fast loads never flash (§10.5).
Item {
    id: root
    property string variant: "cards" // cards | rows
    property int count: 6
    property bool shown: false
    opacity: shown ? 1 : 0
    Timer {
        running: true
        interval: MusicStyle.skeletonDelay
        onTriggered: root.shown = true
    }

    Column {
        width: parent.width
        spacing: MusicStyle.sectionTop
        Repeater {
            model: root.variant === "cards" ? 2 : 1
            Column {
                width: root.width
                spacing: MusicStyle.sectionHeadGap
                Rectangle {
                    width: MusicStyle.skeletonBarWide * 1.5
                    height: MusicStyle.textSectionLineHeight
                    radius: MusicStyle.radiusTiny
                    color: MusicStyle.colSurfaceHigh
                }
                Row {
                    visible: root.variant === "cards"
                    spacing: MusicStyle.shelfGap
                    Repeater {
                        model: root.variant === "cards" ? Math.max(1, Math.floor(root.width / (MusicStyle.cardWidth + MusicStyle.shelfGap))) : 0
                        Column {
                            spacing: MusicStyle.gapSmall
                            Rectangle {
                                width: MusicStyle.cardWidth
                                height: width
                                radius: MusicStyle.cardCoverRadius
                                color: MusicStyle.colSurfaceHigh
                            }
                            Rectangle {
                                width: MusicStyle.skeletonBarNarrow
                                height: MusicStyle.skeletonBar
                                radius: height / 2
                                color: MusicStyle.colSurfaceHigh
                            }
                        }
                    }
                }
                Column {
                    visible: root.variant === "rows"
                    spacing: MusicStyle.rowGap
                    Repeater {
                        model: root.variant === "rows" ? root.count : 0
                        Rectangle {
                            width: root.width
                            height: MusicStyle.trackRowHeight
                            radius: MusicStyle.trackInnerRadius
                            color: MusicStyle.colLayer2
                            Rectangle {
                                x: MusicStyle.trackRowPadLeft
                                anchors.verticalCenter: parent.verticalCenter
                                width: MusicStyle.trackCover
                                height: width
                                radius: MusicStyle.radiusSmall
                                color: MusicStyle.colSurfaceHigh
                            }
                            Rectangle {
                                x: MusicStyle.trackRowPadLeft + MusicStyle.trackCover + MusicStyle.gap
                                anchors.verticalCenter: parent.verticalCenter
                                width: MusicStyle.skeletonBarWide
                                height: MusicStyle.skeletonBar
                                radius: height / 2
                                color: MusicStyle.colSurfaceHigh
                            }
                        }
                    }
                }
            }
        }
    }
}
